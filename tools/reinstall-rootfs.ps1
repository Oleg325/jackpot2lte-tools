param(
  [string]$Tar = '',
  [string]$HttpRoot = '',
  [int]$HttpPort = 8000,
  [string]$Port = 'COM16',
  [int]$Baud = 115200,
  [string]$Password = $env:JP_PASSWORD,
  [int]$TimeoutSec = 120
)
$ErrorActionPreference = 'Stop'
if (-not $HttpRoot) { $HttpRoot = Split-Path -Parent $PSScriptRoot }
if (-not $Tar) { $Tar = Join-Path $HttpRoot 'rootfs-jackpot2lte.tar.gz' }
if (-not $Password) { throw 'Set JP_PASSWORD or pass -Password' }
$RndisHostIp = '10.0.0.1'
$PhoneSshIp = '10.0.0.2'

$rootFull = [System.IO.Path]::GetFullPath($HttpRoot)
$rootPrefix = $rootFull
if (-not $rootPrefix.EndsWith([System.IO.Path]::DirectorySeparatorChar)) { $rootPrefix += [System.IO.Path]::DirectorySeparatorChar }
$tarFull = [System.IO.Path]::GetFullPath($Tar)
if (-not $tarFull.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
  throw "Tar must live under HttpRoot ($rootFull)"
}
if (-not (Test-Path -LiteralPath $tarFull -PathType Leaf)) { throw "Missing tar: $tarFull" }
$rel = $tarFull.Substring($rootFull.TrimEnd('\','/').Length).TrimStart('\','/').Replace('\','/')
$expected = (Get-FileHash -Algorithm SHA256 -LiteralPath $tarFull).Hash.ToLower()
$expectedSize = (Get-Item -LiteralPath $tarFull).Length
$baseUrl = "http://${RndisHostIp}:$HttpPort"
$url = "$baseUrl/$rel"
Write-Host "tar : $tarFull"
Write-Host "sha : $expected"
Write-Host "url : $url"

function Test-Tcp([string]$HostName, [int]$PortNum, [int]$Ms = 1000) {
  $c = New-Object System.Net.Sockets.TcpClient
  try {
    $iar = $c.BeginConnect($HostName, $PortNum, $null, $null)
    if ($iar.AsyncWaitHandle.WaitOne($Ms)) { $c.EndConnect($iar); return $true }
    return $false
  } catch { return $false } finally { try { $c.Close() } catch {} }
}

function Test-JpHttpHealth([string]$baseUrl) {
  try {
    $req = [System.Net.HttpWebRequest]::Create("$baseUrl/__health")
    $req.Proxy = $null
    $req.Timeout = 2000
    $req.ReadWriteTimeout = 2000
    $resp = $req.GetResponse()
    try {
      if ([int]$resp.StatusCode -ne 200) { return $false }
      $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [System.Text.Encoding]::ASCII)
      return ($sr.ReadToEnd().Trim() -eq 'jackpot2lte-jp-httpd/1.0')
    } finally { $resp.Close() }
  } catch { return $false }
}

function Get-HttpFile([string]$uri, [string]$outFile) {
  $req = [System.Net.HttpWebRequest]::Create($uri)
  $req.Proxy = $null
  $req.Timeout = 10000
  $req.ReadWriteTimeout = 120000
  $resp = $req.GetResponse()
  try {
    if ([int]$resp.StatusCode -ne 200) { throw "HTTP $([int]$resp.StatusCode) for $uri" }
    $in = $resp.GetResponseStream()
    $out = [System.IO.File]::Create($outFile)
    try { $in.CopyTo($out) } finally { $out.Dispose() }
  } finally { $resp.Close() }
}

function Open-Port {
  $p = New-Object System.IO.Ports.SerialPort $Port,$Baud,None,8,one
  $p.ReadTimeout = 100
  $p.WriteTimeout = 3000
  $p.DtrEnable = $true
  $p.RtsEnable = $true
  $p.Open()
  Start-Sleep -Milliseconds 250
  $p.DiscardInBuffer()
  return $p
}
function Read-For($p, [int]$ms) {
  $all = ''
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $ms) {
    try { $all += $p.ReadExisting() } catch {}
    Start-Sleep -Milliseconds 40
  }
  return ($all -replace "`0",'')
}
function Wait-For($p, [string]$pat, [int]$ms) {
  $all = ''
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $ms) {
    try { $all += $p.ReadExisting() } catch {}
    if ($all -match $pat) { break }
    Start-Sleep -Milliseconds 50
  }
  return ($all -replace "`0",'')
}
function Send-Wait($p, [string]$cmd, [int]$ms) {
  $rand = Get-Random -Minimum 100000 -Maximum 999999999
  $marker = "__DONE_${rand}__"
  try { $p.DiscardInBuffer() } catch {}
  $line = "$cmd; echo __DONE_`"$rand`"__"
  $p.Write($line + "`r")
  $out = Wait-For $p ([regex]::Escape($marker)) $ms
  if ($out -notmatch [regex]::Escape($marker)) { throw "timeout waiting for command completion (marker $marker): $cmd" }
  return ($out -replace "`r",'')
}

