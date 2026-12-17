$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$bridgeDir = Join-Path $root 'bridge'
$secrets = Get-Content -LiteralPath (Join-Path $root '.secrets.json') -Raw | ConvertFrom-Json
$cfg = Get-Content -LiteralPath (Join-Path $root '.local-config.json') -Raw | ConvertFrom-Json
$token = $secrets.token

# Ensure ws dependency is present locally
$wsTarget = Join-Path $bridgeDir 'node_modules\ws'
if (-not (Test-Path $wsTarget)) {
    New-Item -ItemType Directory -Force -Path (Join-Path $bridgeDir 'node_modules') | Out-Null
    Copy-Item -Recurse -Force 'C:\Projects\Capable\codex-pocket\node_modules\ws' $wsTarget
}

# Write local bridge .env
$envPath = Join-Path $bridgeDir '.env'
@(
    "ACCESS_TOKEN=$token"
    "BRIDGE_TOKEN=$token"
    "RELAY_URL=$($cfg.relayUrl)"
    "DIRECT_PORT=17880"
    "DIRECT_HOST=0.0.0.0"
    "BRIDGE_ID=$($cfg.localBridgeId)"
    "BRIDGE_NAME=$($cfg.localBridgeName)"
) -join "`n" | Set-Content -LiteralPath $envPath -Encoding Ascii

# Stop existing local bridge if running
Get-CimInstance Win32_Process -Filter "Name = 'node.exe'" |
    Where-Object { $_.CommandLine -like '*codex-mobile\bridge\index.mjs*' -or $_.CommandLine -like '*vibe-hub\bridge\index.mjs*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -EA SilentlyContinue }
Start-Sleep -Milliseconds 300

# Start detached
$logOut = Join-Path $bridgeDir 'local-bridge.log'
$logErr = Join-Path $bridgeDir 'local-bridge.err.log'
$proc = Start-Process -FilePath 'C:\Program Files\nodejs\node.exe' `
    -ArgumentList "--env-file=$envPath", (Join-Path $bridgeDir 'index.mjs') `
    -WorkingDirectory $bridgeDir `
    -WindowStyle Hidden `
    -RedirectStandardOutput $logOut `
    -RedirectStandardError $logErr `
    -PassThru

Start-Sleep -Seconds 2
if ($proc.HasExited) {
    Get-Content $logErr -Tail 30
    throw "Local bridge exited immediately"
}
Write-Output "Local bridge started (PID $($proc.Id))"
curl.exe --noproxy '*' -s http://127.0.0.1:17880/health
Write-Output ""
