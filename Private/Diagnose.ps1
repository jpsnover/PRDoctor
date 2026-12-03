Set-StrictMode -Version Latest

$script:PRDRed = @('FAILURE', 'TIMED_OUT', 'STARTUP_FAILURE', 'ACTION_REQUIRED', 'ERROR')

function ConvertTo-PRDFinding {
    <#
    .SYNOPSIS
    Builds one PRDoctor.Finding from a property table, filling the defaults.
    #>
    [CmdletBinding()]
    [OutputType('PRDoctor.Finding')]
    param([Parameter(Mandatory)][hashtable]$Property)
    $f = [ordered]@{
        Severity     = 'Info'
        Category     = 'Unknown'
        Layer        = ''
        RuleId       = ''
        Title        = ''
        Evidence     = ''
        Cause        = 'RootCause'
        CascadesFrom = @()
        Flakiness    = ''
        Confidence   = 'High'
        Checks       = @()
        FixSteps     = @()
        FixCommands  = @()
        DocUrl       = $null
        FixCost      = 3
        Hypothesis   = $null
    }
    foreach ($key in $Property.Keys) { $f[$key] = $Property[$key] }
    $f.FixSteps = @($f.FixSteps | Where-Object { $_ })
    $f.FixCommands = @($f.FixCommands | Where-Object { $_ })
    $f.Checks = @($f.Checks | Where-Object { $_ })
    $f.CascadesFrom = @($f.CascadesFrom | Where-Object { $_ })
    $object = [pscustomobject]$f
    $object.PSObject.TypeNames.Insert(0, 'PRDoctor.Finding')
    $object
}

function Get-PRDTemplateContext {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)]$Data, $Check)
    $pr = $Data.PullRequest
    $context = @{
        repo = $Data.Repo; pr = $Data.Number; sha = $Data.HeadSha
        headRef = [string]$pr.headRefName; baseRef = [string]$pr.baseRefName
    }
    if ($Check) {
        $context.check = $Check.Name
        $context.runId = $Check.RunId
        $context.jobId = $Check.JobId
    }
    return $context
}

function ConvertFrom-PRDWorkflowYaml {
    <#
    .SYNOPSIS
    Reads job ids, job names and "needs" edges from a workflow file. A light parser, not full YAML.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $jobs = [System.Collections.Generic.List[object]]::new()
    $inJobs = $false
    $current = $null
    $inNeeds = $false
    foreach ($line in ($Text -split "`r?`n")) {
        if ($line -match '^jobs:\s*(#.*)?$') { $inJobs = $true; continue }
        if (-not $inJobs) { continue }
        if ($line -match '^\S' -and $line -notmatch '^#') { $inJobs = $false; continue }
        if ($line -match '^  (?<id>[A-Za-z_][\w-]*):\s*(#.*)?$') {
            $current = [pscustomobject]@{ Id = $Matches.id; Name = $Matches.id; Needs = [System.Collections.Generic.List[string]]::new() }
            $jobs.Add($current)
            $inNeeds = $false
            continue
        }
        if (-not $current) { continue }
        if ($line -match '^    name:\s*(?<name>.+?)\s*(#.*)?$') {
            $current.Name = $Matches.name.Trim('"', "'")
            $inNeeds = $false
        }
        elseif ($line -match '^    needs:\s*(?<value>.*?)\s*(#.*)?$') {
            $value = $Matches.value
            $inNeeds = [string]::IsNullOrWhiteSpace($value)
            foreach ($n in ($value.Trim('[', ']') -split ',')) {
                $n = $n.Trim().Trim('"', "'")
                if ($n) { $current.Needs.Add($n) }
            }
        }
        elseif ($inNeeds -and $line -match '^\s{4,}-\s*(?<n>[\w-]+)') {
            $current.Needs.Add($Matches.n)
        }
        elseif ($line -match '^    \S') {
            $inNeeds = $false
        }
    }
    return $jobs.ToArray()
}

function Get-PRDUpstreamFailure {
    <#
    .SYNOPSIS
    For each failed check, lists the failed checks it depends on through "needs" in its workflow file.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)]$Data, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Failed)
    $result = @{}
    $files = $Data.PSObject.Properties['WorkflowFiles']
    if (-not $files -or -not $files.Value) { return $result }
    $runPath = @{}
    foreach ($run in @($Data.WorkflowRuns)) { $runPath["$($run.id)"] = [string]$run.path }
    $jobMatch = {
        param($job, $checkName)
        $display = [string]$job.Name
        if ($checkName -eq $display -or $checkName -eq $job.Id) { return $true }
        if ($checkName.StartsWith("$display (") -or $checkName.StartsWith("$($job.Id) (")) { return $true }
        $static = ($display -split '\$\{\{')[0].Trim()
        return ($static.Length -ge 3 -and $display -ne $static -and $checkName.StartsWith($static))
    }
    foreach ($group in ($Failed | Where-Object { $_.RunId } | Group-Object RunId)) {
        $path = $runPath[$group.Name]
        if (-not $path) { continue }
        $text = $null
        foreach ($p in $files.Value.PSObject.Properties) { if ($p.Name -eq $path) { $text = [string]$p.Value } }
        if (-not $text) { continue }
        $jobs = @(ConvertFrom-PRDWorkflowYaml -Text $text)
        $byId = @{}
        foreach ($j in $jobs) { $byId[$j.Id] = $j }
        $failedJob = @{}
        foreach ($check in $group.Group) {
            $job = $jobs | Where-Object { & $jobMatch $_ $check.Name } | Select-Object -First 1
            if ($job) { $failedJob[$job.Id] = $check }
        }
        foreach ($id in @($failedJob.Keys)) {
            $seen = @{}
            $queue = [System.Collections.Generic.Queue[string]]::new()
            foreach ($n in $byId[$id].Needs) { $queue.Enqueue($n) }
            $upstream = [System.Collections.Generic.List[string]]::new()
            while ($queue.Count -gt 0) {
                $n = $queue.Dequeue()
                if ($seen.ContainsKey($n) -or -not $byId.ContainsKey($n)) { continue }
                $seen[$n] = $true
                if ($failedJob.ContainsKey($n) -and $n -ne $id) { $upstream.Add($failedJob[$n].Name) }
                foreach ($m in $byId[$n].Needs) { $queue.Enqueue($m) }
            }
            if ($upstream.Count -gt 0) { $result["$($failedJob[$id].JobId)"] = @($upstream | Select-Object -Unique) }
        }
    }
    return $result
}

