Set-StrictMode -Version Latest

$script:PRDCollectQuery = @'
query($o:String!,$n:String!,$number:Int!){
 rateLimit{ cost remaining resetAt }
 repository(owner:$o,name:$n){
  nameWithOwner
  defaultBranchRef{ name }
  mergeCommitAllowed squashMergeAllowed rebaseMergeAllowed autoMergeAllowed
  pullRequest(number:$number){
   number title url state isDraft mergeable mergeStateStatus reviewDecision
   baseRefName baseRefOid headRefName headRefOid isCrossRepository maintainerCanModify
   headRepositoryOwner{ login } headRepository{ nameWithOwner }
   author{ login } authorAssociation createdAt updatedAt changedFiles additions deletions
   labels(first:30){ nodes{ name } }
   files(first:100){ totalCount nodes{ path changeType } }
   autoMergeRequest{ enabledAt mergeMethod enabledBy{ login } }
   mergeQueueEntry{ state position enqueuedAt }
   reviewRequests(first:20){ nodes{ asCodeOwner requestedReviewer{ __typename ... on User{ login } ... on Team{ slug } } } }
   latestOpinionatedReviews(first:30){ nodes{ state author{ login } submittedAt bodyText } }
   reviewThreads(first:100){ totalCount nodes{ isResolved isOutdated path line
     comments(first:3){ totalCount nodes{ author{ login } bodyText createdAt url } } } }
   commits(last:15){ totalCount nodes{ commit{ oid messageHeadline committedDate pushedDate
     signature{ isValid } parents{ totalCount } } } }
   headCommit: commits(last:1){ nodes{ commit{ oid
     statusCheckRollup{ state contexts(first:100){ totalCount pageInfo{ hasNextPage endCursor } nodes{ __typename
       ... on CheckRun{ name conclusion status databaseId startedAt completedAt detailsUrl title summary
         isRequired(pullRequestNumber:$number)
         checkSuite{ app{ slug } workflowRun{ databaseId event runNumber workflow{ name } } } }
       ... on StatusContext{ context state description targetUrl createdAt isRequired(pullRequestNumber:$number) } } } } } } }
   baseRef{ name
     branchProtectionRule{ pattern requiresApprovingReviews requiredApprovingReviewCount requiresCodeOwnerReviews
       requiresConversationResolution requiresCommitSignatures requiresLinearHistory requiresStatusChecks
       requiresStrictStatusChecks requiredStatusCheckContexts dismissesStaleReviews isAdminEnforced requireLastPushApproval } }
  } } }
'@

