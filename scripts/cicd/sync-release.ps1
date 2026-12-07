param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$TaskName,
    [Parameter(Mandatory)][string]$Url,
    [ValidatePattern('^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')][string]$Repository = 'Tan-Dat-IT/TLCN_PWA-Notes',
    [string]$Branch = 'main',
    [long]$RunId = 0,
    [string]$CaFile
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$rootPath = (Resolve-Path -LiteralPath $Root).Path
$api = "https://api.github.com/repos/$Repository"
$token = $env:PWA_GITHUB_TOKEN
if (!$token) {
    $env:GIT_TERMINAL_PROMPT = '0'
    $env:GCM_INTERACTIVE = 'Never'
    $credential = "protocol=https`nhost=github.com`npath=$Repository.git`n`n" | git credential fill 2>$null
    $token = ($credential -like 'password=*' | Select-Object -First 1) -replace '^password=', ''
}
if (!$token) { throw 'Configure an Actions read and Deployments write credential on the Windows host.' }
$headers = @{
    Authorization = "Bearer $token"
    Accept = 'application/vnd.github+json'
}

function Invoke-GitHub([string]$Path, $Payload) {
    $request = @{ Uri = $api + $Path; Headers = $headers; TimeoutSec = 30 }
    if ($null -ne $Payload) {
        $request.Method = 'Post'
        $request.ContentType = 'application/json'
        $request.Body = $Payload | ConvertTo-Json -Depth 5 -Compress
    }
    try { Invoke-RestMethod @request }
    catch { throw "GitHub API $Path failed (HTTP $([int]$_.Exception.Response.StatusCode))." }
}

if ($RunId) {
    $run = Invoke-GitHub "/actions/runs/$RunId"
}
else {
    $branchQuery = [uri]::EscapeDataString($Branch)
    $latest = Invoke-GitHub "/actions/workflows/pwa-notes.yml/runs?branch=$branchQuery&event=push&per_page=1"
    $run = $latest.workflow_runs | Select-Object -First 1
    if (!$run -or $run.status -ne 'completed' -or $run.conclusion -ne 'success') {
        Write-Output 'The latest approved-branch push has no successful CI run yet.'
        return
    }
    $branchTip = Invoke-GitHub "/branches/$branchQuery"
    if ($branchTip.commit.sha -ne $run.head_sha) {
        Write-Output 'The current branch tip is still waiting for verification.'
        return
    }
}
if ($run.path -ne '.github/workflows/pwa-notes.yml' -or $run.head_branch -ne $Branch -or
    $run.head_repository.full_name -ne $Repository -or $run.event -notin @('push', 'workflow_dispatch') -or
    $run.status -ne 'completed' -or $run.conclusion -ne 'success' -or $run.head_sha -notmatch '^[a-f0-9]{40}$') {
    throw 'Only successful runs of the expected workflow and approved branch may be deployed.'
}

$activeFile = Join-Path $rootPath 'active.txt'
if (Test-Path -LiteralPath $activeFile) {
    $active = (Get-Content -LiteralPath $activeFile -Raw).Trim()
    if ($active -notmatch '^[a-f0-9]{32}$') { throw 'Invalid active release.' }
    $previous = Get-Content -LiteralPath (Join-Path $rootPath "releases/$active/frontend/dist/release.json") -Raw | ConvertFrom-Json
    if ($previous.runId -eq $run.id -and $previous.runAttempt -eq $run.run_attempt) {
        Write-Output "Run $($run.id) attempt $($run.run_attempt) is already active."
        return
    }
}

$artifacts = Invoke-GitHub "/actions/runs/$($run.id)/artifacts?per_page=100"
$artifactName = "pwa-notes-release-$($run.run_attempt)"
$artifact = @($artifacts.artifacts | Where-Object { $_.name -eq $artifactName -and !$_.expired })
if ($artifact.Count -ne 1 -or $artifact[0].digest -notmatch '^sha256:[a-f0-9]{64}$') {
    throw 'Expected one non-expired release artifact with a SHA-256 digest.'
}
$artifact = $artifact[0]

$incoming = New-Item -ItemType Directory -Path (Join-Path $rootPath "incoming/$($run.id)-$($run.run_attempt)-$([guid]::NewGuid().ToString('N'))")
$archive = Join-Path $incoming.FullName 'artifact.zip'
Add-Type -AssemblyName System.Net.Http
$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$client = [Net.Http.HttpClient]::new($handler)
$client.DefaultRequestHeaders.UserAgent.ParseAdd('PWA-Notes-Windows-Deploy/1.0')
$client.DefaultRequestHeaders.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $token)
try {
    $response = $client.GetAsync("$api/actions/artifacts/$($artifact.id)/zip").GetAwaiter().GetResult()
    $location = $response.Headers.Location
    if ([int]$response.StatusCode -ne 302 -or !$location.IsAbsoluteUri -or $location.Scheme -ne 'https') {
        throw 'The artifact download redirect was unavailable.'
    }
    Invoke-WebRequest -Uri $location -UseBasicParsing -OutFile $archive -TimeoutSec 120
}
catch { throw 'GitHub Actions artifact download failed.' }
finally { $client.Dispose() }

$actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
if ("sha256:$actual" -ne $artifact.digest) { throw 'Actions artifact digest mismatch.' }
Write-Output "Actions artifact $($artifact.id), SHA-256 $actual"
Expand-Archive -LiteralPath $archive -DestinationPath $incoming.FullName
$package = Join-Path $incoming.FullName 'pwa-notes.zip'
if (!(Test-Path -LiteralPath $package -PathType Leaf)) { throw 'Release package missing from artifact.' }

$deployment = Invoke-GitHub '/deployments' @{
    ref = $run.head_sha
    environment = 'lan-windows'
    auto_merge = $false
    required_contexts = @()
    description = "PWA Notes, workflow run $($run.id), attempt $($run.run_attempt)"
    transient_environment = $false
    production_environment = $false
}
$statusPath = "/deployments/$($deployment.id)/statuses"
Write-Output "GitHub deployment $($deployment.id)"
$null = Invoke-GitHub $statusPath @{state='in_progress'; log_url=$run.html_url; description='Windows deployment started'}
$previousToken = $env:PWA_GITHUB_TOKEN
try {
    $env:PWA_GITHUB_TOKEN = $null
    & (Join-Path $PSScriptRoot 'deploy-release.ps1') -Root $rootPath -TaskName $TaskName -Url $Url -Package $package `
        -Revision $run.head_sha -RunId $run.id -RunAttempt $run.run_attempt -CaFile $CaFile
}
catch {
    try { $null = Invoke-GitHub $statusPath @{state='failure'; log_url=$run.html_url; description='Windows deployment failed'} }
    catch { Write-Warning 'GitHub deployment status could not be updated. See the local deployment receipt.' }
    throw
}
finally { $env:PWA_GITHUB_TOKEN = $previousToken }
$null = Invoke-GitHub $statusPath @{state='success'; log_url=$run.html_url; description='Windows deployment and URL checks passed'}