function Quote-Arg([string]$a) {
  if ($a -match '[\s"]') { return '"' + ($a -replace '"','\"') + '"' }
  return $a
}

function Get-Mode($p) {
  # Recovery initramfs: p25 is mounted at /newroot (ext4) while / is not p25 and
  # /etc/alpine-release is absent. Normal rootfs: p25 is mounted at / (ext4) and
  # /etc/alpine-release exists. Do not rely on the mere existence of /newroot.
  $cmd = 'if grep -q "^/dev/mmcblk0p25 /newroot ext4 " /proc/mounts 2>/dev/null && ! grep -q "^/dev/mmcblk0p25 / ext4 " /proc/mounts 2>/dev/null && [ ! -e /etc/alpine-release ]; then echo MODE_RECOVERY; elif grep -q "^/dev/mmcblk0p25 / ext4 " /proc/mounts 2>/dev/null && [ -e /etc/alpine-release ]; then echo MODE_NORMAL; else echo MODE_UNKNOWN; fi'
  $chk = Send-Wait $p $cmd 3000
  if ($chk -match 'MODE_RECOVERY') { return 'recovery' }
  if ($chk -match 'MODE_NORMAL') { return 'normal' }
  return 'unknown'
}

$httpProc = $null
$tmpHttpFile = $null
$portObj = $null
$wslRoot = '/mnt/' + $rootFull.Substring(0,1).ToLower() + $rootFull.Substring(2).Replace('\','/')
try {
  # HTTP server: bind only to USB RNDIS (10.0.0.1), verify identity and the exact archive.
  if (Test-Tcp $RndisHostIp $HttpPort 800) {
    if (-not (Test-JpHttpHealth $baseUrl)) { throw "Port $HttpPort on $RndisHostIp is in use by another service" }
  } else {
    $httpd = Join-Path $PSScriptRoot 'jp-httpd.ps1'
    Write-Host "starting HTTP server on ${RndisHostIp}:$HttpPort (USB RNDIS only)"
    $httpArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$httpd,'-Root',$HttpRoot,'-AllowedFiles',$rel,'-Port',"$HttpPort",'-BindAddress',$RndisHostIp) | ForEach-Object { Quote-Arg $_ }
    $httpProc = Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -PassThru -ArgumentList ($httpArgs -join ' ')
    $deadline = (Get-Date).AddSeconds(10)
    $ready = $false
    while ((Get-Date) -lt $deadline) {
      if (Test-JpHttpHealth $baseUrl) { $ready = $true; break }
      if ($httpProc.HasExited) { break }
      Start-Sleep -Milliseconds 200
    }
    if (-not $ready) { throw "jp-httpd failed to start on ${RndisHostIp}:$HttpPort" }
  }
  $tmpHttpFile = [System.IO.Path]::GetTempFileName()
  Get-HttpFile $url $tmpHttpFile
  $servedSize = (Get-Item -LiteralPath $tmpHttpFile).Length
  $servedSha = (Get-FileHash -Algorithm SHA256 -LiteralPath $tmpHttpFile).Hash.ToLower()
  if ($servedSize -ne $expectedSize -or $servedSha -ne $expected) {
    throw "HTTP check failed: server at $url did not return the expected archive (size $servedSize, sha256 $servedSha)"
  }
  Write-Host "http: jp-httpd OK, archive verified ($servedSize bytes, sha256 $servedSha)"
  Remove-Item -LiteralPath $tmpHttpFile -Force -ErrorAction SilentlyContinue
  $tmpHttpFile = $null

  # free COM port from any serial bridge
  Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.CommandLine -match 'jp-serial-server' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 400

  # 1) normal rootfs: login on serial getty and run 'reinstall'
  Write-Host "[1/6] triggering reinstall from serial console"
  try {
    $portObj = Open-Port
    $o = ''
    for ($i = 0; $i -lt 4 -and $o -notmatch 'login:'; $i++) {
      $portObj.Write("`r")
      $o += Wait-For $portObj 'login:' 1500
    }
    if ($o -match 'login:') {
      $portObj.Write("root`r")
      $o = Wait-For $portObj 'Password:' 4000
      if ($o -notmatch 'Password:') { throw 'no password prompt' }
      $portObj.Write("$Password`r")
      $o = Wait-For $portObj '(#|~ #|/ #)' 6000
      Start-Sleep -Milliseconds 300
    }
    $mode = Get-Mode $portObj
    Write-Host "      console mode: $mode"
    if ($mode -eq 'recovery') {
      Write-Host "      already in recovery shell"
    } elseif ($mode -eq 'normal') {
      $portObj.Write("reinstall`r")
      Start-Sleep -Seconds 2
      Write-Host "      reinstall issued; waiting for recovery initramfs"
    } else {
      throw 'unexpected serial console state (no login prompt, no recovery shell)'
    }
  } finally {
    if ($portObj) { try { $portObj.Close() } catch {}; $portObj = $null }
  }

  # 2) wait for recovery shell after reboot (USB re-enumerates)
  Write-Host "[2/6] waiting for initramfs recovery shell"
  $deadline = (Get-Date).AddSeconds($TimeoutSec)
  while ((Get-Date) -lt $deadline) {
    try {
      $portObj = Open-Port
      try {
        $m = Get-Mode $portObj
        if ($m -eq 'recovery') { break }
      } catch {}
      try { $portObj.Close() } catch {}
      $portObj = $null
    } catch {
      if ($portObj) { try { $portObj.Close() } catch {} }
      $portObj = $null
    }
    Start-Sleep -Milliseconds 900
  }
  if (-not $portObj) { throw "recovery shell did not appear within $TimeoutSec s" }
  try {
    # 3) download rootfs tar over USB RNDIS and verify sha
    Write-Host "[3/6] downloading rootfs tar on phone"
    $cmd = 'wget -q -O /tmp/rootfs.tar.gz ' + $url + '; echo WGET_RC=$?; sha256sum /tmp/rootfs.tar.gz'
    $out = Send-Wait $portObj $cmd 120000
    $hex = ''
    if ($out -match '(?m)^([0-9a-f]{64})\s') { $hex = $Matches[1] }
    Write-Host "      wget rc: $(if ($out -match 'WGET_RC=0') {'0'} else {'FAIL'}) sha: $hex"
    if ($out -notmatch 'WGET_RC=0' -or $hex -ne $expected) {
      throw "download failed or sha256 mismatch (expected $expected)"
    }
    # 4) test-read the archive and verify enough free space before any wipe
    Write-Host "[4/6] validating rootfs archive structure and free space on /newroot"
    $archiveCmd = 'RES=0; rm -f /tmp/rootfs.list; if ! tar -tzf /tmp/rootfs.tar.gz > /tmp/rootfs.list 2>/dev/null; then echo ARCHIVE_CHK=unreadable; RES=91; elif [ ! -s /tmp/rootfs.list ]; then echo ARCHIVE_CHK=empty_list; RES=91; elif grep -qE "(^/|(^|/)\.\.(/|$))" /tmp/rootfs.list; then echo ARCHIVE_CHK=unsafe_paths; RES=91; elif ! grep -qE "^(\./)?etc/alpine-release$" /tmp/rootfs.list; then echo ARCHIVE_CHK=missing_alpine_release; RES=91; elif ! grep -qE "^(\./)?sbin/init$" /tmp/rootfs.list; then echo ARCHIVE_CHK=missing_sbin_init; RES=91; else NEED_KB=$(tar -tvzf /tmp/rootfs.tar.gz 2>/dev/null | awk "{s+=\$3} END {printf \"%.0f\", (s+1023)/1024}"); AVAIL_KB=$(df -Pk /newroot 2>/dev/null | awk "NR==2 {print \$4}"); case "$NEED_KB" in ""|*[!0-9]*) echo ARCHIVE_CHK=bad_size; RES=91;; *) case "$AVAIL_KB" in ""|*[!0-9]*) echo ARCHIVE_CHK=bad_avail; RES=91;; *) if [ "$AVAIL_KB" -lt $((NEED_KB + 65536)) ]; then echo ARCHIVE_CHK=no_space need_kb=$NEED_KB avail_kb=$AVAIL_KB; RES=91; else echo ARCHIVE_CHK=ok need_kb=$NEED_KB avail_kb=$AVAIL_KB; fi;; esac;; esac; fi; rm -f /tmp/rootfs.list; echo ARCHIVE_RC=$RES'
    $out = Send-Wait $portObj $archiveCmd 120000
    if ($out -notmatch 'ARCHIVE_RC=0') {
      $chk = ''
      if ($out -match 'ARCHIVE_CHK=([^ \r\n]+)') { $chk = $Matches[1] }
      throw "archive test-read/free-space check failed (check=$chk): $out"
    }
    if ($out -match 'need_kb=(\d+) avail_kb=(\d+)') {
      Write-Host "      archive OK: need=$($Matches[1]) KB avail=$($Matches[2]) KB (with 64 MiB margin)"
    } else {
      Write-Host "      archive OK and enough free space"
    }
    # 5) verify /newroot is the ext4 mount of p25, then wipe and extract
    Write-Host "[5/6] verifying /newroot mount, wiping p25 and extracting rootfs"
    $wipeCmd = 'RES=90; if [ -L /newroot ] || [ ! -d /newroot ]; then echo NEWROOT_CHK=bad_dir; RES=91; elif grep -q "^/dev/mmcblk0p25 / ext4 " /proc/mounts 2>/dev/null; then echo NEWROOT_CHK=normal_root_mounted; RES=91; elif ! grep -q "^/dev/mmcblk0p25 /newroot ext4 " /proc/mounts 2>/dev/null; then echo NEWROOT_CHK=not_p25_ext4_mount; RES=91; elif [ ! -b /dev/mmcblk0p25 ]; then echo NEWROOT_CHK=missing_p25_blockdev; RES=91; else cd /newroot || { echo NEWROOT_CHK=cd_failed; RES=91; }; if [ "$RES" = "90" ]; then rm -rf -- * .[!.]* ..?* 2>/dev/null; RM_RC=$?; if [ "$RM_RC" != "0" ]; then echo NEWROOT_CHK=wipe_failed; RES=92; else tar -xzf /tmp/rootfs.tar.gz -C /newroot; RES=$?; fi; fi; fi; echo TAR_RC=$RES; sync'
    $out = Send-Wait $portObj $wipeCmd 120000
    if ($out -notmatch 'TAR_RC=0') {
      $chk = ''
      if ($out -match 'NEWROOT_CHK=([a-z0-9_]+)') { $chk = $Matches[1] }
      throw "refusing/failed wipe or extraction (check=$chk): $out"
    }
    # 6) reboot to new rootfs
    Write-Host "[6/6] rebooting to new rootfs"
    try { $portObj.Write("sync; /bin/reboot-mode normal`r") } catch {}
    Start-Sleep -Milliseconds 1200
  } finally {
    if ($portObj) { try { $portObj.Close() } catch {}; $portObj = $null }
  }

  # SSH: first wait for the TCP port, then verify password authentication.
  $deadline = (Get-Date).AddSeconds(90)
  $sshUp = $false
  while ((Get-Date) -lt $deadline) {
    if (Test-Tcp $PhoneSshIp 22 800) { $sshUp = $true; break }
    Start-Sleep -Seconds 1
  }
  if (-not $sshUp) { throw "phone did not return with SSH port 22 open within 90 s" }
  Write-Host "      SSH port 22 is open; verifying password authentication"
  $sshCheck = "$wslRoot/tools/ssh-check.sh"
  $authOk = $false
  $lastAuthErr = ''
  $authDeadline = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt $authDeadline) {
    try {
      $authOut = & wsl.exe -d jackpot2lte -- env "JP_PASSWORD=$Password" bash $sshCheck $PhoneSshIp root 2>&1
      if ($LASTEXITCODE -eq 0 -and (($authOut | Out-String) -match 'SSH_AUTH_OK')) { $authOk = $true; break }
      $lastAuthErr = (($authOut | Out-String).Trim())
    } catch { $lastAuthErr = $_.Exception.Message }
    Start-Sleep -Seconds 1
  }
  if (-not $authOk) { throw "SSH port is open but password authentication failed: $lastAuthErr" }
  Write-Host "REINSTALL_OK ssh auth OK root@${PhoneSshIp}:22 (sha256 $expected)"
} finally {
  if ($portObj) { try { $portObj.Close() } catch {} }
  if ($tmpHttpFile) { Remove-Item -LiteralPath $tmpHttpFile -Force -ErrorAction SilentlyContinue }
  if ($httpProc) {
    try {
      if (-not $httpProc.HasExited) {
        Stop-Process -Id $httpProc.Id -Force -ErrorAction SilentlyContinue
        try { $httpProc.WaitForExit(5000) | Out-Null } catch {}
      }
    } catch {}
  }
}
