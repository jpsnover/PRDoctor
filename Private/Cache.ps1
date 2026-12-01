Set-StrictMode -Version Latest

function Get-PRDCacheRoot {
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if ($env:PRDOCTOR_CACHE) { return $env:PRDOCTOR_CACHE }
    $base = if ($env:TEMP) { $env:TEMP } else { [System.IO.Path]::GetTempPath() }
    return (Join-Path $base 'PRDoctor')
}

function Get-PRDCachePath {
    <#
    .SYNOPSIS
    Builds a cache file path: <root>/<owner>__<name>/<segment>/<segment>...
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Repo,
        [Parameter(Mandatory)][string[]]$Segment
    )
    $path = Join-Path (Get-PRDCacheRoot) ($Repo -replace '[\\/]', '__')
    foreach ($s in $Segment) { $path = Join-Path $path ($s -replace '[<>:"|?*\\/]', '_') }
    return $path
}

function Read-PRDCache {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [switch]$Raw)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $text = [System.IO.File]::ReadAllText($Path)
    if ($Raw) { return $text }
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    return ($text | ConvertFrom-Json -Depth 64)
}

function Write-PRDCache {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [AllowNull()]$Value, [switch]$Raw)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
    $text = if ($Raw) { [string]$Value } else { ConvertTo-Json -InputObject $Value -Depth 64 -Compress }
    [System.IO.File]::WriteAllText($Path, $text, [System.Text.UTF8Encoding]::new($false))
}
