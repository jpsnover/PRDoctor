function Get-PRDiagnosis {
    <#
    .SYNOPSIS
    Diagnoses why a GitHub pull request cannot merge or is unhealthy, and says how to fix it.

    .DESCRIPTION
    Collects the state of a pull request in one pass (one GraphQL query plus targeted REST calls), then
    evaluates it in layers:

      1. Platform     GitHub incident, stalled or queued runs, startup_failure, fork approval.
      2. Merge state  Conflicts, behind base, draft, and exactly which rule blocks the merge.
      3. Checks       Each failed check matched against the rule pack. The first failure in dependency
                      order is the root cause; failures that follow from it are marked Cascading.
      4. Tool IDs     Lint rule names, compiler error codes and test names, with the tool's own docs
                      and autofix command.
      5. Flakiness    A check that passed on the same commit, or matches a rerun-fixed pattern, is
                      ProbablyFlaky: rerun first.
      6. Review       One item per changes-requested review and unresolved thread, with file:line.
      7. Unknown      When nothing matches, the finding says so, shows the log excerpt and gives the
                      first error line as a low-confidence hypothesis. It never invents a cause.

    The diagnosis knowledge is data: the rule pack in the module's rules folder. Update-PRFixKnowledge
    grows it from PR history.

    The command is read-only. It never pushes, reruns or modifies anything, with one exception that you
    must ask for: -PostComment posts the report as a PR comment, and supports -WhatIf and -Confirm.

    Raw API responses are cached under $env:TEMP/PRDoctor/<owner>__<repo>/<pr>/<sha>/.

    .PARAMETER Number
    One or more pull request numbers. Accepts pipeline input by value and by property name. When no
    numbers are given, every pull request of a pull request list is diagnosed: the open pull requests of
    -Repo when it is given; otherwise the list at the PRDOCTOR_PULLS_URL environment variable, then at
    "defaultPullsUrl" in the module's config.json (https://github.com/AI-Rosetta-Stone/ai-triad-research/pulls),
    then the open pull requests of the default repository.

    .PARAMETER Repo
    The repository in owner/name form, for example AI-Rosetta-Stone/ai-triad-research. A repository URL
    also works. When omitted, the default is used: the PRDOCTOR_REPO environment variable, then
    "defaultRepo" in the module's config.json (AI-Rosetta-Stone/ai-triad-research), then the origin
    remote of the current git repository.

    .PARAMETER Url
    A pull request URL, for example https://github.com/owner/name/pull/123, or a pull request list URL,
    for example https://github.com/owner/name/pulls. A list URL diagnoses every open pull request; when
    it carries a search (?q=...), every pull request that the search finds.

    .PARAMETER FromCache
    Diagnoses from the responses cached by an earlier run. Makes no GitHub API calls.

    .PARAMETER UseLLM
    For findings with an unknown cause, sends ONLY the trimmed log excerpt and the list of changed files
    to Claude and adds its answer, labelled as an unverified LLM hypothesis. Needs ANTHROPIC_API_KEY.

    .PARAMETER AsMarkdown
    Emits a Markdown report (a string) instead of objects.

    .PARAMETER PostComment
    Posts the Markdown report as a comment on the pull request.

    .PARAMETER IncludeCascading
    Includes the Cascading findings, which are hidden by default.

    .PARAMETER AtSha
    Diagnoses the checks of an earlier commit of the pull request instead of its head. Merge state is
    always the current one, because GitHub keeps no history of it.

    .EXAMPLE
    Get-PRDiagnosis 5769

    Diagnoses one pull request of the default repository. The default view is one line per pull request.

    .EXAMPLE
    Get-PRDiagnosis | Where-Object { -not $_.Mergeable }

    Diagnoses every pull request at the default list, https://github.com/AI-Rosetta-Stone/ai-triad-research/pulls,
    and keeps the ones that cannot merge.

    .EXAMPLE
    Get-PRDiagnosis -Url 'https://github.com/contoso/app/pulls?q=is:pr+is:open+label:bug'

    Diagnoses every pull request that a pull request list search finds.

    .EXAMPLE
    Get-PRDiagnosis 12 -Repo contoso/app

    Diagnoses a pull request of another repository.

    .EXAMPLE
    (Get-PRDiagnosis 5769).Findings | Format-List

    Shows every finding with its evidence, fix steps and copy-pasteable commands.

    .EXAMPLE
    gh pr list --json number | ConvertFrom-Json | Get-PRDiagnosis | Where-Object { -not $_.Mergeable }

    Diagnoses every open pull request of the current repository and keeps the ones that cannot merge.

    .EXAMPLE
    Get-PRDiagnosis -Url https://github.com/owner/name/pull/123 -AsMarkdown | Set-Content report.md

    Writes the report as Markdown.

    .EXAMPLE
    Get-PRDiagnosis 123 -PostComment -WhatIf

    Shows that a comment would be posted, without posting it.

    .OUTPUTS
    PRDoctor.Diagnosis. With -AsMarkdown: System.String.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Number', SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType('PRDoctor.Diagnosis', ParameterSetName = 'Number')]
    [OutputType('PRDoctor.Diagnosis', ParameterSetName = 'Url')]
    [OutputType([string])]
    param(
        [Parameter(Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName, ParameterSetName = 'Number')]
        [ValidateRange(1, [int]::MaxValue)]
        [int[]]$Number,

        [Parameter(ParameterSetName = 'Number', ValueFromPipelineByPropertyName)]
        [ValidateScript({ $_ -match '^(https?://github\.com/)?[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+?(\.git)?/?$' },
            ErrorMessage = "'{0}' is not a repository. Use owner/name, for example AI-Rosetta-Stone/ai-triad-research. A repository URL such as https://github.com/AI-Rosetta-Stone/ai-triad-research also works.")]
        [string]$Repo,

        [Parameter(Mandatory, ParameterSetName = 'Url', ValueFromPipelineByPropertyName)]
        [ValidatePattern('^https?://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/(pull/\d+|pulls/?(\?|#|$))')]
        [string]$Url,

        [switch]$FromCache,
        [switch]$UseLLM,
        [switch]$AsMarkdown,
        [switch]$PostComment,
        [switch]$IncludeCascading,

        [ValidatePattern('^[0-9a-fA-F]{7,40}$')]
        [string]$AtSha
    )

    begin {
        Set-StrictMode -Version Latest
        $rules = $null
        $ready = $true
        try {
            if (-not $FromCache -or $PostComment) { $null = Get-PRDToken }
            $rules = @(Import-PRDRulePack)
        }
        catch {
            $ready = $false
            $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                    $_.Exception, 'PRDoctor.NotReady', [System.Management.Automation.ErrorCategory]::AuthenticationError, $null))
        }
        $inferredRepo = $null
    }

    process {
        if (-not $ready) { return }
        $targets = @()
        $source = $null
        if ($PSCmdlet.ParameterSetName -eq 'Url' -and $Url -match '/pulls/?(\?|#|$)') {
            try { $source = ConvertFrom-PRDPullsUrl -Value $Url }
            catch {
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        $_.Exception, 'PRDoctor.BadPullsUrl', [System.Management.Automation.ErrorCategory]::InvalidArgument, $Url))
                return
            }
        }
        elseif ($PSCmdlet.ParameterSetName -eq 'Number' -and -not $Number) {
            try { $source = Resolve-PRDPullsSource -Repo $Repo }
            catch {
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        $_.Exception, 'PRDoctor.RepoNotFound', [System.Management.Automation.ErrorCategory]::InvalidArgument, $Repo))
                return
            }
        }

        if ($source) {
            try { $numbers = @(Get-PRDPullRequestNumberList -Repo $source.Repo -Query $source.Query -FromCache:$FromCache) }
            catch {
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        $_.Exception, 'PRDoctor.ListFailed', [System.Management.Automation.ErrorCategory]::ReadError, $source.Repo))
                return
            }
            $what = if ($source.Query) { "pull request(s) of $($source.Repo) that match '$($source.Query)'" } elseif ($FromCache) { "cached pull request(s) of $($source.Repo)" } else { "open pull request(s) of $($source.Repo)" }
            Write-Verbose "Diagnosing $($numbers.Count) $what."
            $targets = @($numbers | ForEach-Object { [pscustomobject]@{ Repo = $source.Repo; Number = $_ } })
        }
        elseif ($PSCmdlet.ParameterSetName -eq 'Url') {
            $null = $Url -match '^https?://github\.com/(?<repo>[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/pull/(?<n>\d+)'
            $targets = @([pscustomobject]@{ Repo = $Matches.repo; Number = [int]$Matches.n })
        }
        else {
            $targetRepo = if ($Repo) { ConvertTo-PRDRepoName -Value $Repo } else { $null }
            if (-not $targetRepo) {
                if (-not $inferredRepo) {
                    try { $inferredRepo = Resolve-PRDRepo }
                    catch {
                        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                                $_.Exception, 'PRDoctor.RepoNotFound', [System.Management.Automation.ErrorCategory]::InvalidArgument, $Number))
                        return
                    }
                }
                $targetRepo = $inferredRepo
            }
            $targets = @($Number | ForEach-Object { [pscustomobject]@{ Repo = $targetRepo; Number = $_ } })
        }

        foreach ($target in $targets) {
            try {
                $data = Get-PRDPullRequestData -Repo $target.Repo -Number $target.Number -FromCache:$FromCache -AtSha $AtSha
            }
            catch {
                $category = if ($_.Exception -is [System.Management.Automation.ItemNotFoundException] -or $_.Exception -is [System.IO.FileNotFoundException]) { [System.Management.Automation.ErrorCategory]::ObjectNotFound } else { [System.Management.Automation.ErrorCategory]::ReadError }
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        $_.Exception, 'PRDoctor.CollectionFailed', $category, "$($target.Repo)#$($target.Number)"))
                continue
            }
            $diagnosis = Get-PRDDiagnosisObject -Data $data -Rule $rules -IncludeCascading:$IncludeCascading

            if ($UseLLM) {
                $changed = @($data.PullRequest.files.nodes | Where-Object { $_ } | ForEach-Object { "$($_.changeType) $($_.path)" })
                foreach ($finding in @($diagnosis.Findings | Where-Object { $_.RuleId -eq 'unknown' -and $_.Evidence })) {
                    try {
                        $answer = Get-PRDLlmHypothesis -CheckName ($finding.Checks -join ', ') -Excerpt ([string]$finding.Evidence) -ChangedFile $changed
                        if ($answer) {
                            $finding.Hypothesis = "LLM hypothesis (unverified, not from the rule pack): $answer"
                            $finding.FixSteps = @($finding.FixSteps) + @($finding.Hypothesis)
                        }
                    }
                    catch {
                        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                                $_.Exception, 'PRDoctor.LlmFailed', [System.Management.Automation.ErrorCategory]::ConnectionError, $finding.Title))
                    }
                }
            }

            $markdown = if ($AsMarkdown -or $PostComment) { ConvertTo-PRDMarkdown -Diagnosis $diagnosis } else { $null }
            if ($PostComment -and $PSCmdlet.ShouldProcess("$($target.Repo)#$($target.Number)", 'Post the diagnosis as a PR comment')) {
                try {
                    $posted = Invoke-PRDApi -Path "repos/$($target.Repo)/issues/$($target.Number)/comments" -Method 'POST' -Body @{ body = $markdown }
                    Write-Verbose "Posted comment $($posted.html_url)"
                }
                catch {
                    $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                            $_.Exception, 'PRDoctor.PostCommentFailed', [System.Management.Automation.ErrorCategory]::WriteError, "$($target.Repo)#$($target.Number)"))
                }
            }
            if ($AsMarkdown) { $markdown } else { $diagnosis }
        }
    }
}
