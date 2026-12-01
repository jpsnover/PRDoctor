Set-StrictMode -Version Latest

$script:PRDRedConclusions = @('FAILURE', 'TIMED_OUT', 'STARTUP_FAILURE', 'ACTION_REQUIRED', 'ERROR')
$script:PRDGreenConclusions = @('SUCCESS')

$script:PRDHarvestQuery = @'
query($o:String!,$n:String!,$first:Int!,$after:String,$commits:Int!){
 rateLimit{ cost remaining resetAt }
 repository(owner:$o,name:$n){
  pullRequests(first:$first, after:$after, states:[MERGED,CLOSED], orderBy:{field:CREATED_AT,direction:DESC}){
   pageInfo{ hasNextPage endCursor }
   nodes{
    number title url state merged createdAt closedAt isCrossRepository
    author{ login } authorAssociation headRefName baseRefName changedFiles
    labels(first:10){ nodes{ name } }
    commits(last:$commits){ totalCount nodes{ commit{ oid messageHeadline committedDate parents{ totalCount }
      statusCheckRollup{ state contexts(first:100){ totalCount nodes{ __typename
        ... on CheckRun{ name conclusion databaseId startedAt completedAt checkSuite{ app{ slug } workflowRun{ databaseId event workflow{ name } } } }
        ... on StatusContext{ context state createdAt } } } } } } }
    reviewThreads(first:40){ totalCount nodes{ isResolved isOutdated path line comments(first:1){ nodes{ author{ login } bodyText createdAt } } } }
    reviews(first:20, states:[CHANGES_REQUESTED]){ totalCount nodes{ author{ login } submittedAt bodyText } }
    timelineItems(first:40, itemTypes:[HEAD_REF_FORCE_PUSHED_EVENT, REMOVED_FROM_MERGE_QUEUE_EVENT, AUTO_MERGE_DISABLED_EVENT]){ nodes{ __typename
      ... on RemovedFromMergeQueueEvent{ reason createdAt }
      ... on AutoMergeDisabledEvent{ reason createdAt }
      ... on HeadRefForcePushedEvent{ createdAt } } }
    comments(last:3){ nodes{ author{ login } bodyText createdAt } }
   } } } }
'@

function Limit-PRDText {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][string]$Text, [int]$Length = 300)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $t = ($Text -replace '\s+', ' ').Trim()
    if ($t.Length -gt $Length) { return $t.Substring(0, $Length) + '...' }
    return $t
}

