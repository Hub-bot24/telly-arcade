# telly-setup.ps1 - one-time setup for hands-free Telly updates. Run once on the PC:
#  1. puts the self-updating Telly on the Fire TV Cube (192.168.0.88) and gives it your personal settings
#  2. installs telly-update.ps1 and an hourly "Telly updates" task that keeps the Samsung TV up to date
# Never touches the old Fire Stick.
$ErrorActionPreference = 'Stop'
$root = 'C:\Users\hugoa\Telly'
$base = 'https://raw.githubusercontent.com/Hub-bot24/telly-arcade/tv-updates/'
$mod  = 'zqavDvrnknqTiEXBPxJ1+dZly5anJBauAnZAtxxzG/wEOltZ3bQ3pLmQTXeIq+yemoyJUzyjWYXCapT5FM5+W8i+vowFuumPcr4V+PMlgBeITPLhI475ggDeb8Ymt8cmrhLYTKpcsvT2lV7L/mP1xP9qAfWvYicsIk1RYUM8yvdTGWUqBPT6qqqjkGqJxbPPn+1QJ6paSLz9gcqxGLM6VD1cNIA28OGDzmXZhPbSf3XOztwp4GEx5wO4OpA/m8lSeFDo5w1Jb+JZrBg+5DKlO7E5pMJQGMb7CWcq2nIaXi3sPWspi6Lr9yx96/Qivu5g3C69+uY+qKjVeUh59nPirQ=='
$Cube = '192.168.0.88'
function Say($m) { Write-Host "== $m" -ForegroundColor Cyan }
function ShaBytes([byte[]]$b) { $h = [Security.Cryptography.SHA256]::Create(); (([BitConverter]::ToString($h.ComputeHash($b))) -replace '-', '').ToLower() }
function GetBytes($u) { $w = New-Object Net.WebClient; $w.Headers.Add('User-Agent', 'Telly'); $w.DownloadData($u) }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$m = [Text.Encoding]::UTF8.GetString((GetBytes ($base + 'manifest.json'))) | ConvertFrom-Json
$signed = "telly1|$($m.v)|$($m.code)|$($m.cubeSha)|$($m.tvSha)|$($m.apkSha)|$($m.ps1Sha)"
$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
$kp = New-Object Security.Cryptography.RSAParameters
$kp.Modulus = [Convert]::FromBase64String($mod); $kp.Exponent = [Convert]::FromBase64String('AQAB'); $rsa.ImportParameters($kp)
if (-not $rsa.VerifyData([Text.Encoding]::UTF8.GetBytes($signed), 'SHA256', [Convert]::FromBase64String($m.sig))) { throw 'manifest signature is wrong' }
Say "Telly $($m.v) (signed, checked)"

# ---- 1. the Cube
$adb = Get-ChildItem $root -Recurse -Filter adb.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
if (-not $adb) {
  Say 'Getting adb (Android platform-tools) from Google...'
  $z = Join-Path $env:TEMP 'platform-tools.zip'
  Invoke-WebRequest 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile $z -UseBasicParsing
  Expand-Archive $z -DestinationPath $root -Force; $adb = Join-Path $root 'platform-tools\adb.exe'
}
$apkB = GetBytes ($base + $m.apk)
if ((ShaBytes $apkB) -ne $m.apkSha) { throw 'Cube app changed in transit' }
$apk = Join-Path $root 'telly-cube-latest.apk'; [IO.File]::WriteAllBytes($apk, $apkB)
& $adb connect "${Cube}:5555" | Out-Host
Write-Host 'If the TV asks "Allow USB debugging?", tick "Always allow" and press Allow.' -ForegroundColor Yellow
$ok = $false; for ($i = 0; $i -lt 30; $i++) { if ((& $adb -s "${Cube}:5555" get-state 2>$null) -eq 'device') { $ok = $true; break }; Start-Sleep 2 }
if (-not $ok) { throw 'The Cube did not accept the connection: check ADB debugging is on and press Allow on the TV.' }
& $adb -s "${Cube}:5555" install -r $apk | Out-Host
& $adb -s "${Cube}:5555" shell mkdir -p /sdcard/Android/data/com.telly.ambient/files | Out-Null
& $adb -s "${Cube}:5555" push (Join-Path $root 'app\js\settings.js') /sdcard/Android/data/com.telly.ambient/files/settings.js | Out-Host
& $adb -s "${Cube}:5555" shell am force-stop com.telly.ambient | Out-Null
& $adb -s "${Cube}:5555" shell am start -n com.telly.ambient/.MainActivity | Out-Host
Say 'Cube done: Telly now updates itself.'

# ---- 2. the Samsung: hourly hands-free updater
$ub = GetBytes ($base + 'pc/telly-update.ps1')
if ((ShaBytes $ub) -ne $m.ps1Sha) { throw 'telly-update.ps1 changed in transit' }
[IO.File]::WriteAllBytes((Join-Path $root 'telly-update.ps1'), $ub)
$act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$root\telly-update.ps1`""
$trg = New-ScheduledTaskTrigger -Daily -At 12am
$trg.Repetition = (New-ScheduledTaskTrigger -Once -At 12am -RepetitionInterval (New-TimeSpan -Hours 1) -RepetitionDuration (New-TimeSpan -Hours 23 -Minutes 55)).Repetition
$set = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 50)
Register-ScheduledTask -TaskName 'Telly updates' -Action $act -Trigger $trg -Settings $set -Description 'Keeps Telly on the Samsung TV up to date (signed updates only).' -Force | Out-Null
Say 'Samsung: "Telly updates" task set up (checks hourly, installs when the TV is on).'
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'telly-update.ps1')
Say 'All set. From now on updates install themselves.'