function Get-PRDPlatformFinding {
    <#
    .SYNOPSIS
    Layer 1: GitHub outage, stalled or queued runs, startup failures, fork approval.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Data, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rule)
    $context = Get-PRDTemplateContext -Data $Data
    $status = $Data.PlatformStatus
    $hidden = @($Data.HiddenRuns)
    $queued = @($hidden | Where-Object State -EQ 'QueuedTooLong')
    $incident = $status -and $status.indicator -notin 'none', 'unknown', $null -and (@($status.incidents).Count -gt 0 -or @($status.components).Count -gt 0)
    $what = if ($status) { (@(@($status.incidents | ForEach-Object { "$($_.name) [$($_.status)]" }) + @($status.components | ForEach-Object { "$($_.name): $($_.status)" })) -join '; ') } else { '' }

    if ($queued.Count -gt 0) {
        $seed = $Rule | Where-Object Id -EQ 'platform-github-outage-stalled-runs' | Select-Object -First 1
        $names = ($queued | ForEach-Object { "$($_.Name) (run $($_.RunId), $($_.Status) for $($_.AgeMinutes) min)" }) -join '; '
        if ($incident -and $seed) {
            $runContext = $context + @{ runId = $queued[0].RunId }
            ConvertTo-PRDFinding @{
                Severity = 'Blocking'; Category = $seed.Category; Layer = 'Platform'; RuleId = $seed.Id
                Title = 'GitHub incident in progress: workflow runs are stalled'
                Evidence = "githubstatus.com: $($status.description). $what`nStalled runs: $names"
                Confidence = 'High'; FixCost = 0
                FixSteps = @($seed.Fix | ForEach-Object { Expand-PRDTemplate -Template $_ -Context $runContext })
                FixCommands = @($seed.FixCommands | ForEach-Object { Expand-PRDTemplate -Template $_ -Context $runContext })
                DocUrl = $seed.DocUrl
            }
        }
        else {
            ConvertTo-PRDFinding @{
                Severity = 'Blocking'; Category = 'Infrastructure'; Layer = 'Platform'; RuleId = 'platform-runs-queued'
                Title = "$($queued.Count) workflow run(s) have been queued for more than 15 minutes"
                Evidence = "$names`ngithubstatus.com reports: $(if ($status) { $status.description } else { 'not checked' })"
                Confidence = 'Medium'; FixCost = 0
                FixSteps = @(
                    'githubstatus.com shows no incident, so this is most likely runner capacity: no runner with the requested labels is free, or the concurrency limit of the plan is reached.'
                    'Check the run page for "Waiting for a runner to pick up this job" and the runs-on labels of the queued jobs.'
                    'If the run is stuck rather than waiting, cancel it and rerun it. Do not push an empty commit.'
                )
                FixCommands = @($queued | Select-Object -First 3 | ForEach-Object { "gh run view $($_.RunId) --repo $($Data.Repo)"; "gh run cancel $($_.RunId) --repo $($Data.Repo); gh run rerun $($_.RunId) --repo $($Data.Repo)" })
                DocUrl = 'https://www.githubstatus.com/'
            }
        }
    }
    elseif ($incident) {
        ConvertTo-PRDFinding @{
            Severity = 'Info'; Category = 'Infrastructure'; Layer = 'Platform'; RuleId = 'platform-github-incident'
            Title = 'GitHub reports an incident, but no run of this PR is stalled'
            Evidence = "githubstatus.com: $($status.description). $what"
            Confidence = 'High'; FixCost = 0
            FixSteps = @('If a check below failed on a network or API error, treat it as part of this incident: wait, then rerun.')
            DocUrl = 'https://www.githubstatus.com/'
        }
    }

    foreach ($run in ($hidden | Where-Object State -EQ 'StartupFailure')) {
        # t/1062: GitHub blocks pull_request_target on public repositories unless an Actions policy allows it. The run page's
        # annotation says so; the workflow file is fine, so the generic "fix the YAML" advice below would send people the wrong way.
        $annotation = if ($run.PSObject.Properties['Annotation']) { [string]$run.Annotation } else { '' }
        if ($annotation -match 'restricts\s+pull_request_target\s+on\s+public\s+repositories') {
            $repoName = ([string]$Data.Repo -split '/')[-1]
            $policy = "Allow pull_request_target - $repoName"
            ConvertTo-PRDFinding @{
                Severity = 'Blocking'; Category = 'CIConfiguration'; Layer = 'Platform'; RuleId = 'platform-pull-request-target-policy'
                Title = "Workflow '$($run.Name)' was blocked by GitHub's pull_request_target policy (startup_failure)"
                Evidence = "Run $($run.RunId) ($($run.Path), event $($run.Event)) ended with startup_failure. Its annotation reads: $(($annotation -split "`n")[0].Trim()). No job ran, so the PR page shows no failed check for it. The workflow file is not the problem."
                Confidence = 'High'; FixCost = 2
                FixSteps = @(
                    'GitHub restricts the pull_request_target event on public repositories by default, so every workflow that triggers on it fails to start until an Actions policy allows it. This is an organisation setting, not a defect in the workflow file.'
                    "An organisation admin adds this workflow to the organisation Actions policy '$policy' (Organisation settings, Actions, Policies), and does the same for every other workflow that uses pull_request_target."
                    'Then push a new commit so the event fires again (GitHub refuses to re-run a run that ended in startup_failure).'
                )
                FixCommands = @("gh run view $($run.RunId) --repo $($Data.Repo)")
                DocUrl = 'https://docs.github.com/en/organizations/managing-organization-settings/disabling-or-limiting-github-actions-for-your-organization'
            }
            continue
        }
        # t/1062 (Lead's decision, t/1071): when the annotation could not be read AND the event is pull_request_target, PRDoctor cannot
        # tell a policy block from an invalid file, so it does not name the policy as the cause; it adds a first step that says how to
        # check. Any other event, or a readable non-policy annotation, gets the old steps only.
        $checkFirst = @()
        $annStatus = if ($run.PSObject.Properties['AnnotationStatus']) { [string]$run.AnnotationStatus } else { '' }
        if ($annStatus -like 'Unavailable*' -and [string]$run.Event -eq 'pull_request_target') {
            $policyName = "Allow pull_request_target - $(([string]$Data.Repo -split '/')[-1])"
            $checkFirst = @("Read the red banner at the top of the run page first (PRDoctor could not read it). If it says 'GitHub restricts pull_request_target on public repositories by default', the cause is the organisation Actions policy '$policyName', which an organisation admin must extend to this workflow: do not edit the YAML.")
        }
        ConvertTo-PRDFinding @{
            Severity = 'Blocking'; Category = 'CIConfiguration'; Layer = 'Platform'; RuleId = 'platform-startup-failure'
            Title = "Workflow '$($run.Name)' failed to start (startup_failure)"
            Evidence = "Run $($run.RunId) ($($run.Path)) ended with startup_failure. No job ran, so the PR page shows no failed check for it."
            Confidence = 'High'; FixCost = 3
            FixSteps = $checkFirst + @(
                "The workflow file $($run.Path) is invalid, or it calls a reusable workflow or action that cannot be resolved."
                'Open the run page: the annotation at the top names the line. Common causes: YAML syntax, an unknown key, a "uses:" reference to a missing ref, or secrets passed to a reusable workflow that does not declare them.'
                'Fix the workflow file and push.'
            )
            FixCommands = @("gh run view $($run.RunId) --repo $($Data.Repo)", "gh workflow view `"$($run.Name)`" --repo $($Data.Repo) --yaml")
            DocUrl = 'https://docs.github.com/en/actions/writing-workflows/workflow-syntax-for-github-actions'
        }
    }
    $approval = @($hidden | Where-Object State -EQ 'ActionRequired')
    if ($approval.Count -gt 0) {
        ConvertTo-PRDFinding @{
            Severity = 'Blocking'; Category = 'Infrastructure'; Layer = 'Platform'; RuleId = 'platform-fork-approval-required'
            Title = "$($approval.Count) workflow run(s) wait for a maintainer to approve them"
            Evidence = "Runs in state action_required: $(($approval | ForEach-Object { "$($_.Name) (run $($_.RunId))" }) -join '; '). Author association: $($Data.PullRequest.authorAssociation); from a fork: $($Data.PullRequest.isCrossRepository)."
            Confidence = 'High'; FixCost = 2
            FixSteps = @(
                'GitHub holds workflow runs from first-time or outside contributors until a maintainer approves them.'
                'A maintainer reviews the diff for changes to workflows or scripts, then approves the runs.'
            )
            FixCommands = @($approval | ForEach-Object { "gh api -X POST repos/$($Data.Repo)/actions/runs/$($_.RunId)/approve" })
            DocUrl = 'https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-workflow-runs/approving-workflow-runs-from-public-forks'
        }
    }

    # Seed rule: high push frequency combined with a large CI fan-out.
    $seed = $Rule | Where-Object Id -EQ 'ci-fanout-needs-concurrency-cancel' | Select-Object -First 1
    $commits = @($Data.PullRequest.commits.nodes | ForEach-Object { $_.commit })
    if ($seed -and $commits.Count -ge 3 -and @($Data.Checks).Count -ge 30) {
        $times = @($commits | ForEach-Object { ([datetime]$_.committedDate).ToUniversalTime() } | Sort-Object)
        $recent = @($times | Where-Object { $_ -gt $times[-1].AddMinutes(-60) })
        $cancelled = @($Data.Checks | Where-Object Conclusion -EQ 'CANCELLED')
        $workflowText = if ($Data.PSObject.Properties['WorkflowFiles'] -and $Data.WorkflowFiles) { ($Data.WorkflowFiles.PSObject.Properties | ForEach-Object { [string]$_.Value }) -join "`n" } else { '' }
        $hasConcurrency = $workflowText -match '(?m)^\s*cancel-in-progress:'
        if ($recent.Count -ge 3 -and $cancelled.Count -eq 0 -and -not $hasConcurrency -and $queued.Count -gt 0) {
            ConvertTo-PRDFinding @{
                Severity = 'Warning'; Category = $seed.Category; Layer = 'Platform'; RuleId = $seed.Id
                Title = 'Frequent pushes with a large CI fan-out and no cancel-in-progress'
                Evidence = "$($recent.Count) commits in the last hour of the PR, $(@($Data.Checks).Count) checks per push, runs are queued and none was cancelled as superseded."
                Confidence = 'Medium'; FixCost = 3
                FixSteps = @($seed.Fix); FixCommands = @($seed.FixCommands); DocUrl = $seed.DocUrl
            }
        }
    }
}