$script:PRDCommitCheckQuery = @"
query(`$o:String!,`$n:String!,`$oid:GitObjectID!,`$number:Int!,`$after:String){
 repository(owner:`$o,name:`$n){ object(oid:`$oid){ ... on Commit{ oid
  statusCheckRollup{ state contexts(first:100, after:`$after){ totalCount pageInfo{ hasNextPage endCursor } nodes{ __typename
    ... on CheckRun{ name conclusion status databaseId startedAt completedAt detailsUrl title summary
      isRequired(pullRequestNumber:`$number)
      checkSuite{ app{ slug } workflowRun{ databaseId event runNumber workflow{ name } } } }
    ... on StatusContext{ context state description targetUrl createdAt isRequired(pullRequestNumber:`$number) } } } } } } } }
"@

function Get-PRDPullRequestCacheDirectory {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Repo, [Parameter(Mandatory)][int]$Number, [string]$Sha)
    if ($Sha) { return (Get-PRDCachePath -Repo $Repo -Segment "$Number", $Sha) }
    return (Get-PRDCachePath -Repo $Repo -Segment "$Number")
}

function Get-PRDCachedCall {
    <#
    .SYNOPSIS
    Returns a cached REST response from the PR cache directory, or fetches and caches it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][scriptblock]$Fetch,
        [switch]$FromCache,
        [switch]$Raw
    )
    $path = Join-Path $Directory $Name
    if (Test-Path -LiteralPath $path) { return (Read-PRDCache -Path $path -Raw:$Raw) }
    if ($FromCache) { return $null }
    $value = & $Fetch
    if ($null -ne $value) { Write-PRDCache -Path $path -Value $value -Raw:$Raw }
    return $value
}

function Get-PRDStartupAnnotation {
    <#
    .SYNOPSIS
    Reads the annotation text GitHub attaches to a startup_failure run (the red banner on the run page).
    .DESCRIPTION
    The text is what tells an invalid workflow file from GitHub's pull_request_target Actions-policy block
    (t/1062). It is read from the check runs of the run's check suite. GitHub does NOT always return one: for
    run 47022184572 the check suite had no check run at all, so the API held no annotation. When it cannot be
    read this WARNs, naming why, and returns Status 'Unavailable: ...' so the caller falls back to the generic
    startup-failure advice. It never falls back silently.
    .OUTPUTS
    [pscustomobject] { Status = 'Read' | 'Unavailable: <why>'; Text }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Repo, [Parameter(Mandatory)]$Run)
    $unavailable = {
        param([string]$Why)
        Write-Warning "PRDoctor: could not read the annotation of startup_failure run $($Run.id) ($Why); falling back to the generic startup-failure advice."
        [pscustomobject]@{ Status = "Unavailable: $Why"; Text = '' }
    }
    try {
        $suite = if ($Run.PSObject.Properties['check_suite_id']) { $Run.check_suite_id } else { $null }
        if (-not $suite) { return (& $unavailable 'the run record has no check_suite_id') }
        $checkRuns = @(Invoke-PRDApiPaged -Path "repos/$Repo/check-suites/$suite/check-runs" -Property 'check_runs' -MaxPages 2 -AllowStatus 404, 403 | Where-Object { $_ })
        if ($checkRuns.Count -eq 0) { return (& $unavailable "GitHub returned no check run for check suite $suite") }
        $texts = @(foreach ($cr in $checkRuns) {
                foreach ($a in @(Invoke-PRDApi -Path "repos/$Repo/check-runs/$($cr.id)/annotations" -AllowStatus 404, 403)) {
                    if ($a) { (@($a.title, $a.message) | Where-Object { $_ }) -join ': ' }
                }
            })
        if ($texts.Count -eq 0) { return (& $unavailable "its check run(s) carry no annotation") }
        return [pscustomobject]@{ Status = 'Read'; Text = ($texts -join "`n") }
    }
    catch { return (& $unavailable $_.Exception.Message) }
}

function Get-PRDPullRequestData {
    <#
    .SYNOPSIS
    Collects everything the diagnosis engine needs about one PR, in one pass, and caches the raw responses.
    .DESCRIPTION
    One GraphQL query plus targeted REST calls. Raw responses are cached under
    <TEMP>/PRDoctor/<owner>__<name>/<pr>/<headSha>/ so a rerun or -FromCache is fast and the evidence
    can be inspected. Read-only: nothing on GitHub is changed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][int]$Number,
        [switch]$FromCache,
        [string]$AtSha,
        [int]$MaxFailedLogs = 20,
        [int]$QueuedMinutes = 15
    )
    $parts = Split-PRDRepo -Repo $Repo
    $prRoot = Get-PRDPullRequestCacheDirectory -Repo $Repo -Number $Number
    $pointer = Join-Path $prRoot 'latest.txt'

    $graph = $null
    if ($FromCache) {
        $sha = Read-PRDCache -Path $pointer -Raw
        if (-not $sha) { throw [System.IO.FileNotFoundException]::new("No cached data for $Repo#$Number. Run once without -FromCache.") }
        $dir = Get-PRDPullRequestCacheDirectory -Repo $Repo -Number $Number -Sha $sha.Trim()
        $graph = Read-PRDCache -Path (Join-Path $dir 'pr.json')
        if (-not $graph) { throw [System.IO.FileNotFoundException]::new("The cache for $Repo#$Number at $($sha.Trim()) is incomplete. Run once without -FromCache.") }
    }
    else {
        $graph = Invoke-PRDGraphQL -Query $script:PRDCollectQuery -Variables @{ o = $parts.Owner; n = $parts.Name; number = $Number }
        if (-not $graph.repository -or -not $graph.repository.pullRequest) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Pull request $Repo#$Number was not found, or the token cannot read it.")
        }
        # mergeable is computed lazily by GitHub. UNKNOWN means "ask again": recompute and retry once.
        if ($graph.repository.pullRequest.mergeable -eq 'UNKNOWN' -and $graph.repository.pullRequest.state -eq 'OPEN') {
            Start-Sleep -Seconds 3
            $graph = Invoke-PRDGraphQL -Query $script:PRDCollectQuery -Variables @{ o = $parts.Owner; n = $parts.Name; number = $Number }
        }
        $head0 = @($graph.repository.pullRequest.headCommit.nodes)[0]
        $truncated = [bool]($head0 -and $head0.commit.statusCheckRollup -and $head0.commit.statusCheckRollup.contexts.pageInfo.hasNextPage)
        # One page holds 100 checks. A PR with more is read page by page, as is an earlier commit (-AtSha).
        if ($AtSha -or $truncated) {
            $targetOid = if ($AtSha) { $AtSha } else { [string]$graph.repository.pullRequest.headRefOid }
            # Historical view: diagnose the PR as it stood at an earlier head commit. The checks of that
            # commit replace the head commit's. Merge state cannot be reconstructed and is left as-is.
            $pr0 = $graph.repository.pullRequest
            $all = [System.Collections.Generic.List[object]]::new()
            $after = $null
            do {
                $page = (Invoke-PRDGraphQL -Query $script:PRDCommitCheckQuery -Variables @{ o = $parts.Owner; n = $parts.Name; oid = $targetOid; number = $Number; after = $after }).repository.object
                if (-not $page) { throw [System.Management.Automation.ItemNotFoundException]::new("Commit $targetOid was not found in $Repo.") }
                foreach ($c in @($page.statusCheckRollup.contexts.nodes)) { if ($c) { $all.Add($c) } }
                $after = $page.statusCheckRollup.contexts.pageInfo.endCursor
            } while ($page.statusCheckRollup.contexts.pageInfo.hasNextPage -and $all.Count -lt 1000)
            $pr0.headRefOid = $page.oid
            $pr0.headCommit = [pscustomobject]@{ nodes = @([pscustomobject]@{ commit = [pscustomobject]@{ oid = $page.oid
                            statusCheckRollup = [pscustomobject]@{ state = $page.statusCheckRollup.state; contexts = [pscustomobject]@{ totalCount = $all.Count; pageInfo = [pscustomobject]@{ hasNextPage = $false; endCursor = $null }; nodes = $all.ToArray() } } } }) }
            if ($AtSha) { $pr0 | Add-Member -NotePropertyName historical -NotePropertyValue $true -Force }
        }
        $sha = [string]$graph.repository.pullRequest.headRefOid
        $dir = Get-PRDPullRequestCacheDirectory -Repo $Repo -Number $Number -Sha $sha
        Write-PRDCache -Path (Join-Path $dir 'pr.json') -Value $graph
        Write-PRDCache -Path $pointer -Value $sha -Raw
    }
    $pr = $graph.repository.pullRequest
    $sha = [string]$pr.headRefOid
    $base = [string]$pr.baseRefName
    $call = @{ Directory = $dir; FromCache = $FromCache }

    $rules = Get-PRDCachedCall @call -Name 'rules.json' -Fetch {
        , @(Invoke-PRDApiPaged -Path "repos/$Repo/rules/branches/$([uri]::EscapeDataString($base))" -MaxPages 3 -AllowStatus 403, 404)
    }
    $compare = Get-PRDCachedCall @call -Name 'compare.json' -Fetch {
        $c = Invoke-PRDApi -Path "repos/$Repo/compare/$([uri]::EscapeDataString($base))...$sha" -AllowStatus 404, 422
        if ($c) { [pscustomobject]@{ ahead_by = $c.ahead_by; behind_by = $c.behind_by; status = $c.status; merge_base = $c.merge_base_commit.sha } }
    }
    $runs = Get-PRDCachedCall @call -Name 'runs.json' -Fetch {
        , @(Invoke-PRDApiPaged -Path "repos/$Repo/actions/runs?head_sha=$sha" -Property 'workflow_runs' -MaxPages 3 | ForEach-Object {
                [pscustomobject]@{
                    id = $_.id; name = $_.name; event = $_.event; status = $_.status; conclusion = $_.conclusion
                    run_attempt = $_.run_attempt; created_at = $_.created_at; updated_at = $_.updated_at
                    run_started_at = $_.run_started_at; html_url = $_.html_url; path = $_.path
                    check_suite_id = $_.check_suite_id
                }
            })
    }
    # filter=all also returns superseded attempts: a check that failed and then passed on this SHA.
    $allCheckRuns = Get-PRDCachedCall @call -Name 'check-runs-all.json' -Fetch {
        , @(Invoke-PRDApiPaged -Path "repos/$Repo/commits/$sha/check-runs?filter=all" -Property 'check_runs' -MaxPages 5 -AllowStatus 404, 422 | ForEach-Object {
                [pscustomobject]@{ id = $_.id; name = $_.name; status = $_.status; conclusion = $_.conclusion; started_at = $_.started_at; completed_at = $_.completed_at; app = $_.app.slug }
            })
    }
    $baseCheckRuns = Get-PRDCachedCall @call -Name 'base-check-runs.json' -Fetch {
        , @(Invoke-PRDApiPaged -Path "repos/$Repo/commits/$([uri]::EscapeDataString($base))/check-runs" -Property 'check_runs' -MaxPages 3 -AllowStatus 404, 422 | ForEach-Object {
                [pscustomobject]@{ id = $_.id; name = $_.name; status = $_.status; conclusion = $_.conclusion; completed_at = $_.completed_at; app = $_.app.slug }
            })
    }
    $platform = Get-PRDCachedCall @call -Name 'githubstatus.json' -Fetch {
        try {
            $s = Invoke-RestMethod -Uri 'https://www.githubstatus.com/api/v2/summary.json' -TimeoutSec 15 -ErrorAction Stop
            [pscustomobject]@{
                indicator = $s.status.indicator; description = $s.status.description
                incidents = @($s.incidents | ForEach-Object { [pscustomobject]@{ name = $_.name; status = $_.status; impact = $_.impact; shortlink = $_.shortlink } })
                components = @($s.components | Where-Object { $_.status -ne 'operational' } | ForEach-Object { [pscustomobject]@{ name = $_.name; status = $_.status } })
            }
        }
        catch { [pscustomobject]@{ indicator = 'unknown'; description = "githubstatus.com could not be read: $($_.Exception.Message)"; incidents = @(); components = @() } }
    }

    # Checks on the head commit, with the failed ones enriched by a trimmed log.
    $headCommit = @($pr.headCommit.nodes)[0]
    $contexts = @()
    if ($headCommit -and $headCommit.commit.statusCheckRollup) { $contexts = @($headCommit.commit.statusCheckRollup.contexts.nodes | Where-Object { $_ }) }
    $red = @('FAILURE', 'TIMED_OUT', 'STARTUP_FAILURE', 'ACTION_REQUIRED', 'ERROR')
    # Logs are fetched for the latest failed run of each distinct job, so one job that reported several
    # times cannot use up the budget.
    $logJobIds = @($contexts | Where-Object { $_.__typename -eq 'CheckRun' -and [string]$_.conclusion -in $red -and $_.checkSuite -and $_.checkSuite.app -and $_.checkSuite.app.slug -eq 'github-actions' } |
            Group-Object { "$($_.name)|$(if ($_.checkSuite.workflowRun -and $_.checkSuite.workflowRun.workflow) { $_.checkSuite.workflowRun.workflow.name })" } |
            ForEach-Object { ($_.Group | Sort-Object { if ($_.completedAt) { [datetime]$_.completedAt } else { [datetime]::MinValue } } | Select-Object -Last 1).databaseId } |
            Select-Object -First $MaxFailedLogs)
    $checks = foreach ($c in $contexts) {
        $isRun = $c.__typename -eq 'CheckRun'
        $suite = if ($isRun) { $c.checkSuite } else { $null }
        $run = if ($suite) { $suite.workflowRun } else { $null }
        $app = if ($suite -and $suite.app) { [string]$suite.app.slug } elseif ($isRun) { '' } else { 'status' }
        $conclusion = if ($isRun) { [string]$c.conclusion } else { [string]$c.state }
        $check = [ordered]@{
            Name = if ($isRun) { [string]$c.name } else { [string]$c.context }
            Workflow = if ($run -and $run.workflow) { [string]$run.workflow.name } else { '' }
            Event = if ($run) { [string]$run.event } else { '' }
            App = $app
            Status = if ($isRun) { [string]$c.status } else { 'COMPLETED' }
            Conclusion = $conclusion
            IsRequired = [bool]$c.isRequired
            JobId = if ($isRun) { $c.databaseId } else { $null }
            RunId = if ($run) { $run.databaseId } else { $null }
            StartedAt = if ($isRun) { $c.startedAt } else { $c.createdAt }
            CompletedAt = if ($isRun) { $c.completedAt } else { $c.createdAt }
            Url = if ($isRun) { [string]$c.detailsUrl } else { [string]$c.targetUrl }
            OutputTitle = if ($isRun) { [string]$c.title } else { [string]$c.description }
            OutputSummary = if ($isRun) { [string]$c.summary } else { '' }
            FailedStep = ''
            Steps = @()
            Log = $null
        }
        if ($conclusion -in $red -and $isRun -and $app -eq 'github-actions' -and $c.databaseId -in $logJobIds) {
            $jobId = $c.databaseId
            $job = Get-PRDCachedCall @call -Name "jobs/$jobId.json" -Fetch { Invoke-PRDApi -Path "repos/$Repo/actions/jobs/$jobId" -AllowStatus 404, 410 }
            if ($job) {
                $check.Steps = @($job.steps | ForEach-Object { [pscustomobject]@{ Number = $_.number; Name = $_.name; Conclusion = $_.conclusion } })
                $failedStep = @($job.steps | Where-Object { $_.conclusion -in 'failure', 'timed_out' }) | Select-Object -First 1
                if ($failedStep) { $check.FailedStep = [string]$failedStep.name }
            }
            $log = Get-PRDCachedCall @call -Name "jobs/$jobId.log" -Raw -Fetch { Invoke-PRDApi -Path "repos/$Repo/actions/jobs/$jobId/logs" -Raw -AllowStatus 404, 410 }
            if ($log) { $check.Log = Get-PRDLogExcerpt -Text $log }
        }
        if ($conclusion -in $red -and -not $check.Log -and ($check.OutputTitle -or $check.OutputSummary)) {
            $text = (@($check.OutputTitle) + @(($check.OutputSummary -split "`r?`n") | Select-Object -First 40)) -join "`n"
            $failLine = @($text -split "`n" | Where-Object { $_ -match '\bFAIL\b|\bfail(ed|ure)?\b|\bblocked\b|\berror\b' }) | Select-Object -First 1
            $anchor = if ($failLine) { [string]$failLine } else { [string]$check.OutputTitle }
            $check.Log = [pscustomobject]@{ Excerpt = $text; Anchor = $anchor; Signature = (Get-PRDLogSignature -Line $anchor); Step = ''; AnchorKind = 'Output' }
        }
        [pscustomobject]$check
    }

    # Workflow files of the runs that have a failed job: their "needs:" edges tell root cause from cascade.
    $checks = @($checks)
    $workflowFiles = [ordered]@{}
    $failedRunIds = @($checks | Where-Object { $_.Conclusion -in $red -and $_.RunId } | ForEach-Object { "$($_.RunId)" } | Select-Object -Unique)
    foreach ($run in @($runs | Where-Object { $_ -and "$($_.id)" -in $failedRunIds })) {
        $path = [string]$run.path
        if (-not $path -or $workflowFiles.Contains($path) -or $path -notmatch '\.ya?ml$') { continue }
        $name = 'workflows/' + ($path -replace '[\\/]', '__')
        $text = Get-PRDCachedCall @call -Name $name -Raw -Fetch {
            $encoded = (($path -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
            $content = Invoke-PRDApi -Path "repos/$Repo/contents/${encoded}?ref=$sha" -Accept 'application/vnd.github.raw+json' -Raw -AllowStatus 404, 403
            if (-not $content) { $content = Invoke-PRDApi -Path "repos/$Repo/contents/${encoded}?ref=$([uri]::EscapeDataString($base))" -Accept 'application/vnd.github.raw+json' -Raw -AllowStatus 404, 403 }
            $content
        }
        if ($text) { $workflowFiles[$path] = [string]$text }
    }

    # Workflow runs in states the PR page hides.
    $now = [datetime]::UtcNow
    $hiddenRuns = @($runs | Where-Object { $_ } | ForEach-Object {
            $age = ($now - ([datetime]$_.created_at).ToUniversalTime()).TotalMinutes
            $state = if ($_.conclusion -eq 'action_required') { 'ActionRequired' }
            elseif ($_.conclusion -eq 'startup_failure') { 'StartupFailure' }
            elseif ($_.status -in 'queued', 'waiting', 'pending', 'requested' -and $age -gt $QueuedMinutes) { 'QueuedTooLong' }
            else { $null }
            if ($state) {
                # t/1062: a startup_failure's annotation tells a policy block from an invalid file.
                $note = [pscustomobject]@{ Status = ''; Text = '' }
                if ($state -eq 'StartupFailure') {
                    $run = $_
                    # Only a READ annotation is cached: an unavailable one is retried (and WARNs) on the next run, never replayed silently.
                    $miss = @{}
                    $note = Get-PRDCachedCall @call -Name "startup-annotation-$($run.id).json" -Fetch {
                        $r = Get-PRDStartupAnnotation -Repo $Repo -Run $run
                        if ($r.Status -eq 'Read') { $r } else { $miss.Value = $r; $null }
                    }
                    if (-not $note -and $miss.ContainsKey('Value')) { $note = $miss.Value }
                    elseif (-not $note) {
                        Write-Warning "PRDoctor: the annotation of startup_failure run $($run.id) is not in the cache; falling back to the generic startup-failure advice."
                        $note = [pscustomobject]@{ Status = 'Unavailable: not in the cache'; Text = '' }
                    }
                }
                [pscustomobject]@{ State = $state; RunId = $_.id; Name = $_.name; Event = $_.event; Status = $_.status; AgeMinutes = [int]$age; Url = $_.html_url; Path = $_.path; Annotation = [string]$note.Text; AnnotationStatus = [string]$note.Status }
            }
        })

    $threads = @($pr.reviewThreads.nodes | Where-Object { $_ -and -not $_.isResolved } | ForEach-Object {
            $first = @($_.comments.nodes)[0]
            [pscustomobject]@{
                Path = [string]$_.path; Line = $_.line; IsOutdated = [bool]$_.isOutdated
                Author = if ($first -and $first.author) { [string]$first.author.login } else { '' }
                Ask = if ($first) { [string]$first.bodyText } else { '' }
                Url = if ($first) { [string]$first.url } else { '' }
                Replies = $_.comments.totalCount - 1
            }
        })

    [pscustomobject]@{
        PSTypeName      = 'PRDoctor.PullRequestData'
        Repo            = $Repo
        Number          = $Number
        HeadSha         = $sha
        CacheDirectory  = $dir
        FromCache       = [bool]$FromCache
        PullRequest     = $pr
        Repository      = $graph.repository
        Protection      = $pr.baseRef.branchProtectionRule
        Rules           = @($rules | Where-Object { $_ })
        Compare         = $compare
        Checks          = @($checks)
        ChecksTruncated = [bool]($headCommit -and $headCommit.commit.statusCheckRollup -and $headCommit.commit.statusCheckRollup.contexts.pageInfo.hasNextPage)
        WorkflowRuns    = @($runs | Where-Object { $_ })
        WorkflowFiles   = [pscustomobject]$workflowFiles
        Historical      = [bool]($pr.PSObject.Properties['historical'] -and $pr.historical)
        HiddenRuns      = $hiddenRuns
        AllCheckRuns    = @($allCheckRuns | Where-Object { $_ })
        BaseCheckRuns   = @($baseCheckRuns | Where-Object { $_ })
        PlatformStatus  = $platform
        UnresolvedThreads = $threads
        ChangesRequested  = @($pr.latestOpinionatedReviews.nodes | Where-Object { $_ -and $_.state -eq 'CHANGES_REQUESTED' } | ForEach-Object {
                [pscustomobject]@{ Author = if ($_.author) { [string]$_.author.login } else { '' }; SubmittedAt = $_.submittedAt; Ask = [string]$_.bodyText }
            })
    }
}
