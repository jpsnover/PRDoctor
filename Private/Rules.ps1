Set-StrictMode -Version Latest

$script:PRDRuleCache = @{}

function Import-PRDRulePack {
    <#
    .SYNOPSIS
    Loads every rules/*.json file. Files load in name order; a later rule with the same id replaces an earlier one.
    #>
    [CmdletBinding()]
    param(
        [string]$Path = (Join-Path $script:PRDModuleRoot 'rules'),
        [switch]$Force
    )
    $files = @(Get-ChildItem -LiteralPath $Path -Filter '*.json' -ErrorAction Ignore | Sort-Object Name)
    $stamp = ($files | ForEach-Object { "$($_.FullName)|$($_.LastWriteTimeUtc.Ticks)" }) -join ';'
    if (-not $Force -and $script:PRDRuleCache.ContainsKey($Path) -and $script:PRDRuleCache[$Path].Stamp -eq $stamp) {
        return $script:PRDRuleCache[$Path].Rules
    }
    $byId = [ordered]@{}
    $sourceRank = @{ manual = 3; seed = 2; harvested = 1 }
    foreach ($file in $files) {
        try { $rules = @(Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -Depth 32) }
        catch {
            Write-Warning "Rule file $($file.Name) is not valid JSON and was skipped: $($_.Exception.Message)"
            continue
        }
        foreach ($rule in $rules) {
            if (-not $rule -or -not $rule.PSObject.Properties['id']) { continue }
            $get = { param($name, $default) if ($rule.PSObject.Properties[$name] -and $null -ne $rule.$name) { $rule.$name } else { $default } }
            $match = & $get 'match' ([pscustomobject]@{})
            $mget = { param($name) if ($match.PSObject.Properties[$name] -and $match.$name) { [string]$match.$name } else { $null } }
            $options = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Multiline
            $compiled = [ordered]@{
                Id              = [string]$rule.id
                Category        = [string](& $get 'category' 'Unknown')
                Layer           = [string](& $get 'layer' 'CheckFailure')
                Source          = [string](& $get 'source' 'manual')
                Priority        = [int](& $get 'priority' 0)
                Hits            = [int](& $get 'hits' 0)
                Role            = [string](& $get 'role' 'RootCause')
                Additive        = [bool](& $get 'additive' $false)
                Severity        = [string](& $get 'severity' '')
                Confidence      = [string](& $get 'confidence' '')
                FixCost         = & $get 'fixCost' $null
                Diagnosis       = [string](& $get 'diagnosis' '')
                Title           = [string](& $get 'title' '')
                Fix             = @(& $get 'fix' @())
                FixCommands     = @(& $get 'fixCommands' @())
                Autofix         = & $get 'autofix' $null
                DocUrl          = & $get 'docUrl' $null
                FlakyLikelihood = [double](& $get 'flakyLikelihood' 0)
                Condition       = & $mget 'condition'
                FilesGlob       = & $mget 'files'
                Scope           = if ((& $mget 'scope') -eq 'anchor') { 'anchor' } else { 'excerpt' }
                CheckNameRegex  = $null
                LogRegex        = $null
                File            = $file.Name
            }
            try {
                $checkName = & $mget 'checkName'
                $logRegex = & $mget 'logRegex'
                if ($checkName) { $compiled.CheckNameRegex = [regex]::new($checkName, $options) }
                if ($logRegex) { $compiled.LogRegex = [regex]::new($logRegex, $options) }
            }
            catch {
                Write-Warning "Rule '$($rule.id)' in $($file.Name) has an invalid regular expression and was skipped: $($_.Exception.Message)"
                continue
            }
            $compiled.SourceRank = if ($sourceRank.ContainsKey($compiled.Source)) { $sourceRank[$compiled.Source] } else { 0 }
            $byId[$compiled.Id] = [pscustomobject]$compiled
        }
    }
    $all = @($byId.Values)
    $script:PRDRuleCache[$Path] = [pscustomobject]@{ Stamp = $stamp; Rules = $all }
    return $all
}

function Test-PRDGlob {
    [CmdletBinding()]
    [OutputType([bool])]
    param([string]$Glob, [AllowEmptyCollection()][string[]]$Path)
    if (-not $Glob) { return $true }
    $pattern = $Glob -replace '\*\*/', '*' -replace '\*\*', '*'
    foreach ($p in $Path) { if ($p -like $pattern) { return $true } }
    return $false
}

