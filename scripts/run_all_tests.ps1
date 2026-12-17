$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

Write-Host "=== [1/4] Bridge Unit & Live Integration Tests (node --test) ===" -ForegroundColor Cyan
node --test "$root\bridge\test\bridge.test.mjs" "$root\bridge\test\history_lag.test.mjs" "$root\bridge\test\integration.test.mjs"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== [2/4] Relay Unit Tests (python unittest) ===" -ForegroundColor Cyan
python -m unittest "$root\relay\test_relay.py" -v
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "`n=== [3/4] Flutter Unit & Widget Tests (flutter test) ===" -ForegroundColor Cyan
Push-Location "$root\app"
try {
    flutter test
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "`n=== [4/4] Flutter Static Analysis (flutter analyze) ===" -ForegroundColor Cyan
    flutter analyze --no-fatal-warnings
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Pop-Location
}

Write-Host "`nALL 4 TEST SUITES PASSED!" -ForegroundColor Green
