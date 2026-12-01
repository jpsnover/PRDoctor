Set-StrictMode -Version Latest

function ConvertTo-PRDSlug {
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Text, [int]$Length = 40)
    $s = (($Text ?? '').ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
    if ($s.Length -gt $Length) { $s = $s.Substring(0, $Length).Trim('-') }
    return $s
}

function Get-PRDShortHash {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Text)
    $bytes = [System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Text))
    return ([System.Convert]::ToHexString($bytes)).Substring(0, 6).ToLowerInvariant()
}

function ConvertTo-PRDLogRegex {
    <#
    .SYNOPSIS
    Turns a normalised signature into a regular expression that matches the original log lines.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Signature)
    $s = $Signature -replace ' \[Process completed with exit code <n>\.?\]$', ''
    if ($s.Length -gt 110) { $s = $s.Substring(0, 110) }
    $s = $s -replace '<[a-z]*$', ''
    $r = [regex]::Escape($s)
    $r = $r -replace '<sha>', '[0-9a-f]{7,40}'
    $r = $r -replace '<time>', '\S+'
    $r = $r -replace '<dur>', '\d+(\.\d+)?\s?(ms|s|sec|seconds|m|min)'
    $r = $r -replace '<n>', '\d+'
    $r = $r -replace '\\ ', '\s+'
    return $r
}

function Get-PRDCategoryGuess {
    <#
    .SYNOPSIS
    Guesses a draft category from the check name and signature. A human confirms it during review.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Check, [string]$Signature)
    $text = "$Check $Signature"
    switch -Regex ($text) {
        'approval|hold-guard|gv-guard|tier|merge-approval|consult|review|gate-files' { return 'ReviewGate' }
        'ci-gate|gated job|needs\.' { return 'Aggregate' }
        'audit|trivy|codeql|secret|vulnerab' { return 'Security' }
        'lint|eslint|tsc|TS<n>|PSScriptAnalyzer|format|prettier' { return 'Lint' }
        'ETIMEDOUT|ECONNRESET|timed out|timeout|rate limit|<n> Bad Gateway|socket hang up' { return 'Network' }
        'npm ERR|pnpm|lockfile|install|restore|dependency' { return 'Dependency' }
        'test|pester|vitest|jest|pytest|playwright|spec' { return 'Test' }
        'build|compile|docker|container' { return 'Build' }
        'schema|doc|drift|budget|check' { return 'RepoPolicy' }
        default { return 'Unknown' }
    }
}

function Get-PRDTopValue {
    [CmdletBinding()]
    param([object[]]$Value, [int]$First = 5)
    @($Value | Where-Object { $_ } | Group-Object | Sort-Object Count -Descending | Select-Object -First $First | ForEach-Object {
            [pscustomobject]@{ Value = $_.Name; Count = $_.Count }
        })
}

function Get-PRDPathBucket {
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Path)
    $parts = @($Path -split '/')
    if ($parts.Count -le 2) { return $Path }
    return ($parts[0..1] -join '/') + '/'
}

