param([Parameter(Mandatory)][string]$Root)

$ErrorActionPreference = 'Stop'
$releaseId = (Get-Content -LiteralPath (Join-Path $Root 'active.txt') -Raw).Trim()
if ($releaseId -notmatch '^[a-f0-9]{32}$') { throw 'Invalid active release.' }

$backend = Join-Path $Root "releases/$releaseId/backend"
$envFile = Join-Path $Root 'config/backend.env'
$logs = New-Item -ItemType Directory -Path (Join-Path $Root 'logs') -Force
$env:NODE_ENV = 'production'
$node = (Get-Command node.exe -ErrorAction Stop).Source
$process = Start-Process -FilePath $node -ArgumentList @("--env-file=""$envFile""", 'src/server.js') `
    -WorkingDirectory $backend -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput (Join-Path $logs.FullName "$releaseId.stdout.log") `
    -RedirectStandardError (Join-Path $logs.FullName "$releaseId.stderr.log")
@{ id = $process.Id; startTicks = [string]$process.StartTime.ToUniversalTime().Ticks } |
    ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Root 'app-process.json') -Encoding ascii
$process.WaitForExit()
exit $process.ExitCode
