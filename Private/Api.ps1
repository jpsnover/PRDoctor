Set-StrictMode -Version Latest

$script:PRDToken = $null
$script:PRDRateLimit = @{}

function Get-PRDToken {
    <#
    .SYNOPSIS
    Returns the GitHub token from `gh auth token`. Fails fast when gh is missing or logged out.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([switch]$Force)

    if ($script:PRDToken -and -not $Force) { return $script:PRDToken }
    if ($env:PRDOCTOR_TOKEN) {
        $script:PRDToken = $env:PRDOCTOR_TOKEN
        return $script:PRDToken
    }
    $gh = Get-Command -Name gh -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $gh) {
        throw [System.Management.Automation.CommandNotFoundException]::new(
            "PRDoctor needs the GitHub CLI ('gh') on PATH. Install it from https://cli.github.com and run 'gh auth login'.")
    }
    $token = & $gh.Source auth token 2>$null
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($token)) {
        throw [System.Security.Authentication.AuthenticationException]::new(
            "The GitHub CLI is not authenticated. Run 'gh auth login' (scopes: repo, workflow) and retry.")
    }
    $script:PRDToken = ([string]$token).Trim()
    return $script:PRDToken
}

function Get-PRDHeaderValue {
    [CmdletBinding()]
    [OutputType([string])]
    param($Headers, [string]$Name)
    if ($null -eq $Headers) { return $null }
    foreach ($key in $Headers.Keys) {
        if ($key -ieq $Name) { return [string](@($Headers[$key])[0]) }
    }
    return $null
}

function Wait-PRDRateLimit {
    <#
    .SYNOPSIS
    Reads the rate-limit headers of a response and sleeps when the remaining budget is nearly spent.
    #>
    [CmdletBinding()]
    param($Headers, [int]$Reserve = 25)

    $remaining = Get-PRDHeaderValue -Headers $Headers -Name 'X-RateLimit-Remaining'
    if ($null -eq $remaining) { return }
    $resource = Get-PRDHeaderValue -Headers $Headers -Name 'X-RateLimit-Resource'
    if (-not $resource) { $resource = 'core' }
    $reset = Get-PRDHeaderValue -Headers $Headers -Name 'X-RateLimit-Reset'
    $script:PRDRateLimit[$resource] = [pscustomobject]@{ Remaining = [int]$remaining; Reset = $reset }
    if ([int]$remaining -le $Reserve -and $reset) {
        $until = [DateTimeOffset]::FromUnixTimeSeconds([long]$reset)
        $wait = [int][Math]::Ceiling(($until - [DateTimeOffset]::UtcNow).TotalSeconds) + 2
        if ($wait -gt 0) {
            Write-Warning "GitHub '$resource' rate limit nearly spent ($remaining left). Waiting $wait s for the reset."
            Start-Sleep -Seconds ([Math]::Min($wait, 3700))
        }
    }
}