function Group-PRDTransition {
    <#
    .SYNOPSIS
    Clusters harvested transitions into failure patterns keyed on check and log signature.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Transition)

    $groups = $Transition | Group-Object {
        $sig = if ($_.Evidence -and $_.Evidence.Signature) { $_.Evidence.Signature } else { '<no-evidence>' }
        "$($_.Check -replace '\(\d+\)', '(n)')||$sig"
    }
    foreach ($g in $groups) {
        $items = @($g.Group)
        $first = $items[0]
        $signature = ($g.Name -split '\|\|', 2)[1]
        $kinds = @{ CodeFix = 0; Rerun = 0; Retrigger = 0; Unrecovered = 0 }
        foreach ($i in $items) { $kinds[$i.Kind]++ }
        $resolved = $kinds.CodeFix + $kinds.Rerun + $kinds.Retrigger
        $codeFixes = @($items | Where-Object { $_.Kind -eq 'CodeFix' })
        $withDiff = @($codeFixes | Where-Object { $_.Diff -and @($_.Diff.Files).Count -gt 0 })
        $bucketHits = @($withDiff | ForEach-Object { @($_.Diff.Files | ForEach-Object { Get-PRDPathBucket -Path $_.Path } | Select-Object -Unique) })
        $topBuckets = @(Get-PRDTopValue -Value $bucketHits -First 5)
        $topFiles = @(Get-PRDTopValue -Value @($withDiff | ForEach-Object { $_.Diff.Files | ForEach-Object { $_.Path } }) -First 5)
        $fixMessages = @($codeFixes | ForEach-Object { @($_.FixCommits | Where-Object { $_.Parents -le 1 } | Select-Object -Last 1) } | ForEach-Object { $_.Message } | Where-Object { $_ } | Select-Object -Unique -First 5)
        $unrecoveredMerged = @($items | Where-Object { $_.Kind -eq 'Unrecovered' -and $_.PrState -eq 'MERGED' }).Count
        $withCo = @($items | Where-Object { @($_.CoFailures).Count -gt 0 }).Count
        $topCo = @(Get-PRDTopValue -Value @($items | ForEach-Object { $_.CoFailures }) -First 3)

        $reasons = [System.Collections.Generic.List[string]]::new()
        if ($items.Count -ge 3) {
            $shares = @($kinds.CodeFix, $kinds.Rerun, $kinds.Retrigger | Where-Object { $resolved -gt 0 -and ($_ / $resolved) -ge 0.25 })
            if ($shares.Count -ge 2) { $reasons.Add("Mixed resolution: code fix $($kinds.CodeFix), rerun $($kinds.Rerun), re-trigger without code $($kinds.Retrigger).") }
            if ($withDiff.Count -ge 3 -and $topBuckets.Count -gt 0 -and ($topBuckets[0].Count / $withDiff.Count) -lt 0.5) {
                $reasons.Add("Fixes are scattered: the most common location ($($topBuckets[0].Value)) was touched in only $($topBuckets[0].Count) of $($withDiff.Count) fixes.")
            }
            if ($unrecoveredMerged / $items.Count -ge 0.5) { $reasons.Add("Merged while still red in $unrecoveredMerged of $($items.Count) cases: advisory, non-required or cascading.") }
            if ($withCo / $items.Count -ge 0.8 -and $topCo.Count -gt 0) { $reasons.Add("Fails together with '$($topCo[0].Value)' in most cases: likely Cascading.") }
        }
        if ($signature -eq '<no-evidence>') { $reasons.Add('No log evidence was collected (log expired or over the per-check sample cap).') }

        $representative = $items | Where-Object { $_.Evidence -and $_.Evidence.Excerpt } | Select-Object -First 1
        [pscustomobject]@{
            Key = $g.Name
            CheckKey = $first.CheckKey
            Check = ($first.Check -replace '\(\d+\)', '(n)')
            Workflow = (@($items | ForEach-Object { $_.Workflow } | Where-Object { $_ } | Select-Object -Unique) -join ', ')
            App = $first.App
            Signature = $signature
            Count = $items.Count
            PrCount = @($items | ForEach-Object { "$($_.Repo)#$($_.Pr)" } | Select-Object -Unique).Count
            Repos = @($items | ForEach-Object { $_.Repo } | Select-Object -Unique)
            Kinds = [pscustomobject]$kinds
            FlakyLikelihood = if ($resolved -gt 0) { [Math]::Round($kinds.Rerun / $resolved, 2) } else { 0.0 }
            FailedSteps = @(Get-PRDTopValue -Value @($items | ForEach-Object { if ($_.Evidence) { $_.Evidence.FailedStep } }) -First 3)
            TopFixBuckets = $topBuckets
            TopFixFiles = $topFiles
            FixMessages = $fixMessages
            CoFailures = $topCo
            Reasons = $reasons.ToArray()
            Examples = @($items | Select-Object -First 5 | ForEach-Object { [pscustomobject]@{ Ref = "$($_.Repo)#$($_.Pr)"; Url = $_.PrUrl; Kind = $_.Kind } })
            Anchor = if ($representative) { [string]$representative.Evidence.Anchor } else { '' }
            Excerpt = if ($representative) { [string]$representative.Evidence.Excerpt } else { '' }
            Patch = (@($withDiff | Where-Object { $_.Diff.Patch } | Select-Object -First 1 | ForEach-Object { $_.Diff.Patch }) -join '')
            Items = $items
        }
    }
}

