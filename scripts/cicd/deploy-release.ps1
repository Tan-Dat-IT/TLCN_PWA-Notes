param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$TaskName,
    [Parameter(Mandatory)][string]$Url,
    [Parameter(Mandatory)][string]$Package,
    [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{40}$')][string]$Revision,
    [Parameter(Mandatory)][long]$RunId,
    [Parameter(Mandatory)][int]$RunAttempt,
    [string]$CaFile
)

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path -LiteralPath $Root).Path
$target = [uri]$Url
if (!$target.IsAbsoluteUri -or $target.AbsoluteUri -ne ($target.GetLeftPart([UriPartial]::Authority) + '/') -or
    $target.UserInfo -or ($target.Scheme -ne 'https' -and !($target.IsLoopback -and $target.Scheme -eq 'http'))) {
    throw 'Use an HTTPS origin, or a loopback HTTP origin for local checks.'
}
$envFile = Join-Path $Root 'config/backend.env'
if (!(Test-Path -LiteralPath $envFile -PathType Leaf)) { throw 'Server configuration is missing.' }
$null = Get-ScheduledTask -TaskName $TaskName
$node = (Get-Command node.exe).Source
$npm = (Get-Command npm.cmd).Source
$activeFile = Join-Path $Root 'active.txt'
$history = New-Item -ItemType Directory -Path (Join-Path $Root 'history') -Force
$logs = New-Item -ItemType Directory -Path (Join-Path $Root 'logs') -Force
$releaseId = [guid]::NewGuid().ToString('N')
$candidate = Join-Path $Root "releases/$releaseId"
$marker = Join-Path $candidate 'frontend/dist/release.json'
$mutex = [IO.File]::Open((Join-Path $Root 'deploy.lock'), 'OpenOrCreate', 'ReadWrite', 'None')

function Set-ActiveRelease([string]$Id) {
    $next = Join-Path $Root ("active-$releaseId.tmp")
    Set-Content -LiteralPath $next -Value $Id -Encoding ascii
    if (Test-Path -LiteralPath $activeFile) { [IO.File]::Replace($next, $activeFile, [NullString]::Value) }
    else { [IO.File]::Move($next, $activeFile) }
}

function Stop-App {
    if ((Get-ScheduledTask -TaskName $TaskName).State -eq 'Running') {
        Stop-ScheduledTask -TaskName $TaskName
    }
    for ($attempt = 0; $attempt -lt 15; $attempt++) {
        if ((Get-ScheduledTask -TaskName $TaskName).State -ne 'Running') { break }
        Start-Sleep -Seconds 1
    }
    if ((Get-ScheduledTask -TaskName $TaskName).State -eq 'Running') { throw 'App task did not stop.' }

    # The Task Scheduler may stop the launcher while leaving its Node process alive.
    $processFile = Join-Path $Root 'app-process.json'
    if (!(Test-Path -LiteralPath $processFile)) { return }
    $owned = Get-Content -LiteralPath $processFile -Raw | ConvertFrom-Json
    $running = Get-Process -Id $owned.id -ErrorAction SilentlyContinue
    if ($running -and $running.Path -eq $node -and [string]$running.StartTime.ToUniversalTime().Ticks -eq $owned.startTicks) {
        Stop-Process -InputObject $running
        if (!$running.WaitForExit(10000)) { throw 'App process did not stop.' }
    }
}

function Confirm-Release([string]$MarkerFile) {
    for ($attempt = 0; $attempt -lt 15; $attempt++) {
        $probe = & $node (Join-Path $PSScriptRoot 'verify-release.mjs') $target.AbsoluteUri $MarkerFile
        if ($LASTEXITCODE -eq 0) { return ($probe | ConvertFrom-Json) }
        Start-Sleep -Seconds 2
    }
    throw "App readiness check failed. $probe"
}

$previousCa = $env:NODE_EXTRA_CA_CERTS
$previous = ''
$switched = $false
$phase = 'verify package'
$receipt = [ordered]@{
    startedAtUtc = [DateTime]::UtcNow.ToString('o')
    url = $target.AbsoluteUri
    revision = $Revision
    runId = $RunId
    runAttempt = $RunAttempt
    result = 'failure'
}
try {
    if ($CaFile) { $env:NODE_EXTRA_CA_CERTS = (Resolve-Path -LiteralPath $CaFile).Path }
    if (Test-Path -LiteralPath $activeFile) {
        $previous = (Get-Content -LiteralPath $activeFile -Raw).Trim()
        if ($previous -notmatch '^[a-f0-9]{32}$') { throw 'Invalid active release.' }
    }
    $receipt.packageSha256 = (Get-FileHash -LiteralPath $Package -Algorithm SHA256).Hash.ToLowerInvariant()
    Expand-Archive -LiteralPath $Package -DestinationPath $candidate
    $manifest = Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json
    if ($manifest.revision -ne $Revision -or $manifest.runId -ne $RunId -or $manifest.runAttempt -ne $RunAttempt) {
        throw 'Package does not match the selected workflow run.'
    }

    $backend = Join-Path $candidate 'backend'
    Push-Location -LiteralPath $backend
    try {
        $phase = 'install production dependencies'
        & $npm ci --omit=dev --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) { throw 'npm ci failed.' }
        $phase = 'migrate SQL Server'
        $migration = Start-Process -FilePath $node `
            -ArgumentList @("--env-file=""$envFile""", 'src/migrate.js') -WorkingDirectory $backend -WindowStyle Hidden -Wait -PassThru `
            -RedirectStandardOutput (Join-Path $logs.FullName "$releaseId.migrate.log") `
            -RedirectStandardError (Join-Path $logs.FullName "$releaseId.migrate-error.log")
        if ($migration.ExitCode -ne 0) { throw 'Migration failed. Check the local migration log.' }
        $receipt.migrations = @(Get-ChildItem -LiteralPath (Join-Path $backend 'migrations') -File -Filter '*.sql').Count
        Write-Output "SQL migration succeeded ($($receipt.migrations) files)."
    }
    finally { Pop-Location }

    $phase = 'activate app'
    Stop-App
    $switched = $true
    Set-ActiveRelease $releaseId
    Start-ScheduledTask -TaskName $TaskName
    $phase = 'verify deployed URL'
    $receipt.httpChecks = @(Confirm-Release $marker)
    $receipt.result = 'success'
    Write-Output "Deployment verified for run $RunId attempt $RunAttempt."
}
catch {
    $receipt.failedPhase = $phase
    if ($switched) {
        try {
            Stop-App
            if ($previous) {
                Set-ActiveRelease $previous
                Start-ScheduledTask -TaskName $TaskName
                $null = Confirm-Release (Join-Path $Root "releases/$previous/frontend/dist/release.json")
                $receipt.rollback = 'previous release verified'
            }
            else {
                if (Test-Path -LiteralPath $activeFile) { Remove-Item -LiteralPath $activeFile }
                $receipt.rollback = 'first deployment stopped'
            }
        }
        catch { $receipt.rollback = 'operator action required' }
    }
    throw "Deployment failed during $phase. See the receipt and server logs."
}
finally {
    try {
        $receipt.finishedAtUtc = [DateTime]::UtcNow.ToString('o')
        $receipt | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $history.FullName "$RunId-$RunAttempt-$releaseId.json") -Encoding UTF8
    }
    finally {
        $env:NODE_EXTRA_CA_CERTS = $previousCa
        $mutex.Dispose()
    }
}
