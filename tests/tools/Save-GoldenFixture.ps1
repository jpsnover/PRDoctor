<#
.SYNOPSIS
Records the collected data of one pull request as a golden-test fixture.

.DESCRIPTION
Calls the module's collector (read-only) and writes the result to tests/fixtures/golden/<pr>-<sha>.json.
The golden tests replay these files through the diagnosis engine, offline.

.EXAMPLE
./tests/tools/Save-GoldenFixture.ps1 -Repo owner/name -Number 123 -AtSha 0a1b2c3d4e
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][int]$Number,
    [string]$AtSha,
    [string]$OutputDirectory = (Join-Path $PSScriptRoot '..' 'fixtures' 'golden')
)
Set-StrictMode -Version Latest
$module = Import-Module (Join-Path $PSScriptRoot '..' '..' 'PRDoctor.psd1') -Force -PassThru
$data = & $module { param($r, $n, $s) Get-PRDPullRequestData -Repo $r -Number $n -AtSha $s } $Repo $Number $AtSha
$data.CacheDirectory = ''
if (-not (Test-Path -LiteralPath $OutputDirectory)) { $null = New-Item -ItemType Directory -Path $OutputDirectory -Force }
$path = Join-Path $OutputDirectory ("{0}-{1}.json" -f $Number, $data.HeadSha.Substring(0, 9))
[System.IO.File]::WriteAllText($path, ($data | ConvertTo-Json -Depth 30), [System.Text.UTF8Encoding]::new($false))
Get-Item -LiteralPath $path
