param([string]$Version = 'v1.1.0')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$appDir = Join-Path $root 'app'
$distDir = Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $distDir | Out-Null

Push-Location $appDir
try {
    Write-Output "[1/2] Building sanitized public Android APK ($Version)..."
    flutter build apk --release
    $apkOut = Join-Path $distDir "CodexHub-$Version-android.apk"
    Copy-Item -LiteralPath (Join-Path $appDir 'build\app\outputs\flutter-apk\app-release.apk') -Destination $apkOut -Force
    Write-Output "Public Android APK: $apkOut ($([math]::Round((Get-Item $apkOut).Length / 1MB, 2)) MB)"

    Write-Output "[2/2] Building sanitized public Windows Desktop x64 ($Version)..."
    flutter build windows --release
    $winRel = Join-Path $appDir 'build\windows\x64\runner\Release'
    $zipOut = Join-Path $distDir "CodexHub-$Version-windows-x64.zip"
    if (Test-Path $zipOut) { Remove-Item -LiteralPath $zipOut -Force }
    Compress-Archive -Path "$winRel\*" -DestinationPath $zipOut -Force
    Write-Output "Public Windows ZIP: $zipOut ($([math]::Round((Get-Item $zipOut).Length / 1MB, 2)) MB)"
} finally {
    Pop-Location
}
