Set-StrictMode -Version Latest

# Lines that mark the real error inside a failed step.
$script:PRDStrongAnchor = [regex]::new(
    '(^##\[error\](?!Process completed with exit code))|(\b[Ee]rror:)|(\berror\s+[A-Z]{1,6}\d{2,5}\b)|(\bFAILED\b)|(^\s*FAIL\b)|(^\s*\[-\]\s)|(Traceback \(most recent call last\))|(AssertionError)|(npm ERR!)|(ERR_PNPM_)|(^fatal:)|(Unhandled exception)|(^panic:)|(RATE-LIMITED)|(API rate limit exceeded)',
    [System.Text.RegularExpressions.RegexOptions]::Compiled)
# Markers a test runner, compiler or gate script prints for the failure itself. They win over a generic
# "Error:" line, which is often application output inside a test that passed.
$script:PRDPrimaryAnchor = [regex]::new(
    '(^##\[error\](?!Process completed with exit code))|(^\s*(FAIL|FAILED)\b)|(^\s*[\u00D7\u2718]\s)|(^\s*\[-\]\s)|(\berror\s+[A-Z]{1,6}\d{2,5}\b)|(AssertionError)|(Traceback \(most recent call last\))|(RATE-LIMITED)|(API rate limit exceeded)|(npm ERR!)|(ERR_PNPM_)|(^not ok\b)',
    [System.Text.RegularExpressions.RegexOptions]::Compiled)
$script:PRDWeakAnchor = [regex]::new(
    '(##\[error\]Process completed with exit code \d+)|(exit(ed with)? code [1-9]\d*)|(##\[error\])',
    [System.Text.RegularExpressions.RegexOptions]::Compiled)
# Lines that report success and only mention the word "error" (a passing test about error handling).
$script:PRDPassingLine = [regex]::new(
    '^\s*(\u2714|\u2713|\[\+\]|ok\b|PASS\b|passed\b)|^##\[(group|endgroup|warning|notice|debug|command)\]|^\[command\]',
    [System.Text.RegularExpressions.RegexOptions]::Compiled -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$script:PRDAnsi = [regex]::new('\x1b\[[0-9;?]*[ -/]*[@-~]', [System.Text.RegularExpressions.RegexOptions]::Compiled)
$script:PRDTimestamp = [regex]::new('^\uFEFF?\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z ?', [System.Text.RegularExpressions.RegexOptions]::Compiled)

function ConvertTo-PRDCleanLog {
    <#
    .SYNOPSIS
    Strips ANSI codes and timestamps from a job log and folds the echoed script of each "Run" group.
    .DESCRIPTION
    GitHub echoes a step's script inside ##[group]Run ... ##[endgroup]. That text often contains the
    words "error" or "exit 1" and is not output, so only the group header is kept.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $out = [System.Collections.Generic.List[string]]::new()
    $inRunGroup = $false
    foreach ($raw in ($Text -split "`r?`n")) {
        $line = $script:PRDTimestamp.Replace($script:PRDAnsi.Replace($raw, ''), '')
        if ($inRunGroup) {
            if ($line.StartsWith('##[endgroup]')) { $inRunGroup = $false }
            continue
        }
        if ($line.StartsWith('##[group]Run ')) {
            $inRunGroup = $true
            $header = if ($line.Length -gt 200) { $line.Substring(0, 200) + ' ...' } else { $line }
            $out.Add($header)
            continue
        }
        $out.Add($line)
    }
    return , $out.ToArray()
}

function Get-PRDLogSignature {
    <#
    .SYNOPSIS
    Normalises one error line into a stable signature (numbers, hashes and durations replaced).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Line)

    $s = $Line -replace '^##\[(error|warning)\]', ''
    $s = $s -replace '^\s*(Error:\s*)+', 'Error: '
    $s = $s -replace '\b[0-9a-f]{7,40}\b', '<sha>'
    $s = $s -replace '\d{4}-\d\d-\d\d[T ]\d\d:\d\d(:\d\d)?(\.\d+)?Z?', '<time>'
    $s = $s -replace '\d+(\.\d+)?\s?(ms|s|sec|seconds|m|min)\b', '<dur>'
    $s = $s -replace '\d+', '<n>'
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -gt 140) { $s = $s.Substring(0, 140) }
    return $s
}