function Get-PRDConflictFile {
    <#
    .SYNOPSIS
    Lists conflicting files with a local, read-only "git merge-tree" when the current directory is a clone that has both commits.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)]$Data)
    if ($Data.FromCache) { return @() }
    $git = Get-Command git -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $git) { return @() }
    $remote = & $git.Source remote get-url origin 2>$null
    if ($LASTEXITCODE -ne 0 -or "$remote" -notmatch [regex]::Escape($Data.Repo)) { return @() }
    $base = [string]$Data.PullRequest.baseRefOid
    $head = [string]$Data.HeadSha
    foreach ($oid in $base, $head) {
        & $git.Source cat-file -e "$oid^{commit}" 2>$null
        if ($LASTEXITCODE -ne 0) { return @() }
    }
    $out = & $git.Source merge-tree --write-tree --name-only --no-messages $base $head 2>$null
    if ($LASTEXITCODE -ne 1) { return @() }
    return @($out | Select-Object -Skip 1 | Where-Object { $_ })
}

function Get-PRDRequiredContext {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)]$Data)
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($rule in @($Data.Rules)) {
        if ($rule.type -eq 'required_status_checks' -and $rule.PSObject.Properties['parameters'] -and $rule.parameters.PSObject.Properties['required_status_checks']) {
            foreach ($c in @($rule.parameters.required_status_checks)) { if ($c.context) { $names.Add([string]$c.context) } }
        }
    }
    if ($Data.Protection -and $Data.Protection.requiredStatusCheckContexts) {
        foreach ($c in @($Data.Protection.requiredStatusCheckContexts)) { $names.Add([string]$c) }
    }
    return @($names | Select-Object -Unique)
}

function Test-PRDRepoRule {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)]$Data, [Parameter(Mandatory)][string]$Type, [string]$Parameter, [string]$ProtectionProperty)
    foreach ($rule in @($Data.Rules)) {
        if ($rule.type -ne $Type) { continue }
        if (-not $Parameter) { return $true }
        if ($rule.PSObject.Properties['parameters'] -and $rule.parameters.PSObject.Properties[$Parameter] -and $rule.parameters.$Parameter) { return $true }
    }
    if ($ProtectionProperty -and $Data.Protection -and $Data.Protection.PSObject.Properties[$ProtectionProperty] -and $Data.Protection.$ProtectionProperty) { return $true }
    return $false
}

