Set-StrictMode -Version Latest

function Format-PRDMarkdownCell {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][string]$Text, [int]$Length = 110)
    $t = (($Text ?? '') -replace '\s+', ' ' -replace '\|', '\|').Trim()
    if ($t.Length -gt $Length) { $t = $t.Substring(0, $Length) + '...' }
    return $t
}

function Get-PRDCloseReasonBucket {
    <#
    .SYNOPSIS
    Sorts a closed-unmerged PR into a reason bucket from its last comment and title.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Text)
    switch -Regex ($Text) {
        'supersed|replaced by|in favou?r of|folded into|rolled into|re-?cut|recut|re-?open(ed)? as|carried (by|in)|moved to #' { return 'Superseded by another PR' }
        'duplicate|already (merged|landed|fixed|on main)|landed (in|via)' { return 'Already landed / duplicate' }
        'conflict|rebase|stale|out of date|behind' { return 'Stale or conflicting' }
        'not (needed|planned)|no longer|abandon|withdraw|wont ?fix|won''t' { return 'No longer needed' }
        'dequeue|ejected|merge queue|queue' { return 'Merge-queue ejection' }
        'fail|red|broken|ci\b' { return 'CI could not be made green' }
        '^\s*$' { return 'No reason stated' }
        default { return 'Other (stated, unclassified)' }
    }
}