function Get-PRDHarvestPullRequest {
    <#
    .SYNOPSIS
    Collects the most recent merged and closed pull requests of a repo with per-commit check results.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repo,
        [int]$Count = 500,
        [switch]$Refresh
    )
    $cachePath = Get-PRDCachePath -Repo $Repo -Segment '_harvest', "prs-$Count.json"
    if (-not $Refresh) {
        $cached = Read-PRDCache -Path $cachePath
        if ($cached) { return @($cached) }
    }
    $parts = Split-PRDRepo -Repo $Repo
    $partialPath = Get-PRDCachePath -Repo $Repo -Segment '_harvest', "prs-$Count.partial.json"
    $all = [System.Collections.Generic.List[object]]::new()
    $after = $null
    $partial = if ($Refresh) { $null } else { Read-PRDCache -Path $partialPath }
    if ($partial) {
        foreach ($item in @($partial.Items)) { $all.Add($item) }
        $after = $partial.After
    }
    # A page that times out (HTTP 502/504) is retried smaller: fewer PRs first, then fewer commits per PR.
    $sizes = @(@(8, 40), @(4, 40), @(2, 40), @(1, 40), @(1, 15), @(1, 6), @(1, 2))
    $level = 0
    $done = $false
    while (-not $done -and $all.Count -lt $Count) {
        $take = [Math]::Min($sizes[$level][0], $Count - $all.Count)
        $variables = @{ o = $parts.Owner; n = $parts.Name; first = $take; after = $after; commits = $sizes[$level][1] }
        try {
            $data = Invoke-PRDGraphQL -Query $script:PRDHarvestQuery -Variables $variables -MaxRetry 1
        }
        catch {
            if ($level -ge $sizes.Count - 1) { throw }
            $level++
            Write-Verbose "GraphQL page failed ($($_.Exception.Message.Substring(0, [Math]::Min(80, $_.Exception.Message.Length)))). Retrying at size $($sizes[$level] -join 'x')."
            continue
        }
        $connection = $data.repository.pullRequests
        foreach ($node in @($connection.nodes)) { if ($node) { $all.Add($node) } }
        $after = $connection.pageInfo.endCursor
        $done = -not $connection.pageInfo.hasNextPage
        Write-PRDCache -Path $partialPath -Value ([pscustomobject]@{ After = $after; Items = $all.ToArray() })
        Write-Progress -Activity "Harvesting $Repo" -Status "$($all.Count) / $Count pull requests" -PercentComplete (100 * $all.Count / $Count)
        if ($level -gt 0 -and $sizes[$level][0] -eq 1) { $level = 2 } elseif ($level -gt 0) { $level-- }
        if ($data.rateLimit.remaining -lt 100) {
            $wait = [int]([datetime]$data.rateLimit.resetAt - [datetime]::UtcNow).TotalSeconds + 5
            if ($wait -gt 0) {
                Write-Warning "GraphQL budget nearly spent. Waiting $wait s."
                Start-Sleep -Seconds $wait
            }
        }
    }
    Write-Progress -Activity "Harvesting $Repo" -Completed
    Write-PRDCache -Path $cachePath -Value $all.ToArray()
    Remove-Item -LiteralPath $partialPath -ErrorAction Ignore
    return $all.ToArray()
}
$script:PRDContextQuery = @"
query(`$o:String!,`$n:String!,`$oid:GitObjectID!,`$after:String){
 repository(owner:`$o,name:`$n){ object(oid:`$oid){ ... on Commit{
  statusCheckRollup{ contexts(first:100, after:`$after){ pageInfo{ hasNextPage endCursor } nodes{ __typename
    ... on CheckRun{ name conclusion databaseId startedAt completedAt checkSuite{ app{ slug } workflowRun{ databaseId event workflow{ name } } } }
    ... on StatusContext{ context state createdAt } } } } } } } }
"@

function Complete-PRDHarvestContext {
    <#
    .SYNOPSIS
    Fetches the full check list of commits whose rollup had more than the 100 checks one page returns.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$Repo, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$PullRequest)
    $parts = Split-PRDRepo -Repo $Repo
    $completed = 0
    foreach ($pr in $PullRequest) {
        foreach ($node in @($pr.commits.nodes)) {
            $rollup = $node.commit.statusCheckRollup
            if (-not $rollup -or $rollup.contexts.totalCount -le @($rollup.contexts.nodes).Count) { continue }
            $all = [System.Collections.Generic.List[object]]::new()
            $after = $null
            try {
                do {
                    $data = Invoke-PRDGraphQL -Query $script:PRDContextQuery -Variables @{ o = $parts.Owner; n = $parts.Name; oid = $node.commit.oid; after = $after }
                    $page = $data.repository.object.statusCheckRollup.contexts
                    foreach ($c in @($page.nodes)) { if ($c) { $all.Add($c) } }
                    $after = $page.pageInfo.endCursor
                } while ($page.pageInfo.hasNextPage -and $all.Count -lt 1000)
            }
            catch {
                Write-Verbose "Could not complete checks of $($node.commit.oid): $($_.Exception.Message)"
                continue
            }
            $rollup.contexts.nodes = $all.ToArray()
            $rollup.contexts.totalCount = $all.Count
            $completed++
        }
    }
    return $completed
}

