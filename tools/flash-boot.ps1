param(
  [Parameter(Mandatory=$true)][string]$Image,
  [string]$HttpRoot = '',
  [int]$HttpPort = 8000,
  [string]$HostIP = '10.0.0.2',
  [string]$Password = $env:JP_PASSWORD
)
$ErrorActionPreference = 'Stop'
if (-not $HttpRoot) { $HttpRoot = Split-Path -Parent $PSScriptRoot }
if (-not $Password) { throw 'Set JP_PASSWORD or pass -Password' }
$RndisHostIp = '10.0.0.1'
$rootFull = [System.IO.Path]::GetFullPath($HttpRoot)
$rootPrefix = $rootFull
if (-not $rootPrefix.EndsWith([System.IO.Path]::DirectorySeparatorChar)) { $rootPrefix += [System.IO.Path]::DirectorySeparatorChar }
if ([System.IO.Path]::IsPathRooted($Image)) {
  $imgPath = [System.IO.Path]::GetFullPath($Image)
} else {
  $imgPath = [System.IO.Path]::GetFullPath((Join-Path $rootFull $Image))
}
if (-not (Test-Path -LiteralPath $imgPath -PathType Leaf)) { throw "Missing image: $imgPath" }
if (-not $imgPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
  $copy = Join-Path $rootFull ([System.IO.Path]::GetFileName($imgPath))
  Copy-Item -LiteralPath $imgPath -Destination $copy -Force
  $imgPath = $copy
}
if (-not $imgPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
  throw "Image must live under HttpRoot ($rootFull): $imgPath"
}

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
  $req.ReadWriteTimeout = 60000
  $resp = $req.GetResponse()
  try {
    if ([int]$resp.StatusCode -ne 200) { throw "HTTP $([int]$resp.StatusCode) for $uri" }
    $in = $resp.GetResponseStream()
    $out = [System.IO.File]::Create($outFile)
    try { $in.CopyTo($out) } finally { $out.Dispose() }
  } finally { $resp.Close() }
}

function Quote-Arg([string]$a) {
  if ($a -match '[\s"]') { return '"' + ($a -replace '"','\"') + '"' }
  return $a
}

$rel = $imgPath.Substring($rootFull.TrimEnd('\','/').Length).TrimStart('\','/').Replace('\','/')
$baseUrl = "http://${RndisHostIp}:$HttpPort"
$url = "$baseUrl/$rel"
$httpProc = $null
$tmpDownload = $null
try {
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

  $localHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $imgPath).Hash.ToLower()
  $tmpDownload = [System.IO.Path]::GetTempFileName()
  Get-HttpFile $url $tmpDownload
  $servedSize = (Get-Item -LiteralPath $tmpDownload).Length
  $servedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $tmpDownload).Hash.ToLower()
  if ($servedHash -ne $localHash -or $servedSize -ne (Get-Item -LiteralPath $imgPath).Length) {
    throw "HTTP server did not serve the expected image: $url"
  }
  Write-Host "HTTP server OK: $url size=$servedSize sha256=$localHash"
  Remove-Item -LiteralPath $tmpDownload -Force -ErrorAction SilentlyContinue
  $tmpDownload = $null

  $wslRoot = '/mnt/' + $rootFull.Substring(0,1).ToLower() + $rootFull.Substring(2).Replace('\','/')
  $wslScript = "$wslRoot/tools/flash-boot.sh"
  & wsl.exe -d jackpot2lte -- env "JP_PASSWORD=$Password" bash $wslScript $rel $HostIP $HttpPort
  if ($LASTEXITCODE -ne 0) { throw "flash-boot.sh failed (exit $LASTEXITCODE)" }
} finally {
  if ($tmpDownload) { Remove-Item -LiteralPath $tmpDownload -Force -ErrorAction SilentlyContinue }
  if ($httpProc) {
    try {
      if (-not $httpProc.HasExited) {
        Stop-Process -Id $httpProc.Id -Force -ErrorAction SilentlyContinue
        try { $httpProc.WaitForExit(5000) | Out-Null } catch {}
      }
    } catch {}
  }
}
