$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

Write-Host "=== [1/3] Running Bridge Unit & Integration Tests (node --test) ===" -ForegroundColor Cyan
node --test "$root\bridge\test\bridge.test.mjs"

Write-Host "`n=== [2/3] Running Flutter Unit Tests (flutter test) ===" -ForegroundColor Cyan
Push-Location "$root\app"
try {
    flutter test test/codex_client_test.dart
    Write-Host "`n=== [3/3] Running Flutter Static Analysis (flutter analyze) ===" -ForegroundColor Cyan
    flutter analyze --no-fatal-warnings
} finally {
    Pop-Location
}

Write-Host "`nALL TESTS PASSED!" -ForegroundColor Green