function Get-PRDCheckIdentity {
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Workflow, [string]$App, [string]$Name)
    if ($Workflow) { return "$Workflow/$Name" }
    if ($App -and $App -ne 'github-actions') { return "app:$App/$Name" }
    return "/$Name"
}

function ConvertTo-PRDCheckKey {
    <#
    .SYNOPSIS
    Folds shard numbers out of a check identity so "test (3)" and "test (5)" cluster together.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Identity)
    return ($Identity -replace '\(\d+\)', '(n)' -replace '\b\d+/\d+\b', 'n/n')
}

function Get-PRDCommitCheck {
    <#
    .SYNOPSIS
    Flattens the status check rollup of one commit node into simple check records.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Commit)
    $rollup = $Commit.statusCheckRollup
    if (-not $rollup) { return }
    foreach ($c in @($rollup.contexts.nodes)) {
        if (-not $c) { continue }
        if ($c.__typename -eq 'CheckRun') {
            $suite = $c.checkSuite
            $run = if ($suite) { $suite.workflowRun } else { $null }
            $workflow = if ($run -and $run.workflow) { [string]$run.workflow.name } else { '' }
            $app = if ($suite -and $suite.app) { [string]$suite.app.slug } else { '' }
            [pscustomobject]@{
                Identity   = Get-PRDCheckIdentity -Workflow $workflow -App $app -Name $c.name
                Name       = [string]$c.name
                Workflow   = $workflow
                Event      = if ($run) { [string]$run.event } else { '' }
                App        = $app
                Conclusion = [string]$c.conclusion
                JobId      = $c.databaseId
                RunId      = if ($run) { $run.databaseId } else { $null }
                At         = if ($c.completedAt) { [datetime]$c.completedAt } elseif ($c.startedAt) { [datetime]$c.startedAt } else { [datetime]::MinValue }
            }
        }
        else {
            [pscustomobject]@{
                Identity   = "status/$($c.context)"
                Name       = [string]$c.context
                Workflow   = ''
                Event      = ''
                App        = 'status'
                Conclusion = [string]$c.state
                JobId      = $null
                RunId      = $null
                At         = if ($c.createdAt) { [datetime]$c.createdAt } else { [datetime]::MinValue }
            }
        }
    }
}

