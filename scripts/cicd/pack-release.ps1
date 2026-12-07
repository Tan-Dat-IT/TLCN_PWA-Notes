param(
    [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{40}$')][string]$Revision,
    [Parameter(Mandatory)][ValidateRange(1, [long]::MaxValue)][long]$RunId,
    [Parameter(Mandatory)][ValidateRange(1, [int]::MaxValue)][int]$RunAttempt,
    [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$dist = Join-Path $repo 'frontend/dist'
foreach ($file in 'index.html', 'sw.js', 'manifest.webmanifest') {
    if (!(Test-Path -LiteralPath (Join-Path $dist $file) -PathType Leaf)) {
        throw "The frontend build is missing $file."
    }
}

$output = New-Item -ItemType Directory -Path $OutputDirectory -Force
$zip = Join-Path $output.FullName 'pwa-notes.zip'
$scratchBase = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$scratch = Join-Path $scratchBase ("pwa-notes-package-" + [guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path (Join-Path $scratch 'backend/src'), (Join-Path $scratch 'frontend')
    foreach ($file in 'package.json', 'package-lock.json') {
        Copy-Item -LiteralPath (Join-Path $repo "backend/$file") -Destination (Join-Path $scratch 'backend')
    }
    Get-ChildItem -LiteralPath (Join-Path $repo 'backend/src') -File -Filter '*.js' |
        Where-Object Name -NotLike '*.test.js' |
        Copy-Item -Destination (Join-Path $scratch 'backend/src')
    Copy-Item -LiteralPath (Join-Path $repo 'backend/migrations') -Destination (Join-Path $scratch 'backend') -Recurse
    Copy-Item -LiteralPath $dist -Destination (Join-Path $scratch 'frontend') -Recurse
    @{
        revision = $Revision
        runId = $RunId
        runAttempt = $RunAttempt
        builtAtUtc = [DateTime]::UtcNow.ToString('o')
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $scratch 'frontend/dist/release.json') -Encoding ascii

    Compress-Archive -LiteralPath (Join-Path $scratch 'backend'), (Join-Path $scratch 'frontend') -DestinationPath $zip -Force
    Write-Output "Release $Revision for run $RunId attempt $RunAttempt"
    Write-Output "Release SHA-256 $((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash)"
}
finally {
    if (Test-Path -LiteralPath $scratch) {
        $resolved = (Resolve-Path -LiteralPath $scratch).Path
        if ($resolved -eq $scratch -and $resolved.StartsWith($scratchBase, [StringComparison]::OrdinalIgnoreCase)) {
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }
}
