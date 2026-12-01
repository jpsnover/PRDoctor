function Update-PRFixKnowledge {
    <#
    .SYNOPSIS
    Harvests PR history into the rule pack that Get-PRDiagnosis uses.

    .DESCRIPTION
    Reads the most recent merged and closed pull requests of each repo and finds every check that went
    from red to green: fixed by a later commit, green on the same commit in a new run, or fixed by a
    plain rerun. For each one it trims the failed log to the error region, records the fixing commits
    and their diff, and clusters the results into failure patterns.

    It writes three files:
      rules/harvested.json        draft rules, one per pattern (rule-pack schema)
      reports/history.md          the top patterns, with links to example PRs
      data/harvest-examples.json  the examples behind each rule, replayed by Test-PRDoctorRules

    Running it again on new history adds new rules and refreshes the statistics of existing ones.
    A rule you have edited and marked "reviewed": true keeps your text; only its numbers change.
    No code change is needed to teach the diagnoser a new pattern.

    The command only reads from GitHub. It writes only the three local files above.

    .PARAMETER Repo
    One or more repos in owner/name form. When omitted, the default repository is used (see config.json).

    .PARAMETER Count
    How many of the most recent merged and closed PRs to read per repo.

    .PARAMETER MaxEvidencePerCheck
    The largest number of failed logs to download per check and repo. Newest failures are sampled first.

    .PARAMETER MinimumHits
    A pattern needs at least this many occurrences to become a rule.

    .PARAMETER SkipRerunScan
    Skips the scan of workflow runs for reruns. Faster, but the flaky statistics stay empty.

    .PARAMETER Refresh
    Ignores cached API responses and reads everything again.

    .EXAMPLE
    Update-PRFixKnowledge -Repo AI-Rosetta-Stone/ai-triad-research

    Harvests the last 500 closed PRs and updates rules/harvested.json and reports/history.md.

    .EXAMPLE
    Update-PRFixKnowledge -Repo contoso/app, contoso/lib -Count 200 -WhatIf

    Shows which files would be written, without writing them.

    .OUTPUTS
    PRDoctor.KnowledgeUpdate
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('PRDoctor.KnowledgeUpdate')]
    param(
        [Parameter(Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [ValidateScript({ $_ -match '^(https?://github\.com/)?[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+?(\.git)?/?$' },
            ErrorMessage = "'{0}' is not a repository. Use owner/name, for example AI-Rosetta-Stone/ai-triad-research.")]
        [string[]]$Repo,

        [ValidateRange(1, 5000)]
        [int]$Count = 500,

        [ValidateRange(1, 1000)]
        [int]$MaxEvidencePerCheck = 40,

        [ValidateRange(1, 100)]
        [int]$MinimumHits = 1,

        [string]$RulePath = (Join-Path $script:PRDModuleRoot 'rules/harvested.json'),
        [string]$ReportPath = (Join-Path $script:PRDModuleRoot 'reports/history.md'),
        [string]$ExamplePath = (Join-Path $script:PRDModuleRoot 'data/harvest-examples.json'),

        [switch]$SkipRerunScan,
        [switch]$Refresh
    )

    begin {
        Set-StrictMode -Version Latest
        $repos = [System.Collections.Generic.List[string]]::new()
    }
    process {
        foreach ($r in $Repo) { $name = ConvertTo-PRDRepoName -Value $r; if (-not $repos.Contains($name)) { $repos.Add($name) } }
    }
    end {
        if ($repos.Count -eq 0) { $repos.Add((Resolve-PRDRepo)) }
        try { $null = Get-PRDToken }
        catch {
            $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                    $_.Exception, 'PRDoctor.NotAuthenticated', [System.Management.Automation.ErrorCategory]::AuthenticationError, $null))
        }

        $harvests = [System.Collections.Generic.List[object]]::new()
        foreach ($r in $repos) {
            try {
                $harvests.Add((Invoke-PRDHarvest -Repo $r -Count $Count -MaxEvidencePerCheck $MaxEvidencePerCheck -SkipRerunScan:$SkipRerunScan -Refresh:$Refresh))
            }
            catch {
                $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                        $_.Exception, 'PRDoctor.HarvestFailed', [System.Management.Automation.ErrorCategory]::ReadError, $r))
            }
        }
        if ($harvests.Count -eq 0) { return }

        $transitions = @($harvests | ForEach-Object { $_.Transitions })
        $clusters = @(Group-PRDTransition -Transition $transitions)
        $fresh = @($clusters | Where-Object { $_.Count -ge $MinimumHits -and $_.Signature -ne '<no-evidence>' } | Sort-Object Count -Descending | ForEach-Object { ConvertTo-PRDDraftRule -Cluster $_ })

        $existing = @()
        if (Test-Path -LiteralPath $RulePath) { $existing = @(Get-Content -LiteralPath $RulePath -Raw | ConvertFrom-Json -Depth 32) }
        $merged = Merge-PRDHarvestedRule -Existing $existing -Fresh $fresh

        # Examples: every red check with evidence, tagged with the rule its cluster produced.
        $ruleIdByKey = @{}
        foreach ($c in $clusters) { $ruleIdByKey[$c.Key] = 'h-' + (ConvertTo-PRDSlug -Text $c.Check -Length 32) + '-' + (Get-PRDShortHash -Text $c.Key) }
        $examples = foreach ($c in $clusters) {
            foreach ($t in $c.Items) {
                if (-not ($t.Evidence -and $t.Evidence.Excerpt)) { continue }
                [ordered]@{
                    repo = $t.Repo; pr = $t.Pr; url = $t.PrUrl; kind = $t.Kind; check = $t.Check; workflow = $t.Workflow
                    redSha = $t.RedSha; greenSha = $t.GreenSha; jobId = $t.JobId; failedStep = $t.Evidence.FailedStep
                    expectedRuleId = $ruleIdByKey[$c.Key]; coFailures = @($t.CoFailures)
                    fixCommits = @($t.FixCommits | ForEach-Object { [ordered]@{ sha = $_.Sha; message = $_.Message } })
                    fixFiles = @(if ($t.Diff) { $t.Diff.Files | ForEach-Object { $_.Path } })
                    excerpt = $t.Evidence.Excerpt
                }
            }
        }
        $harvestedRepos = @($harvests | ForEach-Object { $_.Repo })
        $keptExamples = @()
        if (Test-Path -LiteralPath $ExamplePath) {
            $keptExamples = @(Get-Content -LiteralPath $ExamplePath -Raw | ConvertFrom-Json -Depth 32 | Where-Object { $_.repo -notin $harvestedRepos })
        }
        $allExamples = @($keptExamples) + @($examples)

        $report = ConvertTo-PRDHistoryReport -Harvest $harvests.ToArray() -Cluster $clusters

        $utf8 = [System.Text.UTF8Encoding]::new($false)
        foreach ($target in @(
                @{ Path = $RulePath; Text = (ConvertTo-Json -InputObject @($merged.Rules) -Depth 32) }
                @{ Path = $ReportPath; Text = $report }
                @{ Path = $ExamplePath; Text = (ConvertTo-Json -InputObject @($allExamples) -Depth 32) })) {
            if ($PSCmdlet.ShouldProcess($target.Path, 'Write harvested PR knowledge')) {
                $dir = Split-Path -Parent $target.Path
                if ($dir -and -not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
                [System.IO.File]::WriteAllText($target.Path, $target.Text, $utf8)
            }
        }

        [pscustomobject]@{
            PSTypeName   = 'PRDoctor.KnowledgeUpdate'
            Repo         = $harvestedRepos
            PullRequests = ($harvests | Measure-Object -Property PullRequests -Sum).Sum
            RedChecks    = $transitions.Count
            Patterns     = $clusters.Count
            NeedReview   = @($clusters | Where-Object { @($_.Reasons).Count -gt 0 -and $_.Count -ge 3 }).Count
            RulesAdded   = $merged.Added
            RulesUpdated = $merged.Updated
            RuleCount    = @($merged.Rules).Count
            RulePath     = $RulePath
            ReportPath   = $ReportPath
            ExamplePath  = $ExamplePath
        }
    }
}