function Find-PRDTransition {
    <#
    .SYNOPSIS
    Finds red-to-green transitions in one harvested pull request.
    .DESCRIPTION
    Kinds:
      CodeFix     - a check failed on one head SHA and passed on a later SHA.
      Retrigger   - a check failed and later passed on the SAME SHA in a new run (no code change).
      Unrecovered - a check was still red on the last SHA that reported it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$PullRequest, [Parameter(Mandatory)][string]$Repo)

    $commits = @($PullRequest.commits.nodes | ForEach-Object { $_.commit })
    $snapshots = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $commits.Count; $i++) {
        $checks = @(Get-PRDCommitCheck -Commit $commits[$i])
        if ($checks.Count -eq 0) { continue }
        $byId = @{}
        foreach ($group in ($checks | Group-Object Identity)) {
            $decisive = @($group.Group | Where-Object { $_.Conclusion -in $script:PRDRedConclusions -or $_.Conclusion -in $script:PRDGreenConclusions } | Sort-Object At)
            if ($decisive.Count -eq 0) { continue }
            $byId[$group.Name] = $decisive
        }
        $snapshots.Add([pscustomobject]@{ Index = $i; Sha = $commits[$i].oid; Checks = $byId })
    }

    $pending = @{}
    $base = @{
        Repo = $Repo; Pr = $PullRequest.number; PrUrl = $PullRequest.url; PrState = $PullRequest.state
        PrTitle = Limit-PRDText -Text $PullRequest.title -Length 140
    }
    foreach ($snap in $snapshots) {
        $redHere = @($snap.Checks.Keys | Where-Object { $snap.Checks[$_][-1].Conclusion -in $script:PRDRedConclusions })
        foreach ($id in $snap.Checks.Keys) {
            $runs = $snap.Checks[$id]
            $final = $runs[-1]
            $firstRed = $runs | Where-Object { $_.Conclusion -in $script:PRDRedConclusions } | Select-Object -First 1
            $finalGreen = $final.Conclusion -in $script:PRDGreenConclusions

            if ($finalGreen -and $pending.ContainsKey($id)) {
                $p = $pending[$id]
                $pending.Remove($id)
                $fix = @($commits[($p.Index + 1)..$snap.Index] | ForEach-Object { [pscustomobject]@{ Sha = $_.oid; Message = [string]$_.messageHeadline; Parents = $_.parents.totalCount } })
                [pscustomobject]($base + @{
                        Kind = 'CodeFix'; Identity = $id; CheckKey = ConvertTo-PRDCheckKey -Identity $id
                        Check = $p.Run.Name; Workflow = $p.Run.Workflow; Event = $p.Run.Event; App = $p.Run.App
                        RedSha = $p.Sha; GreenSha = $snap.Sha; JobId = $p.Run.JobId; RunId = $p.Run.RunId
                        RedStreak = $p.Streak; CoFailures = $p.CoFailures; FixCommits = $fix
                    })
            }
            if ($finalGreen -and $firstRed -and $firstRed.At -lt $final.At) {
                [pscustomobject]($base + @{
                        Kind = 'Retrigger'; Identity = $id; CheckKey = ConvertTo-PRDCheckKey -Identity $id
                        Check = $firstRed.Name; Workflow = $firstRed.Workflow; Event = $firstRed.Event; App = $firstRed.App
                        RedSha = $snap.Sha; GreenSha = $snap.Sha; JobId = $firstRed.JobId; RunId = $firstRed.RunId
                        RedStreak = 1; CoFailures = @($redHere | Where-Object { $_ -ne $id }); FixCommits = @()
                    })
            }
            if (-not $finalGreen) {
                $streak = if ($pending.ContainsKey($id)) { $pending[$id].Streak + 1 } else { 1 }
                $pending[$id] = [pscustomobject]@{
                    Index = $snap.Index; Sha = $snap.Sha; Run = $final; Streak = $streak
                    CoFailures = @($redHere | Where-Object { $_ -ne $id })
                }
            }
        }
    }
    foreach ($id in $pending.Keys) {
        $p = $pending[$id]
        [pscustomobject]($base + @{
                Kind = 'Unrecovered'; Identity = $id; CheckKey = ConvertTo-PRDCheckKey -Identity $id
                Check = $p.Run.Name; Workflow = $p.Run.Workflow; Event = $p.Run.Event; App = $p.Run.App
                RedSha = $p.Sha; GreenSha = $null; JobId = $p.Run.JobId; RunId = $p.Run.RunId
                RedStreak = $p.Streak; CoFailures = $p.CoFailures; FixCommits = @()
            })
    }
}