function Find-PRDRule {
    <#
    .SYNOPSIS
    Matches one failed check against the rule pack and returns the best rule with its regex match.
    .DESCRIPTION
    A rule matches when its checkName regex matches the check name, its logRegex matches the log text and
    its files glob matches a changed file. A rule with match.scope = "anchor" is tested against the error
    anchor line only (-AnchorText), not the whole excerpt: use it for words that also appear in test output. A rule with neither a logRegex nor a condition never matches a
    log: a check name alone is not evidence. The winner is the rule with the highest priority, then the
    most trusted source (manual, seed, harvested), then the most hits.
    This function has no side effects, so one rule can be tested in isolation with -Rule.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rule,
        [AllowEmptyString()][string]$CheckName = '',
        [AllowEmptyString()][string]$Text = '',
        [AllowEmptyString()][string]$AnchorText = '',
        [AllowEmptyCollection()][string[]]$ChangedFile = @(),
        [string[]]$Layer = @('CheckFailure', 'Platform'),
        [AllowEmptyCollection()][string[]]$Condition = @(),
        [switch]$All
    )
    $found = foreach ($r in $Rule) {
        if ($r.Layer -notin $Layer) { continue }
        if (-not $r.LogRegex) { continue }
        if ($r.Condition -and $r.Condition -notin $Condition) { continue }
        if ($r.CheckNameRegex -and -not $r.CheckNameRegex.IsMatch($CheckName)) { continue }
        if ($r.FilesGlob -and -not (Test-PRDGlob -Glob $r.FilesGlob -Path $ChangedFile)) { continue }
        $m = $r.LogRegex.Match($(if ($r.Scope -eq 'anchor') { $AnchorText } else { $Text }))
        if (-not $m.Success) { continue }
        [pscustomobject]@{ Rule = $r; Match = $m }
    }
    $ordered = @($found | Sort-Object @{ e = { $_.Rule.Priority }; Descending = $true }, @{ e = { $_.Rule.SourceRank }; Descending = $true }, @{ e = { $_.Rule.Hits }; Descending = $true })
    if ($All) { return $ordered }
    return ($ordered | Select-Object -First 1)
}

function Expand-PRDTemplate {
    <#
    .SYNOPSIS
    Fills {1}, {name} and context placeholders ({repo}, {pr}, {headRef}, {runId} ...) in rule text.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()][AllowEmptyString()][string]$Template,
        [System.Text.RegularExpressions.Match]$Match,
        [hashtable]$Context = @{}
    )
    if ([string]::IsNullOrEmpty($Template)) { return '' }
    $Match = $Match
    $Context = $Context
    return [regex]::Replace($Template, '\{(\w+)\}', {
            param($token)
            $key = $token.Groups[1].Value
            if ($Match -and $Match.Success) {
                $group = $Match.Groups[$key]
                if ($group -and $group.Success) { return $group.Value.Trim() }
            }
            if ($Context.ContainsKey($key) -and $null -ne $Context[$key] -and "$($Context[$key])" -ne '') { return [string]$Context[$key] }
            return $token.Value
        })
}

function Get-PRDToolDefinition {
    [CmdletBinding()]
    param([string]$Path = (Join-Path $script:PRDModuleRoot 'rules/tools/tool-ids.json'))
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    return @(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -Depth 16)
}

function Find-PRDToolId {
    <#
    .SYNOPSIS
    Extracts tool-native IDs (lint rule names, compiler error codes, test names) from a log excerpt.
    #>
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Text = '', [object[]]$Definition = (Get-PRDToolDefinition))
    $seen = @{}
    foreach ($tool in $Definition) {
        $regex = [regex]::new([string]$tool.regex, [System.Text.RegularExpressions.RegexOptions]::Multiline)
        foreach ($m in $regex.Matches($Text)) {
            $id = if ($m.Groups['id'].Success) { $m.Groups['id'].Value.Trim() } else { $m.Value.Trim() }
            $key = "$($tool.tool)|$id"
            if ($seen.ContainsKey($key) -or $seen.Count -ge 12) { continue }
            $seen[$key] = $true
            $file = if ($m.Groups['file'].Success) { $m.Groups['file'].Value.Trim() } else { '' }
            $context = @{ id = $id; idLower = $id.ToLowerInvariant(); file = $file; idNoPrefix = ($id -replace '^(PS|TS|CS|NU)', '') }
            $get = { param($name) if ($tool.PSObject.Properties[$name] -and $tool.$name) { Expand-PRDTemplate -Template ([string]$tool.$name) -Match $m -Context $context } else { $null } }
            [pscustomobject]@{
                Tool    = [string]$tool.tool
                Kind    = [string]$tool.kind
                Id      = $id
                File    = $file
                DocUrl  = & $get 'docUrl'
                Autofix = & $get 'autofix'
                Hint    = & $get 'hint'
                Line    = $m.Value.Trim()
            }
        }
    }
}
