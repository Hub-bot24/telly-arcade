# telly-update.ps1 - keeps the Samsung TV's Telly up to date, hands-free. Runs every hour from Task Scheduler
# ("Telly updates"). Each run asks for one tiny signed note (manifest.json, under 1 KB). Only when there is a newer
# version, and the TV is on, it fetches just the files that changed, checks every file's SHA-256 against the signed
# list, and installs with update-tv.ps1 (which keeps your personal settings and makes a backup).
# Anything not signed with Telly's key is refused. Log: C:\Users\hugoa\Telly\telly-update.log
param([switch]$Force)
$ErrorActionPreference = 'Stop'
$root = 'C:\Users\hugoa\Telly'
$base = 'https://raw.githubusercontent.com/Hub-bot24/telly-arcade/tv-updates/'
$mod  = 'zqavDvrnknqTiEXBPxJ1+dZly5anJBauAnZAtxxzG/wEOltZ3bQ3pLmQTXeIq+yemoyJUzyjWYXCapT5FM5+W8i+vowFuumPcr4V+PMlgBeITPLhI475ggDeb8Ymt8cmrhLYTKpcsvT2lV7L/mP1xP9qAfWvYicsIk1RYUM8yvdTGWUqBPT6qqqjkGqJxbPPn+1QJ6paSLz9gcqxGLM6VD1cNIA28OGDzmXZhPbSf3XOztwp4GEx5wO4OpA/m8lSeFDo5w1Jb+JZrBg+5DKlO7E5pMJQGMb7CWcq2nIaXi3sPWspi6Lr9yx96/Qivu5g3C69+uY+qKjVeUh59nPirQ=='
$exp  = 'AQAB'
$TvIp = '192.168.0.180'
$log  = Join-Path $root 'telly-update.log'
function Log($m) { $l = (Get-Date -Format 'yyyy-MM-dd HH:mm') + '  ' + $m; Add-Content $log $l; Write-Host $l }
function Sha($p) { (Get-FileHash $p -Algorithm SHA256).Hash.ToLower() }
function ShaBytes([byte[]]$b) { $h = [Security.Cryptography.SHA256]::Create(); (([BitConverter]::ToString($h.ComputeHash($b))) -replace '-', '').ToLower() }
function GetBytes($u) { $w = New-Object Net.WebClient; $w.Headers.Add('User-Agent', 'Telly'); $w.DownloadData($u) }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# keep the log short
if ((Test-Path $log) -and (Get-Item $log).Length -gt 200KB) { Get-Content $log -Tail 400 | Set-Content $log }
# one run at a time
$lock = Join-Path $root '.telly-update.lock'
if ((Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 50) { exit 0 }
Set-Content $lock (Get-Date)
try {
  $mb = GetBytes ($base + 'manifest.json')
  $m = [Text.Encoding]::UTF8.GetString($mb) | ConvertFrom-Json
  $signed = "telly1|$($m.v)|$($m.code)|$($m.cubeSha)|$($m.tvSha)|$($m.apkSha)|$($m.ps1Sha)"
  $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
  $kp = New-Object Security.Cryptography.RSAParameters
  $kp.Modulus = [Convert]::FromBase64String($mod); $kp.Exponent = [Convert]::FromBase64String($exp)
  $rsa.ImportParameters($kp)
  if (-not $rsa.VerifyData([Text.Encoding]::UTF8.GetBytes($signed), 'SHA256', [Convert]::FromBase64String($m.sig))) { throw 'manifest signature is wrong - ignoring it' }
  # the version names a temp folder: only ever a build stamp (2026.12.03-0412)
  if ([string]$m.v -notmatch '^\d{4}\.\d{2}\.\d{2}-\d{4}$') { throw 'manifest version looks wrong - ignoring it' }
  # never step back: an old signed note served again must not bring back an older script or version
  $seenFile = Join-Path $root '.telly-seen'
  $seen = if (Test-Path $seenFile) { (Get-Content $seenFile -Raw).Trim() } else { '' }
  if ($seen -and [string]::CompareOrdinal($m.v, $seen) -lt 0) { throw "older update note ($($m.v)) than one already seen ($seen) - ignoring it" }
  if ($m.v -ne $seen) { Set-Content $seenFile $m.v }

  # this script updates itself first (signed like everything else)
  $me = $MyInvocation.MyCommand.Path
  if ($m.ps1Sha -and (Sha $me) -ne $m.ps1Sha) {
    $b = GetBytes ($base + 'pc/telly-update.ps1')
    if ((ShaBytes $b) -eq $m.ps1Sha) {
      [IO.File]::WriteAllBytes($me, $b); Log 'updated telly-update.ps1 itself'; Remove-Item $lock -ErrorAction SilentlyContinue
      if ($Force) { & powershell -NoProfile -ExecutionPolicy Bypass -File $me -Force } else { & powershell -NoProfile -ExecutionPolicy Bypass -File $me }
      exit 0
    }
  }

  $verFile = Join-Path $root '.telly-version'
  $have = if (Test-Path $verFile) { (Get-Content $verFile -Raw).Trim() } else { '' }
  if (-not $Force -and $have -and [string]::CompareOrdinal($m.v, $have) -le 0) { exit 0 }

  # the TV must be on (Samsung developer port); otherwise try again next hour
  $tc = New-Object Net.Sockets.TcpClient
  $ok = $false; try { $ar = $tc.BeginConnect($TvIp, 26101, $null, $null); $ok = $ar.AsyncWaitHandle.WaitOne(2000) -and $tc.Connected } catch { }; $tc.Close()
  if (-not $ok) { if (-not (Test-Path (Join-Path $root '.telly-waiting'))) { Log "version $($m.v) is ready; waiting for the TV to be on" ; Set-Content (Join-Path $root '.telly-waiting') $m.v }; exit 0 }

  $lb = GetBytes ($base + 'tv/' + $m.tvSha + '.json')
  if ((ShaBytes $lb) -ne $m.tvSha) { throw 'file list changed in transit' }
  $list = [Text.Encoding]::UTF8.GetString($lb) | ConvertFrom-Json
  $stage = Join-Path $env:TEMP ('telly-stage-' + $m.v)
  if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
  $got = 0; $kept = 0
  foreach ($prop in $list.PSObject.Properties) {
    $rel = $prop.Name; $want = $prop.Value
    # plain relative names only: no '..', no drive or stream (':'), no leading slash, no backslashes
    if ($rel -match '\.\.' -or $rel -match '[:\\]' -or $rel -match '^/' -or $rel -match '[\x00-\x1f]' -or $rel -eq '') { throw "bad path $rel" }
    if ([string]$want -notmatch '^[0-9a-f]{64}$') { throw "bad hash for $rel" }
    $dst = Join-Path $stage ($rel -replace '/', '\')
    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
    $cur = Join-Path $root ('app\' + ($rel -replace '/', '\'))
    if ($rel -ne 'js/settings.js' -and (Test-Path $cur) -and (Sha $cur) -eq $want) { Copy-Item $cur $dst; $kept++ }
    else {
      $b = GetBytes ($base + 'blobs/' + $want)
      if ((ShaBytes $b) -ne $want) { throw "file changed in transit: $rel" }
      [IO.File]::WriteAllBytes($dst, $b); $got++
    }
  }
  Log "version $($m.v): $got new files, $kept unchanged"
  $zip = Join-Path $env:TEMP ('telly-' + $m.v + '.zip')
  if (Test-Path $zip) { Remove-Item $zip -Force }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip)
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'update-tv.ps1') -Zip $zip *>> $log
  if ($LASTEXITCODE -ne 0) { throw 'update-tv.ps1 failed (see above)' }
  Set-Content $verFile $m.v
  Remove-Item (Join-Path $root '.telly-waiting') -ErrorAction SilentlyContinue
  # keep only the 3 newest backups
  Get-ChildItem $root -Directory | Where-Object { $_.Name -match '^app-old-(\d+)$' } | Sort-Object { [int]($_.Name -replace 'app-old-', '') } -Descending | Select-Object -Skip 3 | Remove-Item -Recurse -Force
  Log "Samsung TV updated to $($m.v)"
} catch { Log ('update skipped: ' + $_.Exception.Message) }
finally {
  # a half-finished try never leaves its files behind (they are rebuilt from scratch next time)
  if ($stage -and (Test-Path $stage)) { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }
  if ($zip -and (Test-Path $zip)) { Remove-Item $zip -Force -ErrorAction SilentlyContinue }
  Remove-Item $lock -ErrorAction SilentlyContinue
}