function Get-PRDFailureEvidence {
    <#
    .SYNOPSIS
    Fetches and trims the failure evidence of one check run (job log, or check-run output for app checks).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)]$JobId,
        [string]$App = 'github-actions',
        [switch]$Refresh
    )
    $cachePath = Get-PRDCachePath -Repo $Repo -Segment '_harvest', 'evidence', "$JobId.json"
    if (-not $Refresh) {
        $cached = Read-PRDCache -Path $cachePath
        if ($cached) {
            # Re-anchor the stored excerpt so improvements to the anchor rules apply without a new download.
            if ($cached.Source -eq 'log' -and $cached.Excerpt) {
                $again = Get-PRDLogExcerpt -Text $cached.Excerpt -Cleaned -Context 60
                $cached.Anchor = $again.Anchor
                $cached.Signature = $again.Signature
                $cached.AnchorKind = $again.AnchorKind
            }
            return $cached
        }
    }
    $evidence = [ordered]@{ JobId = $JobId; Source = ''; FailedStep = ''; Excerpt = ''; Anchor = ''; Signature = ''; AnchorKind = 'None'; Attempt = 1 }
    if ($App -eq 'github-actions' -or -not $App) {
        $job = Invoke-PRDApi -Path "repos/$Repo/actions/jobs/$JobId" -AllowStatus 404, 410
        if ($job) {
            $failed = @($job.steps | Where-Object { $_.conclusion -in 'failure', 'timed_out' }) | Select-Object -First 1
            if ($failed) { $evidence.FailedStep = [string]$failed.name }
            $evidence.Attempt = $job.run_attempt
        }
        $log = Invoke-PRDApi -Path "repos/$Repo/actions/jobs/$JobId/logs" -Raw -AllowStatus 404, 410
        if ($log) {
            $x = Get-PRDLogExcerpt -Text $log
            $evidence.Source = 'log'
            $evidence.Excerpt = $x.Excerpt
            $evidence.Anchor = $x.Anchor
            $evidence.Signature = $x.Signature
            $evidence.AnchorKind = $x.AnchorKind
            if (-not $evidence.FailedStep -and $x.Step) { $evidence.FailedStep = Limit-PRDText -Text $x.Step -Length 120 }
        }
        else {
            $evidence.Source = 'log-expired'
        }
    }
    if (-not $evidence.Excerpt) {
        $run = Invoke-PRDApi -Path "repos/$Repo/check-runs/$JobId" -AllowStatus 404, 410
        if ($run -and $run.output -and ($run.output.title -or $run.output.summary)) {
            $title = [string]$run.output.title
            $summary = [string]$run.output.summary
            $lines = @($summary -split "`r?`n")
            $evidence.Source = 'check-output'
            $evidence.Excerpt = (@($title) + @($lines | Select-Object -First 40)) -join "`n"
            $failLine = $lines | Where-Object { $_ -match '\bFAIL\b|\bfail(ed|ure)?\b|\bblocked\b|\berror\b' -and $_ -notmatch '^\s*#?\d+ at ' } | Select-Object -First 1
            $evidence.Anchor = if ($failLine) { [string]$failLine } else { $title }
            $evidence.Signature = Get-PRDLogSignature -Line $evidence.Anchor
            $evidence.AnchorKind = 'Output'
        }
    }
    $result = [pscustomobject]$evidence
    Write-PRDCache -Path $cachePath -Value $result
    return $result
}

function Get-PRDFixDiff {
    <#
    .SYNOPSIS
    Summarises the diff between a red SHA and the green SHA that fixed it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][string]$RedSha,
        [Parameter(Mandatory)][string]$GreenSha,
        [switch]$Refresh
    )
    $cachePath = Get-PRDCachePath -Repo $Repo -Segment '_harvest', 'compare', "$($RedSha.Substring(0, 12))_$($GreenSha.Substring(0, 12)).json"
    if (-not $Refresh) {
        $cached = Read-PRDCache -Path $cachePath
        if ($cached) { return $cached }
    }
    $compare = Invoke-PRDApi -Path "repos/$Repo/compare/$RedSha...$GreenSha" -AllowStatus 404, 422
    $files = @()
    $patch = ''
    if ($compare -and $compare.PSObject.Properties['files']) {
        $files = @($compare.files | Select-Object -First 40 | ForEach-Object {
                [pscustomobject]@{ Path = [string]$_.filename; Status = [string]$_.status; Add = $_.additions; Del = $_.deletions }
            })
        $budget = 60
        $chunks = foreach ($f in @($compare.files | Sort-Object { $_.changes } | Select-Object -First 4)) {
            if ($budget -le 0 -or -not $f.PSObject.Properties['patch']) { continue }
            $lines = @(([string]$f.patch -split "`n") | Select-Object -First ([Math]::Min(20, $budget)))
            $budget -= $lines.Count
            "--- $($f.filename)`n" + ($lines -join "`n")
        }
        $patch = @($chunks) -join "`n"
    }
    $result = [pscustomobject]@{ RedSha = $RedSha; GreenSha = $GreenSha; Files = $files; FileCount = if ($compare) { @($compare.files).Count } else { 0 }; Patch = $patch }
    Write-PRDCache -Path $cachePath -Value $result
    return $result
}