function ConvertTo-PRDDraftRule {
    <#
    .SYNOPSIS
    Converts one cluster into a draft rule in the rule-pack schema.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Cluster)

    $c = $Cluster
    $fix = [System.Collections.Generic.List[string]]::new()
    $commands = [System.Collections.Generic.List[string]]::new()
    $resolved = $c.Kinds.CodeFix + $c.Kinds.Rerun + $c.Kinds.Retrigger
    if ($c.Kinds.Rerun -gt 0 -and $c.FlakyLikelihood -ge 0.5) {
        $fix.Add("A plain rerun fixed this in $($c.Kinds.Rerun) of $resolved resolved cases. Rerun the failed jobs first.")
        $commands.Add('gh run rerun {runId} --failed --repo {repo}')
    }
    if ($c.Kinds.Retrigger -gt 0 -and $c.Kinds.Retrigger -ge $c.Kinds.CodeFix) {
        $fix.Add("This check went green on the same commit without a code change in $($c.Kinds.Retrigger) of $resolved resolved cases (a later event re-ran it, for example an approval, a label or a comment). Satisfy the condition it reports, then let it re-evaluate.")
    }
    if ($c.Kinds.CodeFix -gt 0) {
        $where = if (@($c.TopFixBuckets).Count) { (@($c.TopFixBuckets) | Select-Object -First 3 | ForEach-Object { "$($_.Value) ($($_.Count)x)" }) -join ', ' } else { 'not recorded' }
        $fix.Add("A code change fixed this in $($c.Kinds.CodeFix) of $resolved resolved cases. Files changed by past fixes: $where.")
        foreach ($m in @($c.FixMessages | Select-Object -First 3)) { $fix.Add("Past fix: $m") }
    }
    if ($c.Kinds.Rerun -gt 0 -and $c.FlakyLikelihood -lt 0.5) {
        $fix.Add("A plain rerun fixed this in $($c.Kinds.Rerun) of $resolved resolved cases. If the failure looks unrelated to the diff, try a rerun.")
        $commands.Add('gh run rerun {runId} --failed --repo {repo}')
    }
    if ($fix.Count -eq 0) { $fix.Add('No fix was observed in the harvested history. This failure was never seen to recover.') }

    $step = if (@($c.FailedSteps).Count) { " in step '$($c.FailedSteps[0].Value)'" } else { '' }
    $anchor = if ($c.Anchor) { ($c.Anchor -replace '^##\[error\]', '').Trim() } else { $c.Signature }
    if ($anchor.Length -gt 160) { $anchor = $anchor.Substring(0, 160) + '...' }
    $match = [ordered]@{ checkName = '^' + ([regex]::Escape($c.Check) -replace '\\\(n\\\)', '\(\d+\)') + '$' }
    if ($c.Signature -ne '<no-evidence>') { $match.logRegex = ConvertTo-PRDLogRegex -Signature $c.Signature }

    [ordered]@{
        id = 'h-' + (ConvertTo-PRDSlug -Text $c.Check -Length 32) + '-' + (Get-PRDShortHash -Text $c.Key)
        category = Get-PRDCategoryGuess -Check $c.Check -Signature $c.Signature
        layer = 'CheckFailure'
        match = $match
        diagnosis = "Check '$($c.Check)' failed${step}: $anchor"
        fix = $fix.ToArray()
        fixCommands = $commands.ToArray()
        autofix = $null
        docUrl = $null
        flakyLikelihood = $c.FlakyLikelihood
        source = 'harvested'
        examples = @($c.Examples | ForEach-Object { $_.Ref } | Select-Object -Unique)
        hits = $c.Count
        workflow = $c.Workflow
        stats = [ordered]@{ codeFix = $c.Kinds.CodeFix; rerun = $c.Kinds.Rerun; retrigger = $c.Kinds.Retrigger; unrecovered = $c.Kinds.Unrecovered; pullRequests = $c.PrCount }
        needsReview = (@($c.Reasons).Count -gt 0)
        reviewReasons = @($c.Reasons)
        reviewed = $false
    }
}

function Merge-PRDHarvestedRule {
    <#
    .SYNOPSIS
    Merges fresh draft rules into an existing harvested rule file without losing human edits.
    .DESCRIPTION
    A rule marked "reviewed": true keeps its hand-written category, diagnosis, fix, fixCommands, autofix,
    docUrl and match. Only its statistics (hits, examples, stats, flakyLikelihood) are refreshed.
    Rules that no longer appear in the history are kept with their old numbers.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()][AllowEmptyCollection()][object[]]$Existing,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Fresh
    )
    $byId = [ordered]@{}
    foreach ($rule in @($Existing | Where-Object { $_ })) { $byId[[string]$rule.id] = $rule }
    $added = 0
    $updated = 0
    foreach ($rule in $Fresh) {
        $id = [string]$rule.id
        if ($byId.Contains($id)) {
            $old = $byId[$id]
            $isReviewed = $old.PSObject.Properties['reviewed'] -and $old.reviewed
            if ($isReviewed) {
                foreach ($name in 'hits', 'examples', 'stats', 'flakyLikelihood') {
                    $old | Add-Member -NotePropertyName $name -NotePropertyValue $rule[$name] -Force
                }
            }
            else {
                $byId[$id] = [pscustomobject]$rule
            }
            $updated++
        }
        else {
            $byId[$id] = [pscustomobject]$rule
            $added++
        }
    }
    [pscustomobject]@{ Rules = @($byId.Values); Added = $added; Updated = $updated }
}