function ConvertTo-PRDHistoryReport {
    <#
    .SYNOPSIS
    Renders the Phase 0 history report as Markdown.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object[]]$Harvest,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Cluster,
        [int]$Top = 25
    )
    $sb = [System.Text.StringBuilder]::new()
    $line = { param($s = '') $null = $sb.AppendLine($s) }
    $transitions = @($Harvest | ForEach-Object { $_.Transitions })
    $events = @($Harvest | ForEach-Object { $_.Events })

    & $line '# PR history: failure patterns and the fixes that worked'
    & $line
    & $line "Generated $([datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm')) UTC by ``Update-PRFixKnowledge``. Draft rules are in ``rules/harvested.json``."
    & $line
    & $line '## Scope'
    & $line
    & $line '| Repo | PRs | Merged | Closed unmerged | Red checks found | Fixed by code | Green on same commit, new run | Fixed by plain rerun | Never recovered |'
    & $line '|---|---:|---:|---:|---:|---:|---:|---:|---:|'
    foreach ($h in $Harvest) {
        $t = @($h.Transitions)
        $e = @($h.Events)
        & $line ("| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} | {8} |" -f $h.Repo, $h.PullRequests,
            @($e | Where-Object State -EQ 'MERGED').Count, @($e | Where-Object State -EQ 'CLOSED').Count, $t.Count,
            @($t | Where-Object Kind -EQ 'CodeFix').Count, @($t | Where-Object Kind -EQ 'Retrigger').Count,
            @($t | Where-Object Kind -EQ 'Rerun').Count, @($t | Where-Object Kind -EQ 'Unrecovered').Count)
    }
    & $line
    $withEvidence = @($transitions | Where-Object { $_.Evidence -and $_.Evidence.Signature }).Count
    & $line "Log evidence was collected for $withEvidence of $($transitions.Count) red checks. The rest had expired logs or were over the per-check sample cap; they are counted under ``<no-evidence>``."
    & $line
    & $line 'How to read the columns:'
    & $line
    & $line '- **Code** - the check failed on one head commit and passed on a later one. The fix is the diff between them.'
    & $line '- **Re-trigger** - the check failed and later passed on the same commit in a new run. No code changed; something else did (an approval, a label, a comment, a manual re-run of the whole workflow).'
    & $line '- **Rerun** - attempt 1 of the workflow run failed and a later attempt of the same run passed. This is the flaky signal.'
    & $line '- **Unrecovered** - the check was still red on the last commit that reported it.'
    & $line

    $ranked = @($Cluster | Sort-Object Count -Descending)
    $topClusters = @($ranked | Select-Object -First $Top)
    & $line "## Top $Top patterns by frequency"
    & $line
    & $line '| # | Hits | PRs | Check | Signature | Code | Re-trigger | Rerun | Unrecovered | Flaky | Review? |'
    & $line '|---:|---:|---:|---|---|---:|---:|---:|---:|---:|---|'
    $rank = 0
    foreach ($c in $topClusters) {
        $rank++
        & $line ("| [{0}](#pattern-{0}) | {1} | {2} | ``{3}`` | {4} | {5} | {6} | {7} | {8} | {9:p0} | {10} |" -f $rank, $c.Count, $c.PrCount,
            (Format-PRDMarkdownCell -Text $c.Check -Length 40), (Format-PRDMarkdownCell -Text $c.Signature -Length 90),
            $c.Kinds.CodeFix, $c.Kinds.Retrigger, $c.Kinds.Rerun, $c.Kinds.Unrecovered, $c.FlakyLikelihood,
            $(if (@($c.Reasons).Count) { '**yes**' } else { '' }))
    }
    & $line

    & $line '## Clusters that need a human decision'
    & $line
    $flagged = @($ranked | Where-Object { @($_.Reasons).Count -gt 0 -and $_.Count -ge 3 })
    if ($flagged.Count -eq 0) { & $line 'None.' }
    foreach ($c in $flagged) {
        & $line ("- ``{0}`` - {1} ({2} hits): {3}" -f $c.Check, (Format-PRDMarkdownCell -Text $c.Signature -Length 80), $c.Count, ($c.Reasons -join ' '))
    }
    & $line

    & $line '## Pattern details'
    $rank = 0
    foreach ($c in $topClusters) {
        $rank++
        & $line
        & $line "<a id=""pattern-$rank""></a>"
        & $line "### $rank. ``$($c.Check)`` - $(Format-PRDMarkdownCell -Text $c.Signature -Length 100)"
        & $line
        $workflow = if ($c.Workflow) { $c.Workflow } elseif ($c.App) { "app $($c.App)" } else { 'n/a' }
        & $line "- **Frequency:** $($c.Count) hits in $($c.PrCount) PRs. Workflow: $workflow. Repos: $($c.Repos -join ', ')."
        if (@($c.FailedSteps).Count) { & $line "- **Failing step:** $((@($c.FailedSteps) | ForEach-Object { "$($_.Value) ($($_.Count)x)" }) -join '; ')" }
        & $line "- **Resolution:** code fix $($c.Kinds.CodeFix), re-trigger without code $($c.Kinds.Retrigger), plain rerun $($c.Kinds.Rerun), never recovered $($c.Kinds.Unrecovered). Flaky likelihood $('{0:p0}' -f $c.FlakyLikelihood)."
        if (@($c.CoFailures).Count) { & $line "- **Fails together with:** $((@($c.CoFailures) | ForEach-Object { "$($_.Value) ($($_.Count)x)" }) -join '; ')" }
        if (@($c.TopFixBuckets).Count) { & $line "- **Where the fixes landed:** $((@($c.TopFixBuckets) | ForEach-Object { "``$($_.Value)`` ($($_.Count)x)" }) -join ', ')" }
        if (@($c.FixMessages).Count) {
            & $line '- **Fix commits that worked:**'
            foreach ($m in $c.FixMessages) { & $line "  - $(Format-PRDMarkdownCell -Text $m -Length 160)" }
        }
        if (@($c.Reasons).Count) { & $line "- **Needs a decision:** $($c.Reasons -join ' ')" }
        & $line "- **Examples:** $((@($c.Examples) | ForEach-Object { "[$($_.Ref)]($($_.Url)) ($($_.Kind))" }) -join ', ')"
        if ($c.Excerpt) {
            $excerptLines = @($c.Excerpt -split "`n")
            $anchorAt = [Array]::IndexOf($excerptLines, $c.Anchor)
            if ($anchorAt -lt 0) { $anchorAt = [Math]::Min(20, $excerptLines.Count - 1) }
            $from = [Math]::Max(0, $anchorAt - 5)
            $to = [Math]::Min($excerptLines.Count - 1, $anchorAt + 3)
            & $line
            & $line 'Representative log signature:'
            & $line
            & $line '```text'
            foreach ($l in $excerptLines[$from..$to]) { & $line ($(if ($l.Length -gt 220) { $l.Substring(0, 220) + ' ...' } else { $l }) -replace '```', "'''") }
            & $line '```'
        }
    }
    & $line

    & $line '## Flaky checks (a plain rerun fixed them)'
    & $line
    $flaky = @($transitions | Where-Object Kind -EQ 'Rerun' | Group-Object CheckKey | Sort-Object Count -Descending | Select-Object -First 15)
    if ($flaky.Count -eq 0) { & $line 'No run in the window went green on a later attempt.' }
    else {
        & $line '| Check | Rerun-fixed | Top signature |'
        & $line '|---|---:|---|'
        foreach ($g in $flaky) {
            $sig = @($g.Group | ForEach-Object { if ($_.Evidence) { $_.Evidence.Signature } } | Where-Object { $_ } | Group-Object | Sort-Object Count -Descending | Select-Object -First 1)
            & $line ("| ``{0}`` | {1} | {2} |" -f $g.Name, $g.Count, $(if ($sig) { Format-PRDMarkdownCell -Text $sig[0].Name -Length 110 } else { '' }))
        }
    }
    & $line

    & $line '## Review threads resolved by a later commit'
    & $line
    $threads = @($events | ForEach-Object { $pr = $_; $_.Threads | ForEach-Object { $_ | Add-Member -NotePropertyName PrRef -NotePropertyValue "$($pr.Repo)#$($pr.Pr)" -Force -PassThru | Add-Member -NotePropertyName PrUrl -NotePropertyValue $pr.PrUrl -Force -PassThru } })
    $fixed = @($threads | Where-Object FixedByCommit)
    $changes = @($events | Where-Object { @($_.ChangesRequested).Count -gt 0 })
    & $line "- Review threads: $($threads.Count) in total, $(@($threads | Where-Object Resolved).Count) resolved, $($fixed.Count) resolved after a later commit."
    & $line "- PRs with a changes-requested review: $($changes.Count) ($(@($changes | Where-Object State -EQ 'MERGED').Count) later merged)."
    if ($fixed.Count -gt 0) {
        & $line "- Reviewers whose threads were fixed by a commit: $((@(Get-PRDTopValue -Value @($fixed | ForEach-Object Author) -First 6) | ForEach-Object { "$($_.Value) ($($_.Count))" }) -join ', ')"
        & $line "- Most-commented locations: $((@(Get-PRDTopValue -Value @($fixed | ForEach-Object { Get-PRDPathBucket -Path $_.Path }) -First 6) | ForEach-Object { "``$($_.Value)`` ($($_.Count))" }) -join ', ')"
        & $line
        & $line '| PR | File | Ask |'
        & $line '|---|---|---|'
        foreach ($t in ($fixed | Select-Object -First 12)) {
            & $line ("| [{0}]({1}) | ``{2}:{3}`` | {4} |" -f $t.PrRef, $t.PrUrl, $t.Path, $t.Line, (Format-PRDMarkdownCell -Text $t.Ask -Length 150))
        }
    }
    if ($changes.Count -gt 0) {
        & $line
        & $line 'Changes-requested reviews (sample):'
        & $line
        & $line '| PR | State | Reviewer | Ask |'
        & $line '|---|---|---|---|'
        foreach ($p in ($changes | Select-Object -First 12)) {
            $r = @($p.ChangesRequested)[0]
            & $line ("| [{0}#{1}]({2}) | {3} | {4} | {5} |" -f $p.Repo, $p.Pr, $p.PrUrl, $p.State, $r.Author, (Format-PRDMarkdownCell -Text $r.Ask -Length 150))
        }
    }
    & $line

    & $line '## Merge state: branches brought up to date, queue removals'
    & $line
    $synced = @($events | Where-Object { $_.BaseMerges -gt 0 })
    $forced = @($events | Where-Object { $_.ForcePushes -gt 0 })
    & $line "- PRs that merged the base branch into the head (BEHIND or DIRTY fixed with a merge commit): $($synced.Count), of which $(@($synced | Where-Object State -EQ 'MERGED').Count) merged."
    & $line "- PRs with a force-push (BEHIND or DIRTY fixed with a rebase, or history rewritten): $($forced.Count), of which $(@($forced | Where-Object State -EQ 'MERGED').Count) merged."
    & $line '- GitHub does not keep a history of mergeStateStatus, so DIRTY and BEHIND cannot be told apart after the fact. The two counts above are the observable fixes.'
    $removals = @($events | ForEach-Object { $pr = $_; $_.QueueRemovals | ForEach-Object { [pscustomobject]@{ Reason = $_; Pr = $pr } } })
    if ($removals.Count -gt 0) {
        & $line
        & $line '| Merge-queue removal reason | Count | PRs later merged | Examples |'
        & $line '|---|---:|---:|---|'
        foreach ($g in ($removals | Group-Object Reason | Sort-Object Count -Descending)) {
            $prsInGroup = @($g.Group | ForEach-Object { $_.Pr } | Sort-Object Pr -Unique)
            & $line ("| {0} | {1} | {2} | {3} |" -f (Format-PRDMarkdownCell -Text $g.Name -Length 90), $g.Count, @($prsInGroup | Where-Object State -EQ 'MERGED').Count,
                ((@($prsInGroup | Select-Object -First 3) | ForEach-Object { "[#$($_.Pr)]($($_.PrUrl))" }) -join ', '))
        }
    }
    $disabled = @($events | ForEach-Object { $_.AutoMergeDisabled } | Where-Object { $_ })
    if ($disabled.Count -gt 0) {
        & $line
        & $line "Auto-merge was disabled $($disabled.Count) times. Reasons: $((@(Get-PRDTopValue -Value $disabled -First 5) | ForEach-Object { "$($_.Value) ($($_.Count))" }) -join '; ')"
    }
    & $line

    & $line '## PRs closed without merging'
    & $line
    $closed = @($events | Where-Object State -EQ 'CLOSED')
    & $line "$($closed.Count) PRs were closed unmerged. The reason is taken from the last comment, when there is one."
    & $line
    & $line '| Reason | Count | Examples |'
    & $line '|---|---:|---|'
    foreach ($g in ($closed | Group-Object { Get-PRDCloseReasonBucket -Text $_.CloseReason } | Sort-Object Count -Descending)) {
        & $line ("| {0} | {1} | {2} |" -f $g.Name, $g.Count, ((@($g.Group | Select-Object -First 4) | ForEach-Object { "[$($_.Repo -replace '^.*/', '')#$($_.Pr)]($($_.PrUrl))" }) -join ', '))
    }
    $stated = @($closed | Where-Object { $_.CloseReason } | Select-Object -First 10)
    if ($stated.Count) {
        & $line
        & $line 'Stated reasons (sample):'
        & $line
        foreach ($p in $stated) { & $line "- [$($p.Repo)#$($p.Pr)]($($p.PrUrl)): $(Format-PRDMarkdownCell -Text $p.CloseReason -Length 220)" }
    }
    & $line
    return $sb.ToString()
}