function Get-PRDMergeStateFinding {
    <#
    .SYNOPSIS
    Layer 2: maps mergeStateStatus and mergeable to exact causes. No guessing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Data)
    $pr = $Data.PullRequest
    $repo = $Data.Repo
    $n = $Data.Number
    $base = [string]$pr.baseRefName
    $head = [string]$pr.headRefName
    $state = [string]$pr.mergeStateStatus
    $finding = {
        param($p)
        $merged = @{ Layer = 'MergeState'; Category = 'MergeState'; Confidence = 'High' }
        foreach ($key in $p.Keys) { $merged[$key] = $p[$key] }
        ConvertTo-PRDFinding $merged
    }

    if ($pr.state -ne 'OPEN') {
        & $finding @{ Severity = 'Info'; RuleId = 'merge-state-not-open'; Title = "The PR is $($pr.state)"; Evidence = "state=$($pr.state)"; FixCost = 0
            FixSteps = @("Nothing to merge: the PR is already $($pr.state.ToLowerInvariant()). The findings below describe head commit $($Data.HeadSha.Substring(0, 9)).") }
        return
    }
    if ($pr.isDraft -or $state -eq 'DRAFT') {
        & $finding @{ Severity = 'Blocking'; RuleId = 'merge-state-draft'; Title = 'The PR is a draft'; Evidence = "isDraft=$($pr.isDraft), mergeStateStatus=$state"; FixCost = 1
            FixSteps = @('Mark the PR as ready for review when the work is complete.'); FixCommands = @("gh pr ready $n --repo $repo") }
    }
    if ($pr.mergeable -eq 'CONFLICTING' -or $state -eq 'DIRTY') {
        $files = @(Get-PRDConflictFile -Data $Data)
        $evidence = "mergeable=$($pr.mergeable), mergeStateStatus=$state. Head is $($Data.Compare.behind_by) commit(s) behind '$base'."
        $evidence += if ($files.Count) { "`nConflicting files:`n" + (($files | ForEach-Object { "  $_" }) -join "`n") } else { "`nGitHub's API does not list the conflicting files. Run the first command below in a clone to list them." }
        & $finding @{ Severity = 'Blocking'; RuleId = 'merge-state-dirty'; Title = "Merge conflicts with '$base'$(if ($files.Count) { " in $($files.Count) file(s)" })"; Evidence = $evidence; FixCost = 3
            FixSteps = @(
                "Bring '$base' into the branch and resolve the conflicts by hand. GitHub's 'Update branch' button cannot do this."
                'Rebase (linear history) or merge (keeps the commits as pushed); follow the repository convention.'
                'Run the tests locally after resolving, then push.'
            )
            FixCommands = @(
                "git fetch origin $base $head; git merge-tree --write-tree --name-only --no-messages origin/$base origin/$head   # lists the conflicting files, changes nothing"
                "git switch $head; git fetch origin; git rebase origin/$base   # or: git merge origin/$base"
                '# resolve each file, then: git add <file>; git rebase --continue'
                "git push --force-with-lease origin $head   # plain 'git push' after a merge"
            )
            DocUrl = 'https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/addressing-merge-conflicts/resolving-a-merge-conflict-using-the-command-line' }
    }
    elseif ($state -eq 'BEHIND') {
        & $finding @{ Severity = 'Blocking'; RuleId = 'merge-state-behind'; Title = "The branch is $($Data.Compare.behind_by) commit(s) behind '$base'"; FixCost = 1
            Evidence = "mergeStateStatus=BEHIND; the base branch requires branches to be up to date before merging. behind_by=$($Data.Compare.behind_by), ahead_by=$($Data.Compare.ahead_by)."
            FixSteps = @("Update the branch from '$base'. There are no conflicts, so GitHub can do it.", 'CI runs again on the new head commit; approvals may be dismissed if the repository dismisses stale reviews.')
            FixCommands = @("gh pr update-branch $n --repo $repo", "gh pr update-branch $n --repo $repo --rebase   # if the repository wants linear history")
            DocUrl = 'https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/proposing-changes-to-your-work-with-pull-requests/keeping-your-pull-request-in-sync-with-the-base-branch' }
    }
    elseif ($state -eq 'UNKNOWN' -or $pr.mergeable -eq 'UNKNOWN') {
        & $finding @{ Severity = 'Info'; RuleId = 'merge-state-unknown'; Title = 'GitHub has not finished computing mergeability'; Confidence = 'Medium'; FixCost = 0
            Evidence = "mergeable=$($pr.mergeable), mergeStateStatus=$state after one retry."
            FixSteps = @('GitHub computes mergeability in the background. Run the diagnosis again in a minute.'); FixCommands = @("Get-PRDiagnosis $n -Repo $repo") }
    }

    if ($state -in 'BLOCKED', 'DRAFT', 'DIRTY', 'BEHIND', 'UNKNOWN') {
        $explained = $false
        $decision = [string]$pr.reviewDecision
        $requests = @($pr.reviewRequests.nodes | Where-Object { $_ })
        if ($decision -eq 'REVIEW_REQUIRED') {
            $explained = $true
            $count = if ($Data.Protection -and $Data.Protection.requiredApprovingReviewCount) { $Data.Protection.requiredApprovingReviewCount } else { $null }
            foreach ($rule in @($Data.Rules)) { if ($rule.type -eq 'pull_request' -and $rule.parameters.PSObject.Properties['required_approving_review_count']) { $count = $rule.parameters.required_approving_review_count } }
            $codeOwner = (Test-PRDRepoRule -Data $Data -Type 'pull_request' -Parameter 'require_code_owner_review' -ProtectionProperty 'requiresCodeOwnerReviews')
            $ownerRequests = @($requests | Where-Object asCodeOwner | ForEach-Object { if ($_.requestedReviewer.PSObject.Properties['login']) { $_.requestedReviewer.login } else { "team:$($_.requestedReviewer.slug)" } })
            $pending = @($requests | ForEach-Object { if ($_.requestedReviewer -and $_.requestedReviewer.PSObject.Properties['login']) { $_.requestedReviewer.login } elseif ($_.requestedReviewer) { "team:$($_.requestedReviewer.slug)" } })
            $title = if ($codeOwner) { 'A required review from a code owner is missing' } else { "A required approving review is missing$(if ($count) { " ($count required)" })" }
            & $finding @{ Severity = 'Blocking'; RuleId = $(if ($codeOwner) { 'merge-blocked-codeowner-review' } else { 'merge-blocked-review-required' }); Title = $title; FixCost = 2
                Evidence = "reviewDecision=REVIEW_REQUIRED. Required approvals: $(if ($count) { $count } else { 'see branch rules' }). Code-owner review required: $codeOwner. Review requested from: $(if ($pending.Count) { $pending -join ', ' } else { 'nobody' }).$(if ($ownerRequests.Count) { " Code owners requested: $($ownerRequests -join ', ')." })"
                FixSteps = @(
                    $(if ($pending.Count) { "Ask the requested reviewer(s) to review: $($pending -join ', ')." } else { 'Nobody has been asked to review. Request a reviewer.' })
                    $(if ($codeOwner) { 'The approval must come from an owner listed in CODEOWNERS for the changed files.' })
                    'An approval given before the last push may not count if the repository dismisses stale reviews.'
                )
                FixCommands = @("gh pr view $n --repo $repo --json reviewRequests,latestReviews", "gh pr edit $n --repo $repo --add-reviewer <login>") }
        }
        elseif ($decision -eq 'CHANGES_REQUESTED') {
            $explained = $true   # reported in detail by the review layer
        }
        if (@($Data.UnresolvedThreads).Count -gt 0 -and (Test-PRDRepoRule -Data $Data -Type 'pull_request' -Parameter 'required_review_thread_resolution' -ProtectionProperty 'requiresConversationResolution')) {
            $explained = $true   # reported in detail by the review layer
        }
        $required = @(Get-PRDRequiredContext -Data $Data)
        $present = @($Data.Checks | ForEach-Object Name)
        $missing = @($required | Where-Object { $_ -notin $present })
        if ($missing.Count -gt 0 -and -not $Data.ChecksTruncated) {
            $explained = $true
            & $finding @{ Severity = 'Blocking'; RuleId = 'merge-blocked-required-check-missing'; Title = "$($missing.Count) required check(s) never reported on this commit: $($missing -join ', ')"; Confidence = 'Medium'; FixCost = 2
                Evidence = "Required by the rules of '$base': $($required -join ', '). Reported on $($Data.HeadSha.Substring(0, 9)): $(@($present | Select-Object -Unique).Count) distinct checks, none named $($missing -join ' or ')."
                FixSteps = @(
                    'A required check that never reports blocks the merge forever. Find out why the workflow did not run for this commit:'
                    'a path filter or an "if:" that skipped the whole workflow (a skipped workflow reports nothing; a skipped job reports success), a renamed job, or a workflow that failed to start.'
                    'If the check only runs in the merge queue, this is expected: add the PR to the queue.'
                )
                FixCommands = @("gh run list --repo $repo --commit $($Data.HeadSha) --json name,status,conclusion,event", "gh api repos/$repo/rules/branches/$base --jq '.[] | select(.type==`"required_status_checks`") | .parameters.required_status_checks[].context'") }
        }
        $pendingRequired = @($Data.Checks | Where-Object { $_.IsRequired -and $_.Status -ne 'COMPLETED' })
        if ($pendingRequired.Count -gt 0) {
            $explained = $true
            & $finding @{ Severity = 'Blocking'; RuleId = 'merge-blocked-required-check-pending'; Title = "$($pendingRequired.Count) required check(s) are still running"; FixCost = 0
                Evidence = ($pendingRequired | ForEach-Object { "$($_.Name): $($_.Status)" }) -join '; '
                FixSteps = @('Wait for the checks to finish.'); FixCommands = @("gh pr checks $n --repo $repo --watch") }
        }
        if (Test-PRDRepoRule -Data $Data -Type 'required_signatures' -ProtectionProperty 'requiresCommitSignatures') {
            $unsigned = @($pr.commits.nodes | ForEach-Object { $_.commit } | Where-Object { -not $_.signature -or -not $_.signature.isValid })
            if ($unsigned.Count -gt 0) {
                $explained = $true
                & $finding @{ Severity = 'Blocking'; RuleId = 'merge-blocked-unsigned-commits'; Title = "$($unsigned.Count) commit(s) are not signed, and '$base' requires signed commits"; FixCost = 3
                    Evidence = ($unsigned | Select-Object -First 8 | ForEach-Object { "$($_.oid.Substring(0, 9)) $($_.messageHeadline)" }) -join "`n"
                    FixSteps = @('Configure commit signing (GPG, SSH or S/MIME), re-sign the commits of the branch and force-push.')
                    FixCommands = @("git switch $head; git rebase --exec 'git commit --amend --no-edit -S' origin/$base", "git push --force-with-lease origin $head")
                    DocUrl = 'https://docs.github.com/en/authentication/managing-commit-signature-verification/signing-commits' }
            }
        }
        if (Test-PRDRepoRule -Data $Data -Type 'required_linear_history' -ProtectionProperty 'requiresLinearHistory') {
            $merges = @($pr.commits.nodes | ForEach-Object { $_.commit } | Where-Object { $_.parents.totalCount -gt 1 })
            if ($merges.Count -gt 0 -and -not $Data.Repository.squashMergeAllowed -and -not $Data.Repository.rebaseMergeAllowed) {
                $explained = $true
                & $finding @{ Severity = 'Blocking'; RuleId = 'merge-blocked-linear-history'; Title = "'$base' requires linear history and the branch contains $($merges.Count) merge commit(s)"; FixCost = 3
                    Evidence = ($merges | ForEach-Object { "$($_.oid.Substring(0, 9)) $($_.messageHeadline)" }) -join "`n"
                    FixSteps = @('Rebase the branch onto the base branch to remove the merge commits, then force-push.')
                    FixCommands = @("git switch $head; git fetch origin; git rebase origin/$base", "git push --force-with-lease origin $head") }
            }
        }
        $failedRequired = @($Data.Checks | Where-Object { $_.IsRequired -and $_.Conclusion -in $script:PRDRed })
        if ($failedRequired.Count -gt 0) { $explained = $true }   # reported by the check-failure layer
        if ($state -eq 'BLOCKED' -and -not $explained) {
            $queue = Test-PRDRepoRule -Data $Data -Type 'merge_queue'
            if ($queue -and -not $pr.mergeQueueEntry) {
                & $finding @{ Severity = 'Info'; RuleId = 'merge-blocked-needs-merge-queue'; Title = "'$base' merges through a merge queue, and the PR is not in the queue"; FixCost = 1
                    Evidence = "mergeStateStatus=BLOCKED with no failing, pending or missing requirement found. A merge_queue rule is active on '$base'. Auto-merge: $(if ($pr.autoMergeRequest) { 'enabled' } else { 'not enabled' })."
                    FixSteps = @($(if ($pr.autoMergeRequest) { 'Auto-merge is already enabled, so GitHub adds the PR to the queue by itself once every requirement is met. If CI has finished and nothing happens, open the PR page: the merge box names what it still waits for.' } else { 'Every requirement that can be checked is met. Add the PR to the merge queue.' }))
                    FixCommands = @($(if ($pr.autoMergeRequest) { "gh pr view $n --repo $repo --web" } else { "gh pr merge $n --repo $repo --auto" })) }
            }
            else {
                & $finding @{ Severity = 'Blocking'; RuleId = 'merge-blocked-unknown'; Title = 'The merge is blocked by a rule this token cannot see'; Confidence = 'Low'; FixCost = 2
                    Evidence = "mergeStateStatus=BLOCKED, reviewDecision=$(if ($decision) { $decision } else { 'none' }), no failing, pending or missing required check, $(@($Data.UnresolvedThreads).Count) unresolved thread(s). Rule types visible on '$base': $((@($Data.Rules | ForEach-Object type | Select-Object -Unique)) -join ', ')."
                    FixSteps = @('PRDoctor found no rule that explains the block. It does not guess.', 'Open the PR page: the merge box names the unmet requirement. Possible causes it cannot read: a deployment protection rule, a push restriction, a required workflow from an organisation ruleset, or a lock on the branch.')
                    FixCommands = @("gh pr view $n --repo $repo --web", "gh api repos/$repo/rules/branches/$base") }
            }
        }
    }
    $running = @($Data.Checks | Where-Object { $_.Status -ne 'COMPLETED' -and -not $_.IsRequired })
    if ($running.Count -gt 0 -and $state -notin 'CLEAN', 'HAS_HOOKS') {
        & $finding @{ Severity = 'Info'; RuleId = 'merge-state-checks-running'; Title = "$($running.Count) check(s) are still running"; FixCost = 0
            Evidence = (($running | ForEach-Object { "$($_.Name): $($_.Status)" } | Select-Object -Unique -First 20) -join '; ')
            FixSteps = @("Wait for CI to finish, then diagnose again. $(if ($pr.autoMergeRequest) { 'Auto-merge is enabled: the PR merges by itself once every requirement is met.' } else { 'Auto-merge is not enabled.' })")
            FixCommands = @("gh pr checks $n --repo $repo --watch") }
    }
    if ($state -eq 'UNSTABLE') {
        $optional = @($Data.Checks | Where-Object { -not $_.IsRequired -and $_.Conclusion -in $script:PRDRed })
        & $finding @{ Severity = 'Warning'; RuleId = 'merge-state-unstable'; Title = "Mergeable, but $($optional.Count) non-required check(s) failed"; FixCost = 0
            Evidence = "mergeStateStatus=UNSTABLE. Failed, not required: $(($optional | ForEach-Object Name | Select-Object -Unique) -join ', ')"
            FixSteps = @('The PR can merge. Decide whether the failures below matter before you merge.') }
    }
}