function Get-PRDHarvestRerun {
    <#
    .SYNOPSIS
    Finds workflow runs that went green on a later attempt: the jobs a plain rerun fixed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][datetime]$Since,
        [string[]]$EventName = @('pull_request', 'pull_request_target', 'merge_group'),
        [int]$MaxPagesPerDay = 10,
        [switch]$Refresh
    )
    $cachePath = Get-PRDCachePath -Repo $Repo -Segment '_harvest', "reruns-$($Since.ToString('yyyyMMdd')).json"
    if (-not $Refresh) {
        $cached = Read-PRDCache -Path $cachePath
        if ($cached) { return @($cached.Items) }
    }
    $items = [System.Collections.Generic.List[object]]::new()
    $scanned = 0
    $day = $Since.ToUniversalTime().Date
    $today = [datetime]::UtcNow.Date
    $firstDay = $day
    # The runs API returns at most 1000 results per query. An event with fewer runs than that in the
    # whole window is read in one query; busier events are read one day at a time.
    $wholeWindow = @{}
    foreach ($e in $EventName) {
        $probe = Invoke-PRDApi -Path "repos/$Repo/actions/runs?event=$e&status=success&created=%3E%3D$($day.ToString('yyyy-MM-dd'))&per_page=1"
        if ($probe -and $probe.total_count -lt 1000) { $wholeWindow[$e] = $true }
    }
    while ($day -le $today) {
        $stamp = $day.ToString('yyyy-MM-dd')
        Write-Progress -Activity "Scanning reruns in $Repo" -Status $stamp
        foreach ($e in $EventName) {
            if ($wholeWindow.ContainsKey($e) -and $day -ne $firstDay) { continue }
            $filter = if ($wholeWindow.ContainsKey($e)) { "%3E%3D$stamp" } else { $stamp }
            $runs = Invoke-PRDApiPaged -Path "repos/$Repo/actions/runs?event=$e&status=success&created=$filter" -Property 'workflow_runs' -MaxPages $MaxPagesPerDay
            foreach ($run in $runs) {
                $scanned++
                if ($run.run_attempt -le 1) { continue }
                $jobs = @(Invoke-PRDApiPaged -Path "repos/$Repo/actions/runs/$($run.id)/attempts/1/jobs" -Property 'jobs' -MaxPages 3 -AllowStatus 404)
                foreach ($job in ($jobs | Where-Object { $_.conclusion -in 'failure', 'timed_out' })) {
                    $prNumber = $null
                    if ($run.pull_requests -and @($run.pull_requests).Count -gt 0) { $prNumber = @($run.pull_requests)[0].number }
                    $items.Add([pscustomobject]@{
                            RunId = $run.id; Workflow = [string]$run.name; Event = [string]$run.event; HeadSha = [string]$run.head_sha
                            HeadBranch = [string]$run.head_branch; Attempts = $run.run_attempt; JobId = $job.id; JobName = [string]$job.name
                            Pr = $prNumber; Url = [string]$run.html_url
                        })
                }
            }
        }
        $day = $day.AddDays(1)
    }
    Write-Progress -Activity "Scanning reruns in $Repo" -Completed
    Write-PRDCache -Path $cachePath -Value ([pscustomobject]@{ Scanned = $scanned; Items = $items.ToArray() })
    return $items.ToArray()
}

