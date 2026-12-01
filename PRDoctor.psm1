Set-StrictMode -Version Latest

$script:PRDModuleRoot = $PSScriptRoot

foreach ($folder in 'Private', 'Public') {
    $path = Join-Path $PSScriptRoot $folder
    if (Test-Path -LiteralPath $path) {
        foreach ($file in (Get-ChildItem -LiteralPath $path -Filter '*.ps1' | Sort-Object Name)) {
            . $file.FullName
        }
    }
}

$public = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' | ForEach-Object BaseName)
Export-ModuleMember -Function $public