function Get-PRDReviewFinding {
    <#
    .SYNOPSIS
    Layer 6: one actionable item per changes-requested review and per unresolved thread.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Data)
    $repo = $Data.Repo
    $n = $Data.Number
    $blockingReview = $Data.PullRequest.reviewDecision -eq 'CHANGES_REQUESTED'
    $firstSentence = {
        param($text)
        $t = ([string]$text -replace '\s+', ' ').Trim()
        if ($t.Length -gt 300) { $t = $t.Substring(0, 300) + '...' }
        $t
    }
    foreach ($review in @($Data.ChangesRequested)) {
        ConvertTo-PRDFinding @{
            Severity = $(if ($blockingReview) { 'Blocking' } else { 'Warning' }); Category = 'Review'; Layer = 'Review'; RuleId = 'review-changes-requested'
            Title = "Changes requested by $($review.Author)"; Evidence = [string]$review.Ask; Confidence = 'High'; FixCost = 3
            FixSteps = @("Do what $($review.Author) asks: $(& $firstSentence $review.Ask)", "Push the change, then ask $($review.Author) to review again. Only that reviewer (or a dismissal) clears a changes-requested review.")
            FixCommands = @("gh pr view $n --repo $repo --comments", "gh pr edit $n --repo $repo --add-reviewer $($review.Author)")
        }
    }
    $mustResolve = Test-PRDRepoRule -Data $Data -Type 'pull_request' -Parameter 'required_review_thread_resolution' -ProtectionProperty 'requiresConversationResolution'
    foreach ($thread in @($Data.UnresolvedThreads)) {
        $where = if ($thread.Line) { "$($thread.Path):$($thread.Line)" } else { [string]$thread.Path }
        ConvertTo-PRDFinding @{
            Severity = $(if ($mustResolve) { 'Blocking' } else { 'Warning' }); Category = 'Review'; Layer = 'Review'; RuleId = 'review-unresolved-thread'
            Title = "Unresolved review thread at $where ($($thread.Author))"
            Evidence = "$where$(if ($thread.IsOutdated) { ' (outdated: the code under it has changed)' })`n$($thread.Author): $($thread.Ask)`n$($thread.Url)"
            Confidence = 'High'; FixCost = 3
            FixSteps = @(
                "$where - $(& $firstSentence $thread.Ask)"
                $(if ($thread.IsOutdated) { 'The code under this comment has changed since. If the change answers it, reply and resolve the thread.' } else { 'Make the change or reply with the reason not to, then resolve the thread.' })
                $(if ($mustResolve) { 'The base branch requires all conversations to be resolved before merging.' })
            )
            FixCommands = @("gh pr view $n --repo $repo --web   # $($thread.Url)")
        }
    }
}