function Get-PRDPullRequestEvent {
    <#
    .SYNOPSIS
    Extracts the non-check history of one harvested PR: review threads, base syncs, queue removals, closure.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$PullRequest, [Parameter(Mandatory)][string]$Repo)

    $commits = @($PullRequest.commits.nodes | ForEach-Object { $_.commit })
    $lastCommitAt = if ($commits.Count) { [datetime]$commits[-1].committedDate } else { [datetime]::MinValue }
    $threads = @($PullRequest.reviewThreads.nodes | Where-Object { $_ } | ForEach-Object {
            $first = @($_.comments.nodes)[0]
            $at = if ($first) { [datetime]$first.createdAt } else { [datetime]::MinValue }
            [pscustomobject]@{
                Path = [string]$_.path; Line = $_.line; Resolved = [bool]$_.isResolved; Outdated = [bool]$_.isOutdated
                Author = if ($first -and $first.author) { [string]$first.author.login } else { '' }
                Ask = if ($first) { Limit-PRDText -Text $first.bodyText -Length 240 } else { '' }
                FixedByCommit = [bool]($_.isResolved -and ($_.isOutdated -or $lastCommitAt -gt $at))
            }
        })
    $timeline = @($PullRequest.timelineItems.nodes | Where-Object { $_ })
    $closeReason = ''
    if ($PullRequest.state -eq 'CLOSED') {
        $closeReason = (@($PullRequest.comments.nodes | Where-Object { $_ } | ForEach-Object { Limit-PRDText -Text $_.bodyText -Length 300 }) | Select-Object -Last 1)
    }
    [pscustomobject]@{
        Repo = $Repo; Pr = $PullRequest.number; PrUrl = $PullRequest.url; State = $PullRequest.state
        Title = Limit-PRDText -Text $PullRequest.title -Length 140
        Author = if ($PullRequest.author) { [string]$PullRequest.author.login } else { '' }
        Base = [string]$PullRequest.baseRefName; Head = [string]$PullRequest.headRefName
        CommitCount = $PullRequest.commits.totalCount
        BaseMerges = @($commits | Where-Object { $_.parents.totalCount -gt 1 }).Count
        ForcePushes = @($timeline | Where-Object { $_.__typename -eq 'HeadRefForcePushedEvent' }).Count
        QueueRemovals = @($timeline | Where-Object { $_.__typename -eq 'RemovedFromMergeQueueEvent' } | ForEach-Object { [string]$_.reason })
        AutoMergeDisabled = @($timeline | Where-Object { $_.__typename -eq 'AutoMergeDisabledEvent' } | ForEach-Object { [string]$_.reason })
        ChangesRequested = @($PullRequest.reviews.nodes | Where-Object { $_ } | ForEach-Object {
                [pscustomobject]@{ Author = if ($_.author) { [string]$_.author.login } else { '' }; Ask = Limit-PRDText -Text $_.bodyText -Length 240 }
            })
        Threads = $threads
        CloseReason = [string]$closeReason
        Labels = @($PullRequest.labels.nodes | Where-Object { $_ } | ForEach-Object { [string]$_.name })
    }
}

