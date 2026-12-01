# Installs (or updates) Telly on the Fire TV Cube from this PC.
# Usage:  powershell -ExecutionPolicy Bypass -File install-telly.ps1 -CubeIp 192.168.0.xx [-Apk telly-firetv.apk]
param([Parameter(Mandatory=$true)][string]$CubeIp, [string]$Apk = "$PSScriptRoot\telly-firetv.apk")
$ErrorActionPreference = 'Stop'
$pt = Join-Path $PSScriptRoot 'platform-tools'
$adb = Join-Path $pt 'adb.exe'
if (-not (Test-Path $adb)) {
  Write-Host 'Getting adb (Android platform-tools) from Google...'
  $zip = Join-Path $env:TEMP 'platform-tools.zip'
  Invoke-WebRequest 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile $zip
  Expand-Archive $zip -DestinationPath $PSScriptRoot -Force
}
& $adb connect "${CubeIp}:5555"
Write-Host 'If the TV shows "Allow USB debugging?", tick "Always allow from this computer" and press Allow.'
$ok = $false
for ($i = 0; $i -lt 30; $i++) { $s = & $adb -s "${CubeIp}:5555" get-state 2>$null; if ($s -eq 'device') { $ok = $true; break }; Start-Sleep 2 }
if (-not $ok) { throw 'The Cube did not accept the connection. Check ADB debugging is on and press Allow on the TV.' }
& $adb -s "${CubeIp}:5555" install -r $Apk
& $adb -s "${CubeIp}:5555" shell am start -n com.telly.ambient/.MainActivity
Write-Host 'Telly is installed and open on the Cube.'
