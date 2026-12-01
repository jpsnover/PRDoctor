function Test-PRDoctorRules {
    <#
    .SYNOPSIS
    Replays every harvested example through the rule pack and reports precision and recall per rule.

    .DESCRIPTION
    Each example in data/harvest-examples.json is a real failed check: its name and its trimmed log.
    The command matches it against the current rule pack and compares the rule that wins with the rule
    that is expected to win.

    The expected rule comes from the accepted baseline (data/replay-baseline.json). An example that is
    not in the baseline yet is expected to match the rule harvested from its own cluster.

    Run it after every rule edit. A rule that starts to steal examples from another rule shows up as
    lower precision; a rule that stops matching its own examples shows up as lower recall. When a
    change is intended (for example a curated rule that replaces several harvested ones), review the
    differences and accept them with -UpdateBaseline.

    .PARAMETER RuleId
    Limits the output to these rules. Wildcards are allowed.

    .PARAMETER UpdateBaseline
    Accepts the current result of every example as the new expected result.

    .PARAMETER Mismatch
    Emits one object per example whose result differs from the expected one, instead of per-rule totals.

    .EXAMPLE
    Test-PRDoctorRules | Where-Object { $_.Precision -lt 1 -or $_.Recall -lt 1 }

    Lists the rules that lost or stole examples since the baseline was accepted.

    .EXAMPLE
    Test-PRDoctorRules -Mismatch | Format-Table Example, Check, Expected, Actual

    Shows each example whose diagnosis changed.

    .EXAMPLE
    Test-PRDoctorRules -UpdateBaseline

    Accepts the current diagnoses as the baseline.

    .OUTPUTS
    PRDoctor.RuleTestResult, or PRDoctor.RuleMismatch with -Mismatch.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The command name is part of the specified public surface.')]
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('PRDoctor.RuleTestResult')]
    [OutputType('PRDoctor.RuleMismatch')]
    param(
        [SupportsWildcards()]
        [string[]]$RuleId,
        [string]$RulePath = (Join-Path $script:PRDModuleRoot 'rules'),
        [string]$ExamplePath = (Join-Path $script:PRDModuleRoot 'data/harvest-examples.json'),
        [string]$BaselinePath = (Join-Path $script:PRDModuleRoot 'data/replay-baseline.json'),
        [switch]$UpdateBaseline,
        [switch]$Mismatch
    )
    Set-StrictMode -Version Latest
    if (-not (Test-Path -LiteralPath $ExamplePath)) {
        $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                [System.IO.FileNotFoundException]::new("No examples at $ExamplePath. Run Update-PRFixKnowledge first."),
                'PRDoctor.NoExamples', [System.Management.Automation.ErrorCategory]::ObjectNotFound, $ExamplePath))
        return
    }
    $rules = @(Import-PRDRulePack -Path $RulePath -Force)
    $examples = @(Get-Content -LiteralPath $ExamplePath -Raw | ConvertFrom-Json -Depth 32)
    $baseline = @{}
    if (Test-Path -LiteralPath $BaselinePath) {
        $stored = Get-Content -LiteralPath $BaselinePath -Raw | ConvertFrom-Json -Depth 8
        foreach ($p in $stored.PSObject.Properties) { $baseline[$p.Name] = [string]$p.Value }
    }

    $ruleIds = @{}
    foreach ($r in $rules) { $ruleIds[$r.Id] = $true }
    $stats = @{}
    $touch = { param($id) if (-not $stats.ContainsKey($id)) { $stats[$id] = [pscustomobject]@{ TP = 0; FP = 0; FN = 0 } }; $stats[$id] }
    $accepted = [ordered]@{}
    $mismatches = [System.Collections.Generic.List[object]]::new()
    foreach ($e in $examples) {
        $key = "$($e.repo)#$($e.pr)|$($e.jobId)"
        $anchor = (Get-PRDLogExcerpt -Text ([string]$e.excerpt) -Cleaned -Context 60).Anchor
        $hit = Find-PRDRule -Rule $rules -CheckName ([string]$e.check) -Text ([string]$e.excerpt) -AnchorText ([string]$anchor)
        $actual = if ($hit) { $hit.Rule.Id } else { 'unknown' }
        $expected = if ($baseline.ContainsKey($key)) { $baseline[$key] } elseif ($ruleIds.ContainsKey([string]$e.expectedRuleId)) { [string]$e.expectedRuleId } else { 'unknown' }
        $accepted[$key] = $actual
        if ($actual -eq $expected) { (& $touch $actual).TP++ }
        else {
            (& $touch $actual).FP++
            (& $touch $expected).FN++
            $mismatches.Add([pscustomobject]@{
                    PSTypeName = 'PRDoctor.RuleMismatch'
                    Example = "$($e.repo)#$($e.pr)"; Check = [string]$e.check; Kind = [string]$e.kind
                    Expected = $expected; Actual = $actual; Url = [string]$e.url; JobId = $e.jobId
                })
        }
    }

    if ($UpdateBaseline) {
        if ($PSCmdlet.ShouldProcess($BaselinePath, "Accept the current result of $($examples.Count) examples as the baseline")) {
            $dir = Split-Path -Parent $BaselinePath
            if ($dir -and -not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
            [System.IO.File]::WriteAllText($BaselinePath, ($accepted | ConvertTo-Json -Depth 4), [System.Text.UTF8Encoding]::new($false))
        }
    }

    if ($Mismatch) { return $mismatches.ToArray() }
    $byId = @{}
    foreach ($r in $rules) { $byId[$r.Id] = $r }
    foreach ($id in ($stats.Keys | Sort-Object)) {
        if ($RuleId -and -not ($RuleId | Where-Object { $id -like $_ })) { continue }
        $s = $stats[$id]
        [pscustomobject]@{
            PSTypeName = 'PRDoctor.RuleTestResult'
            RuleId     = $id
            Source     = if ($byId.ContainsKey($id)) { $byId[$id].Source } else { '' }
            Examples   = $s.TP + $s.FN
            Matched    = $s.TP + $s.FP
            Correct    = $s.TP
            Precision  = if ($s.TP + $s.FP -gt 0) { [Math]::Round($s.TP / ($s.TP + $s.FP), 3) } else { $null }
            Recall     = if ($s.TP + $s.FN -gt 0) { [Math]::Round($s.TP / ($s.TP + $s.FN), 3) } else { $null }
        }
    }
}