function Invoke-PRDHarvest {
    <#
    .SYNOPSIS
    Harvests one repo: PRs, transitions with evidence, rerun-fixed jobs and PR-level events.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repo,
        [int]$Count = 500,
        [int]$MaxEvidencePerCheck = 40,
        [switch]$SkipRerunScan,
        [switch]$Refresh
    )
    $prs = @(Get-PRDHarvestPullRequest -Repo $Repo -Count $Count -Refresh:$Refresh)
    if ((Complete-PRDHarvestContext -Repo $Repo -PullRequest $prs) -gt 0) {
        Write-PRDCache -Path (Get-PRDCachePath -Repo $Repo -Segment '_harvest', "prs-$Count.json") -Value $prs
    }
    $transitions = [System.Collections.Generic.List[object]]::new()
    $events = [System.Collections.Generic.List[object]]::new()
    $shaToPr = @{}
    foreach ($pr in $prs) {
        foreach ($t in @(Find-PRDTransition -PullRequest $pr -Repo $Repo)) { $transitions.Add($t) }
        $events.Add((Get-PRDPullRequestEvent -PullRequest $pr -Repo $Repo))
        foreach ($c in @($pr.commits.nodes)) { $shaToPr[$c.commit.oid] = $pr }
    }

    # Rerun-fixed jobs come from the Actions API: the rollup only shows the latest attempt.
    if (-not $SkipRerunScan -and $prs.Count -gt 0) {
        $since = ($prs | ForEach-Object { [datetime]$_.createdAt } | Measure-Object -Minimum).Minimum
        $floor = [datetime]::UtcNow.AddDays(-90)
        if ($since -lt $floor) { $since = $floor }
        foreach ($r in @(Get-PRDHarvestRerun -Repo $Repo -Since $since -Refresh:$Refresh)) {
            $pr = if ($shaToPr.ContainsKey($r.HeadSha)) { $shaToPr[$r.HeadSha] } else { $null }
            $number = if ($pr) { $pr.number } else { $r.Pr }
            $identity = "$($r.Workflow)/$($r.JobName)"
            $transitions.Add([pscustomobject]@{
                    Repo = $Repo; Pr = $number; PrUrl = if ($pr) { $pr.url } else { $r.Url }; PrState = if ($pr) { $pr.state } else { '' }
                    PrTitle = if ($pr) { Limit-PRDText -Text $pr.title -Length 140 } else { $r.HeadBranch }
                    Kind = 'Rerun'; Identity = $identity; CheckKey = ConvertTo-PRDCheckKey -Identity $identity
                    Check = $r.JobName; Workflow = $r.Workflow; Event = $r.Event; App = 'github-actions'
                    RedSha = $r.HeadSha; GreenSha = $r.HeadSha; JobId = $r.JobId; RunId = $r.RunId
                    RedStreak = 1; CoFailures = @(); FixCommits = @()
                })
        }
    }

    # Evidence: newest first, capped per check so one noisy gate cannot spend the whole API budget.
    $taken = @{}
    $index = 0
    $ordered = @($transitions | Sort-Object { [int]($_.Pr ?? 0) } -Descending)
    foreach ($t in $ordered) {
        $index++
        if ($index % 20 -eq 0) { Write-Progress -Activity "Collecting evidence for $Repo" -Status "$index / $($ordered.Count)" -PercentComplete (100 * $index / $ordered.Count) }
        $evidence = $null
        if ($t.JobId) {
            $n = if ($taken.ContainsKey($t.CheckKey)) { $taken[$t.CheckKey] } else { 0 }
            if ($n -lt $MaxEvidencePerCheck) {
                $taken[$t.CheckKey] = $n + 1
                try { $evidence = Get-PRDFailureEvidence -Repo $Repo -JobId $t.JobId -App $t.App }
                catch { Write-Verbose "Evidence for job $($t.JobId) failed: $($_.Exception.Message)" }
            }
        }
        $t | Add-Member -NotePropertyName Evidence -NotePropertyValue $evidence -Force
        $diff = $null
        if ($t.Kind -eq 'CodeFix' -and $evidence) {
            try { $diff = Get-PRDFixDiff -Repo $Repo -RedSha $t.RedSha -GreenSha $t.GreenSha }
            catch { Write-Verbose "Compare $($t.RedSha)...$($t.GreenSha) failed: $($_.Exception.Message)" }
        }
        $t | Add-Member -NotePropertyName Diff -NotePropertyValue $diff -Force
    }
    Write-Progress -Activity "Collecting evidence for $Repo" -Completed

    [pscustomobject]@{
        Repo = $Repo; HarvestedAt = [datetime]::UtcNow.ToString('o'); PullRequests = $prs.Count
        Transitions = $ordered; Events = $events.ToArray()
    }
}