function Invoke-PRDApi {
    <#
    .SYNOPSIS
    Calls the GitHub REST API with rate-limit back-off and retries. Returns parsed JSON, or text with -Raw.
    .PARAMETER AllowStatus
    HTTP status codes that return $null instead of throwing (for example 404 or 410 for expired logs).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$Method = 'GET',
        $Body,
        [string]$Accept = 'application/vnd.github+json',
        [switch]$Raw,
        [int[]]$AllowStatus = @(),
        [int]$MaxRetry = 4
    )

    $uri = if ($Path -match '^https?://') { $Path } else { 'https://api.github.com/' + $Path.TrimStart('/') }
    $headers = @{
        Authorization          = "Bearer $(Get-PRDToken)"
        Accept                 = $Accept
        'X-GitHub-Api-Version' = '2022-11-28'
        'User-Agent'           = 'PRDoctor'
    }
    $params = @{
        Uri                = $uri
        Method             = $Method
        Headers            = $headers
        SkipHttpErrorCheck = $true
        ErrorAction        = 'Stop'
        TimeoutSec         = 120
    }
    if ($null -ne $Body) {
        $params.Body = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 20 -Compress }
        $params.ContentType = 'application/json'
    }

    for ($attempt = 1; ; $attempt++) {
        $response = $null
        try {
            $response = Invoke-WebRequest @params
        }
        catch {
            if ($attempt -ge $MaxRetry) { throw }
            Start-Sleep -Seconds ([Math]::Pow(2, $attempt))
            continue
        }
        $status = [int]$response.StatusCode
        Wait-PRDRateLimit -Headers $response.Headers

        if ($status -ge 200 -and $status -lt 300) {
            $content = $response.Content
            if ($content -is [byte[]]) { $content = [System.Text.Encoding]::UTF8.GetString($content) }
            if ($Raw) { return [string]$content }
            if ([string]::IsNullOrWhiteSpace($content)) { return $null }
            return ($content | ConvertFrom-Json -Depth 64)
        }
        if ($status -in $AllowStatus) { return $null }

        $retryAfter = Get-PRDHeaderValue -Headers $response.Headers -Name 'Retry-After'
        $remaining = Get-PRDHeaderValue -Headers $response.Headers -Name 'X-RateLimit-Remaining'
        $isLimit = ($status -eq 429) -or ($status -eq 403 -and ($retryAfter -or $remaining -eq '0'))
        if (($isLimit -or $status -ge 500) -and $attempt -lt $MaxRetry) {
            $delay = if ($retryAfter) { [int]$retryAfter + 1 } elseif ($isLimit) { 60 } else { [Math]::Pow(2, $attempt) }
            Write-Verbose "GitHub returned $status for $uri. Retry $attempt in $delay s."
            Start-Sleep -Seconds $delay
            continue
        }
        $text = $response.Content
        if ($text -is [byte[]]) { $text = [System.Text.Encoding]::UTF8.GetString($text) }
        $message = "GitHub API $Method $uri failed with HTTP $status. $(([string]$text) -replace '\s+', ' ')"
        if ($message.Length -gt 600) { $message = $message.Substring(0, 600) }
        $exception = [System.Net.Http.HttpRequestException]::new($message)
        $exception.Data['StatusCode'] = $status
        throw $exception
    }
}

function Invoke-PRDApiPaged {
    <#
    .SYNOPSIS
    Follows page= pagination for a REST list endpoint. -Property names the array inside an envelope object.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$Property,
        [int]$PerPage = 100,
        [int]$MaxPages = 10,
        [int[]]$AllowStatus = @()
    )
    $separator = if ($Path.Contains('?')) { '&' } else { '?' }
    for ($page = 1; $page -le $MaxPages; $page++) {
        $result = Invoke-PRDApi -Path "$Path${separator}per_page=$PerPage&page=$page" -AllowStatus $AllowStatus
        if ($null -eq $result) { break }
        $items = @(if ($Property) { $result.$Property } else { $result })
        foreach ($item in $items) { $item }
        if ($items.Count -lt $PerPage) { break }
    }
}

function Invoke-PRDGraphQL {
    <#
    .SYNOPSIS
    Runs one GraphQL query and returns its data node. Throws when the response carries errors and no data.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Query,
        [hashtable]$Variables = @{},
        [int]$MaxRetry = 3
    )
    $result = Invoke-PRDApi -Path 'graphql' -Method 'POST' -Body @{ query = $Query; variables = $Variables } -MaxRetry $MaxRetry
    $errors = @(if ($result.PSObject.Properties['errors']) { $result.errors })
    $hasData = $result.PSObject.Properties['data'] -and $null -ne $result.data
    if ($errors.Count -gt 0 -and -not $hasData) {
        throw [System.InvalidOperationException]::new("GraphQL query failed: $(($errors | ForEach-Object { $_.message }) -join '; ')")
    }
    foreach ($e in $errors) { Write-Verbose "GraphQL partial error: $($e.message)" }
    return $result.data
}

function Split-PRDRepo {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Repo)
    if ($Repo -notmatch '^(?<owner>[A-Za-z0-9_.-]+)/(?<name>[A-Za-z0-9_.-]+)$') {
        throw [System.ArgumentException]::new("Repo '$Repo' is not in owner/name form.")
    }
    [pscustomobject]@{ Owner = $Matches.owner; Name = $Matches.name }
}
