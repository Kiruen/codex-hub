$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$secrets = Get-Content -LiteralPath (Join-Path $root '.secrets.json') -Raw | ConvertFrom-Json
$cfg = Get-Content -LiteralPath (Join-Path $root '.local-config.json') -Raw | ConvertFrom-Json
$token = $secrets.token
if (-not $token) { throw 'Missing token in .secrets.json' }
$directUrlsCsv = ($cfg.directUrls -join ',')

Push-Location (Join-Path $root 'app')
try {
    flutter build apk --release `
        "--dart-define=CODEX_DIRECT_URL=$($cfg.bridge126DirectUrl)" `
        "--dart-define=CODEX_DIRECT_URLS=$directUrlsCsv" `
        "--dart-define=CODEX_RELAY_URL=$($cfg.relayWsUrl)" `
        "--dart-define=CODEX_TOKEN=$token"
} finally {
    Pop-Location
}
$apk = Join-Path $root 'app\build\app\outputs\flutter-apk\app-release.apk'
if (Test-Path $apk) {
    $out = Join-Path $root 'codex-mobile-release.apk'
    Copy-Item -LiteralPath $apk -Destination $out -Force
    Write-Output "APK ready: $out ($([math]::Round((Get-Item $out).Length / 1MB, 2)) MB)"
}