function Get-PRDFlakyReason {
    <#
    .SYNOPSIS
    Layer 5: evidence that a failed check is flaky rather than broken by the PR.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Data, [Parameter(Mandatory)]$Check, $Rule, [bool]$HasToolId)
    # A curated rule that is not a flaky pattern is a deterministic verdict (a gate, an aggregate): a pass
    # on the same commit then means the condition changed, not that the check is flaky.
    if ($Rule -and $Rule.Source -ne 'harvested' -and $Rule.FlakyLikelihood -lt 0.5) { return '' }
    $sameSha = @($Data.AllCheckRuns | Where-Object { $_.name -eq $Check.Name -and $_.conclusion -eq 'success' -and $_.id -ne $Check.JobId })
    if ($sameSha.Count -gt 0) { return "'$($Check.Name)' passed in another run on this same commit." }
    if ($Rule -and $Rule.FlakyLikelihood -ge 0.5) {
        return "This failure pattern was fixed by a plain rerun in $([int]($Rule.FlakyLikelihood * 100))% of past cases."
    }
    # A pass on the base branch alone proves little (a real bug in the PR also passes on base), so it
    # only counts when nothing identifies the failure.
    if (-not $Rule -and -not $HasToolId) {
        $onBase = @($Data.BaseCheckRuns | Where-Object { $_.name -eq $Check.Name -and $_.conclusion -eq 'success' })
        $text = if ($Check.Log) { [string]$Check.Log.Excerpt } else { '' }
        if ($onBase.Count -gt 0 -and $text -match '(?i)timed? ?out|timeout|connection (reset|refused)|temporar|try again|flak') {
            return "'$($Check.Name)' passes on '$($Data.PullRequest.baseRefName)' and the log shows a timeout or connection error."
        }
    }
    return ''
}