function Find-PRDLogAnchor {
    <#
    .SYNOPSIS
    Finds the error anchor in cleaned log lines and returns its index, kind, step and signature.
    .DESCRIPTION
    Takes the first ##[error] line as the end of the failed step and the preceding "Run" header as its
    start. Inside the step, the first strong error marker wins. Lines that report a pass are skipped.
    With only an exit-code line, the signature comes from the nearest earlier line that says what failed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Line)

    $lines = $Line
    if ($lines.Count -eq 0) {
        return [pscustomobject]@{ Index = -1; ErrorIndex = -1; Kind = 'None'; Step = ''; Signature = '' }
    }
    $errorIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].StartsWith('##[error]')) { $errorIndex = $i; break }
    }
    $stepStart = 0
    $step = ''
    $searchEnd = $lines.Count - 1
    if ($errorIndex -ge 0) {
        $searchEnd = $errorIndex
        for ($i = $errorIndex; $i -ge 0; $i--) {
            if ($lines[$i].StartsWith('##[group]Run ')) { $stepStart = $i; $step = $lines[$i].Substring(9); break }
        }
    }

    $anchor = -1
    $kind = 'None'
    foreach ($pattern in $script:PRDPrimaryAnchor, $script:PRDStrongAnchor) {
        for ($i = $stepStart; $i -le $searchEnd; $i++) {
            if ($script:PRDPassingLine.IsMatch($lines[$i])) { continue }
            if ($pattern.IsMatch($lines[$i])) { $anchor = $i; $kind = 'Strong'; break }
        }
        if ($anchor -ge 0) { break }
    }
    if ($anchor -lt 0) {
        for ($i = $stepStart; $i -le $searchEnd; $i++) {
            if ($lines[$i].StartsWith('##[group]')) { continue }
            if ($script:PRDWeakAnchor.IsMatch($lines[$i])) { $anchor = $i; $kind = 'Weak'; break }
        }
    }
    if ($anchor -lt 0) { $anchor = $lines.Count - 1 }

    $signatureLine = $lines[$anchor]
    if ($kind -ne 'Strong') {
        $best = -1
        for ($i = $anchor - 1; $i -ge $stepStart -and $i -ge $anchor - 15; $i--) {
            $candidate = $lines[$i]
            if ($candidate -notmatch '[A-Za-z]{3}' -or $script:PRDPassingLine.IsMatch($candidate)) { continue }
            if ($best -lt 0) { $best = $i }
            if ($candidate -match '(?i)rate limit|fail|error|denied|not found|invalid|missing|refus|blocked|timed? ?out') { $best = $i; break }
        }
        if ($best -ge 0) { $signatureLine = "$($lines[$best].Trim()) [$($lines[$anchor] -replace '^##\[error\]', '')]" }
    }
    [pscustomobject]@{
        Index      = $anchor
        ErrorIndex = $errorIndex
        Kind       = $kind
        Step       = $step
        Signature  = Get-PRDLogSignature -Line $signatureLine
    }
}

function Get-PRDLogExcerpt {
    <#
    .SYNOPSIS
    Trims a failed-job log to the error region and returns the excerpt, anchor line and signature.
    .PARAMETER Context
    Lines kept before and after the anchor.
    .PARAMETER Cleaned
    The text is already a trimmed excerpt: do not fold "Run" groups again.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [int]$Context = 20,
        [switch]$Cleaned
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return [pscustomobject]@{ Excerpt = ''; Anchor = ''; Signature = ''; Step = ''; AnchorKind = 'None' }
    }
    $lines = if ($Cleaned) { [string[]]@($Text -split "`r?`n") } else { ConvertTo-PRDCleanLog -Text $Text }
    $found = Find-PRDLogAnchor -Line $lines
    $anchor = $found.Index

    $from = [Math]::Max(0, $anchor - $Context)
    $to = [Math]::Min($lines.Count - 1, $anchor + $Context)
    if ($found.ErrorIndex -ge 0 -and $to -gt $found.ErrorIndex + 2) { $to = [Math]::Max($anchor, $found.ErrorIndex + 2) }
    $excerpt = ($lines[$from..$to] | ForEach-Object { if ($_.Length -gt 400) { $_.Substring(0, 400) + ' ...' } else { $_ } }) -join "`n"

    [pscustomobject]@{
        Excerpt    = $excerpt
        Anchor     = $lines[$anchor]
        Signature  = $found.Signature
        Step       = $found.Step
        AnchorKind = $found.Kind
    }
}