function Get-PRDCheckFinding {
    <#
    .SYNOPSIS
    Layers 3, 4, 5 and 7: failed checks matched against the rule pack, tool IDs, flakiness, or Unknown.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Data, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rule)

    $failed = @($Data.Checks | Where-Object { $_.Conclusion -in $script:PRDRed } | Sort-Object { if ($_.CompletedAt) { [datetime]$_.CompletedAt } else { [datetime]::MaxValue } })
    if ($failed.Count -eq 0) { return }
    # The same job can report twice (pull_request and pull_request_target). A later success of the same
    # workflow job on this commit means the earlier failure is stale.
    $failed = @($failed | Where-Object {
            $c = $_
            -not ($Data.Checks | Where-Object { $_.Name -eq $c.Name -and $_.Workflow -eq $c.Workflow -and $_.Conclusion -eq 'SUCCESS' -and $_.CompletedAt -and $c.CompletedAt -and ([datetime]$_.CompletedAt) -gt ([datetime]$c.CompletedAt) })
        })
    # Several failed runs of the same job on this commit: only the latest one counts.
    $failed = @($failed | Group-Object { "$($_.Name)|$($_.Workflow)" } | ForEach-Object { $_.Group | Select-Object -Last 1 })
    $changed = @($Data.PullRequest.files.nodes | Where-Object { $_ } | ForEach-Object { [string]$_.path })
    $conditions = @()
    if ($Data.PullRequest.isCrossRepository) { $conditions += 'ForkPullRequest' }
    $upstream = Get-PRDUpstreamFailure -Data $Data -Failed $failed
    $tools = @(Get-PRDToolDefinition)

    $records = foreach ($check in $failed) {
        $text = if ($check.Log) { [string]$check.Log.Excerpt } else { '' }
        $anchorText = if ($check.Log) { [string]$check.Log.Anchor } else { '' }
        $hits = @(Find-PRDRule -Rule $Rule -CheckName $check.Name -Text $text -AnchorText $anchorText -ChangedFile $changed -Condition $conditions -All)
        $hit = $hits | Select-Object -First 1
        # A verdict that lists several failed conditions (an approval gate) yields one finding per
        # condition: every other matching rule marked "additive" is reported as well.
        foreach ($extra in @($hits | Select-Object -Skip 1 | Where-Object { $_.Rule.Additive -and $hit.Rule.Additive })) {
            [pscustomobject]@{ Check = $check; Text = $text; Rule = $extra.Rule; Match = $extra.Match; ToolIds = @(); Flaky = ''; Upstream = @(); IsAggregate = $false }
        }
        $ids = @(if ($text) { Find-PRDToolId -Text $text -Definition $tools })
        $won = if ($hit) { $hit.Rule } else { $null }
        [pscustomobject]@{
            Check = $check; Text = $text; Rule = $won; Match = if ($hit) { $hit.Match } else { $null }; ToolIds = $ids
            Flaky = Get-PRDFlakyReason -Data $Data -Check $check -Rule $won -HasToolId ($ids.Count -gt 0)
            Upstream = @(if ($upstream.ContainsKey("$($check.JobId)")) { $upstream["$($check.JobId)"] })
            IsAggregate = [bool]($won -and $won.Role -eq 'Aggregate')
        }
    }
    $records = @($records)
    $roots = @($records | Where-Object { -not $_.IsAggregate -and $_.Upstream.Count -eq 0 })
    $rootNames = @($roots | ForEach-Object { $_.Check.Name } | Select-Object -Unique)
    $cancelled = @($Data.Checks | Where-Object Conclusion -EQ 'CANCELLED' | ForEach-Object Name | Select-Object -Unique)

    $groups = $records | Group-Object {
        $r = $_
        $cascading = $r.Upstream.Count -gt 0 -or ($r.IsAggregate -and $rootNames.Count -gt 0)
        $key = if ($r.Rule) { "$($r.Rule.Id)|" + (Expand-PRDTemplate -Template $r.Rule.Diagnosis -Match $r.Match -Context @{}) } elseif ($r.ToolIds.Count) { "tool|$($r.Check.Name)" } else { "unknown|$($r.Check.Name)|$(if ($r.Check.Log) { $r.Check.Log.Signature })" }
        "$cascading|$key"
    }
    foreach ($g in $groups) {
        $items = @($g.Group)
        $r = $items[0]
        $check = $r.Check
        $names = @($items | ForEach-Object { $_.Check.Name } | Select-Object -Unique)
        $context = Get-PRDTemplateContext -Data $Data -Check $check
        $isCascading = $g.Name.StartsWith('True|')
        $required = @($items | Where-Object { $_.Check.IsRequired }).Count -gt 0
        $severity = if ($isCascading) { 'Info' } elseif ($required) { 'Blocking' } else { 'Warning' }
        $where = "Check: $($names -join ', ')$(if ($check.Workflow) { " (workflow $($check.Workflow))" })$(if ($check.FailedStep) { "; failed step: $($check.FailedStep)" })$(if ($required) { '; required' } else { '; not required' })"
        $evidence = "$where`n$(if ($r.Text) { $r.Text } else { '(no log or check output was available for this check)' })"
        $logCommand = if ($check.RunId -and $check.JobId) { "gh run view $($check.RunId) --repo $($Data.Repo) --job $($check.JobId) --log-failed" } elseif ($check.Url) { "# details: $($check.Url)" } else { $null }
        $rerun = if ($check.RunId) { "gh run rerun $($check.RunId) --failed --repo $($Data.Repo)" } else { $null }
        $from = @(if ($r.Upstream.Count) { $r.Upstream } elseif ($isCascading) { $rootNames })

        $p = @{ Severity = $severity; Layer = 'CheckFailure'; Evidence = $evidence; Checks = $names; Cause = $(if ($isCascading) { 'Cascading' } else { 'RootCause' }); CascadesFrom = $from }
        if ($r.Rule) {
            $mr = $r.Rule
            $p.RuleId = $mr.Id
            $p.Category = $mr.Category
            $p.Title = if ($mr.Title) { Expand-PRDTemplate -Template $mr.Title -Match $r.Match -Context $context } else { Expand-PRDTemplate -Template $mr.Diagnosis -Match $r.Match -Context $context }
            $p.FixSteps = @(Expand-PRDTemplate -Template $mr.Diagnosis -Match $r.Match -Context $context) + @($mr.Fix | ForEach-Object { Expand-PRDTemplate -Template ([string]$_) -Match $r.Match -Context $context })
            $p.FixCommands = @($mr.FixCommands | ForEach-Object { Expand-PRDTemplate -Template ([string]$_) -Match $r.Match -Context $context })
            if ($mr.Autofix) { $p.FixCommands = @(Expand-PRDTemplate -Template ([string]$mr.Autofix) -Match $r.Match -Context $context) + $p.FixCommands }
            $p.DocUrl = $mr.DocUrl
            $p.Confidence = if ($mr.Confidence) { $mr.Confidence } elseif ($mr.Source -eq 'harvested') { if ($mr.Hits -ge 3) { 'Medium' } else { 'Low' } } else { 'High' }
            $p.FixCost = if ($null -ne $mr.FixCost) { [int]$mr.FixCost } else { 3 }
            if ($mr.Source -eq 'harvested' -and $logCommand) { $p.FixCommands = @($logCommand) + $p.FixCommands }
        }
        if ($r.ToolIds.Count -gt 0) {
            # Layer 4: tool-native IDs sharpen a rule match, or stand alone when no rule matched.
            $ids = $r.ToolIds
            $idText = ($ids | ForEach-Object { "$($_.Tool) $($_.Id)$(if ($_.File) { " in $($_.File)" })" }) -join '; '
            $hints = @($ids | ForEach-Object { $_.Hint } | Where-Object { $_ } | Select-Object -Unique -First 6)
            $autofix = @($ids | ForEach-Object { $_.Autofix } | Where-Object { $_ } | Select-Object -Unique)
            if (-not $r.Rule) {
                $first = $ids[0]
                $p.RuleId = "tool:$($first.Tool):$($first.Id)"
                $p.Category = switch ($first.Kind) { 'LintRule' { 'Lint' } 'CompilerError' { 'Build' } 'RestoreError' { 'Dependency' } 'QueryId' { 'Security' } default { 'Test' } }
                $p.Title = "$($check.Name): $($first.Tool) $(if ($first.Kind -eq 'TestName') { 'test failed' } else { $first.Id })$(if ($ids.Count -gt 1) { " (+$($ids.Count - 1) more)" })"
                $p.Confidence = 'Medium'
                $p.FixCost = 3
                $p.FixSteps = @($hints) + @($(if ($autofix.Count) { 'The tool can fix this itself: run its autofix command, review the diff, commit.' } else { 'Reproduce locally with the command above, fix the code, push.' }))
                $p.FixCommands = @($autofix) + @($logCommand)
                $p.DocUrl = ($ids | ForEach-Object { $_.DocUrl } | Where-Object { $_ } | Select-Object -First 1)
            }
            else {
                $p.FixSteps = @($p.FixSteps) + @("Tool IDs in the log: $idText")
                if ($autofix.Count) { $p.FixCommands = @($autofix) + @($p.FixCommands) }
                if (-not $p.DocUrl) { $p.DocUrl = ($ids | ForEach-Object { $_.DocUrl } | Where-Object { $_ } | Select-Object -First 1) }
            }
        }
        if (-not $r.Rule -and $r.ToolIds.Count -eq 0) {
            # Layer 7: nothing matched. Say so, show the evidence, do not invent a cause.
            $anchor = if ($check.Log -and $check.Log.Anchor) { ([string]$check.Log.Anchor -replace '^##\[error\]', '').Trim() } else { '' }
            $p.RuleId = 'unknown'
            $p.Category = 'Unknown'
            $p.Confidence = 'Low'
            $p.FixCost = 3
            $p.Title = "Unknown failure in '$($check.Name)'"
            $p.Hypothesis = if ($anchor) { "Unverified: the first error line is '$(if ($anchor.Length -gt 200) { $anchor.Substring(0, 200) + '...' } else { $anchor })'." } else { $null }
            $p.FixSteps = @(
                "No rule in the rule pack matches this failure. PRDoctor does not guess the cause."
                $(if ($anchor) { "Best hypothesis (unverified, low confidence): the first error line in the failed step is: $(if ($anchor.Length -gt 200) { $anchor.Substring(0, 200) + '...' } else { $anchor })" } else { 'No log or check output was available. Open the check details.' })
                'Read the full log of the failed step. Once the cause is known, add a rule to rules/ so the next occurrence is diagnosed.'
            )
            $p.FixCommands = @($logCommand)
        }
        if ($isCascading) {
            $p.Title = "$($names -join ', '): follows the failure of $(if ($from.Count) { $from -join ', ' } else { 'another check' })"
            $p.FixSteps = @("Do not fix this separately. It is a consequence of: $(if ($from.Count) { $from -join ', ' } else { 'the root-cause findings' }).") + @($p.FixSteps | Select-Object -First 1)
            $p.FixCommands = @()
            $p.FixCost = 0
        }
        elseif ($r.IsAggregate -and $cancelled.Count -gt 0) {
            $p.FixSteps = @("No other job failed, but these were cancelled: $($cancelled -join ', '). A cancelled gated job fails the gate. Rerun the workflow.") + @($p.FixSteps)
            $p.Confidence = 'Medium'
        }
        elseif ($r.Flaky) {
            $p.Flakiness = 'ProbablyFlaky'
            $p.FixSteps = @("Probably flaky: $($r.Flaky) Rerun the failed jobs before changing code.") + @($p.FixSteps)
            if ($rerun -and $rerun -notin $p.FixCommands) { $p.FixCommands = @($rerun) + @($p.FixCommands) }
            $p.FixCost = 0
        }
        ConvertTo-PRDFinding $p
    }
}

function Get-PRDDiagnosisObject {
    <#
    .SYNOPSIS
    Runs the layers over collected PR data and returns one PRDoctor.Diagnosis.
    .DESCRIPTION
    Pure function of its inputs: no network, no git, no clock. The same data and rules give the same
    diagnosis, which is what makes the golden tests possible.
    #>
    [CmdletBinding()]
    [OutputType('PRDoctor.Diagnosis')]
    param(
        [Parameter(Mandatory)]$Data,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rule,
        [switch]$IncludeCascading
    )
    $findings = [System.Collections.Generic.List[object]]::new()
    $platform = @(Get-PRDPlatformFinding -Data $Data -Rule $Rule)
    foreach ($f in $platform) { $findings.Add($f) }
    foreach ($f in @(Get-PRDMergeStateFinding -Data $Data)) { $findings.Add($f) }

    # During an outage that stalls this PR's runs, code-level diagnosis of checks is not trustworthy.
    $outage = @($platform | Where-Object RuleId -EQ 'platform-github-outage-stalled-runs').Count -gt 0
    $checkFindings = @(Get-PRDCheckFinding -Data $Data -Rule $Rule)
    if ($outage) {
        foreach ($f in $checkFindings) {
            if ($f.Cause -eq 'RootCause' -and $f.Severity -ne 'Info') {
                $f.Confidence = 'Low'
                $f.FixSteps = @('A GitHub incident is in progress. Wait for it to end and rerun before acting on this finding.') + @($f.FixSteps)
            }
        }
    }
    foreach ($f in $checkFindings) { $findings.Add($f) }
    foreach ($f in @(Get-PRDReviewFinding -Data $Data)) { $findings.Add($f) }

    $severityRank = @{ Blocking = 0; Warning = 1; Info = 2 }
    $all = @($findings | Sort-Object @{ e = { if ($_.Cause -eq 'Cascading') { 1 } else { 0 } } }, @{ e = { $severityRank[$_.Severity] } }, @{ e = { $_.FixCost } }, @{ e = { if ($_.Confidence -eq 'Low') { 1 } else { 0 } } })
    $cascading = @($all | Where-Object Cause -EQ 'Cascading')
    $shown = if ($IncludeCascading) { $all } else { @($all | Where-Object Cause -NE 'Cascading') }

    $pr = $Data.PullRequest
    $blocking = @($all | Where-Object { $_.Severity -eq 'Blocking' -and $_.Cause -eq 'RootCause' })
    $warnings = @($all | Where-Object { $_.Severity -eq 'Warning' -and $_.Cause -eq 'RootCause' })
    $mergeable = [bool]($pr.state -eq 'OPEN' -and $pr.mergeStateStatus -in 'CLEAN', 'HAS_HOOKS', 'UNSTABLE' -and $blocking.Count -eq 0)
    # The summary names every issue that must be fixed, not only the first.
    $list = {
        param($items)
        $i = 0
        (@($items) | ForEach-Object { $i++; "($i) $($_.Title)$(if ($_.Flakiness) { ' [probably flaky: rerun first]' })" }) -join '; '
    }
    $summary = if ($pr.state -ne 'OPEN') {
        $problems = @(@($blocking) + @($warnings))
        "$($pr.state). $($problems.Count) problem(s) on head $($Data.HeadSha.Substring(0, 9))$(if ($problems.Count) { ": $(& $list $problems)" })"
    }
    elseif ($blocking.Count -gt 0) {
        "Blocked by $($blocking.Count) issue$(if ($blocking.Count -ne 1) { 's' }): $(& $list $blocking)$(if ($warnings.Count) { ". Also $($warnings.Count) warning$(if ($warnings.Count -ne 1) { 's' }): $(& $list $warnings)" })"
    }
    elseif ($mergeable) {
        "Ready to merge$(if ($warnings.Count) { ". $($warnings.Count) warning$(if ($warnings.Count -ne 1) { 's' }): $(& $list $warnings)" } else { '.' })"
    }
    else {
        $pending = @($all | Where-Object Cause -EQ 'RootCause')
        if ($pending.Count -gt 0) { "Not mergeable yet: $(& $list $pending). Next: $(@($pending[0].FixSteps)[-1])" }
        else { "Not mergeable (mergeStateStatus=$($pr.mergeStateStatus)) and nothing explains it. Open the PR page: the merge box names the unmet requirement (gh pr view $($Data.Number) --repo $($Data.Repo) --web)." }
    }
    [pscustomobject]@{
        PSTypeName      = 'PRDoctor.Diagnosis'
        Pr              = $Data.Number
        Repo            = $Data.Repo
        HeadSha         = $Data.HeadSha
        Mergeable       = $mergeable
        Summary         = $summary
        Findings        = @($shown)
        Title           = [string]$pr.title
        Url             = [string]$pr.url
        State           = [string]$pr.state
        MergeState      = [string]$pr.mergeStateStatus
        HeadRef         = [string]$pr.headRefName
        BaseRef         = [string]$pr.baseRefName
        CascadingCount  = $cascading.Count
        CacheDirectory  = [string]$Data.CacheDirectory
    }
}
