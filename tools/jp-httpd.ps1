param(
  [string]$Root = '',
  [string[]]$AllowedFiles = @('rootfs-jackpot2lte.tar.gz'),
  [int]$Port = 8000,
  [string]$BindAddress = '10.0.0.1',
  [string]$Log = ''
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
if (-not $Log) { $Log = Join-Path ([System.IO.Path]::GetTempPath()) 'jp-httpd.log' }
$RootFull = [System.IO.Path]::GetFullPath($Root)
if (-not [System.IO.Directory]::Exists($RootFull)) { throw "HTTP root does not exist: $RootFull" }
$RootPrefix = $RootFull
if (-not $RootPrefix.EndsWith([System.IO.Path]::DirectorySeparatorChar)) { $RootPrefix += [System.IO.Path]::DirectorySeparatorChar }

if (-not ('JpHttpPath' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class JpHttpPath {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern SafeFileHandle CreateFileW(string lpFileName, uint dwDesiredAccess, uint dwShareMode,
        IntPtr lpSecurityAttributes, uint dwCreationDisposition, uint dwFlagsAndAttributes, IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern uint GetFinalPathNameByHandleW(SafeFileHandle hFile, StringBuilder lpszFilePath,
        uint cchFilePath, uint dwFlags);

    private static string FromHandle(SafeFileHandle handle) {
        var sb = new StringBuilder(1024);
        uint n = GetFinalPathNameByHandleW(handle, sb, (uint)sb.Capacity, 0);
        if (n == 0) throw new Win32Exception(Marshal.GetLastWin32Error());
        if (n > sb.Capacity) {
            sb = new StringBuilder((int)n + 1);
            n = GetFinalPathNameByHandleW(handle, sb, (uint)sb.Capacity, 0);
            if (n == 0) throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        return Normalize(sb.ToString());
    }

    public static string GetFinalFilePath(SafeFileHandle handle) {
        return FromHandle(handle);
    }

    public static string GetFinalDirectoryPath(string path) {
        using (SafeFileHandle h = CreateFileW(path, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
            if (h.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
            return FromHandle(h);
        }
    }

    private static string Normalize(string p) {
        if (p.StartsWith("\\\\?\\UNC\\", StringComparison.Ordinal)) return "\\\\" + p.Substring(8);
        if (p.StartsWith("\\\\?\\", StringComparison.Ordinal)) return p.Substring(4);
        return p;
    }
}
'@
}
$RootCanonicalPrefix = [JpHttpPath]::GetFinalDirectoryPath($RootFull)
if (-not $RootCanonicalPrefix.EndsWith([System.IO.Path]::DirectorySeparatorChar)) { $RootCanonicalPrefix += [System.IO.Path]::DirectorySeparatorChar }

$AllowedSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($allowed in @($AllowedFiles)) {
  if ([string]::IsNullOrWhiteSpace($allowed)) { continue }
  $relAllowed = $allowed.Replace('\','/').TrimStart('/')
  if ([string]::IsNullOrEmpty($relAllowed) -or $relAllowed.Contains(':') -or $relAllowed.Contains([char]0) -or [System.IO.Path]::IsPathRooted($relAllowed)) {
    throw "Invalid allowed file path: $allowed"
  }
  foreach ($part in $relAllowed.Split('/')) {
    if ([string]::IsNullOrEmpty($part) -or $part -eq '.' -or $part -eq '..') { throw "Invalid allowed file path: $allowed" }
  }
  $fullAllowed = [System.IO.Path]::GetFullPath((Join-Path $RootFull $relAllowed.Replace('/','\')))
  if (-not $fullAllowed.StartsWith($RootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Allowed file is outside HTTP root: $allowed"
  }
  if (-not [System.IO.File]::Exists($fullAllowed)) { throw "Allowed file does not exist: $fullAllowed" }
  $checkStream = $null
  try {
    $checkStream = [System.IO.File]::OpenRead($fullAllowed)
    $finalAllowed = [JpHttpPath]::GetFinalFilePath($checkStream.SafeFileHandle)
    if (-not $finalAllowed.StartsWith($RootCanonicalPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
      throw "Allowed file resolves outside HTTP root (symlink/junction): $allowed"
    }
  } finally {
    if ($checkStream) { $checkStream.Dispose() }
  }
  [void]$AllowedSet.Add($relAllowed)
}
if ($AllowedSet.Count -eq 0) { throw 'No allowed files configured' }

$bindIp = $null
if (-not [System.Net.IPAddress]::TryParse($BindAddress, [ref]$bindIp)) { throw "Invalid bind address: $BindAddress" }
if ($bindIp.Equals([System.Net.IPAddress]::Any) -or $bindIp.Equals([System.Net.IPAddress]::IPv6Any)) {
  throw "BindAddress must be a specific local address (USB RNDIS 10.0.0.1), not Any"
}
$serverId = 'jackpot2lte-jp-httpd/1.0'

function Write-Log([string]$msg) {
  try { Add-Content -Path $Log -Value ("{0} {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg) -ErrorAction SilentlyContinue } catch {}
}

function Send-Bytes($stream, [int]$code, [string]$reason, [string]$ctype, [byte[]]$body, [bool]$headOnly) {
  $hdr = "HTTP/1.1 $code $reason`r`nServer: $serverId`r`nContent-Type: $ctype`r`nContent-Length: $($body.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
  $hb = [System.Text.Encoding]::ASCII.GetBytes($hdr)
  $stream.Write($hb, 0, $hb.Length)
  if (-not $headOnly) { $stream.Write($body, 0, $body.Length) }
}

function Resolve-RequestPath([string]$urlPath) {
  $decoded = [System.Uri]::UnescapeDataString($urlPath.Split('?')[0]).TrimStart('/')
  $rel = $decoded.Replace('\','/')
  if ([string]::IsNullOrEmpty($rel) -or $rel.Contains([char]0) -or $rel.Contains(':') -or [System.IO.Path]::IsPathRooted($rel)) { return $null }
  foreach ($part in $rel.Split('/')) {
    if ([string]::IsNullOrEmpty($part) -or $part -eq '.' -or $part -eq '..') { return $null }
  }
  if (-not $AllowedSet.Contains($rel)) { return $null }
  $full = [System.IO.Path]::GetFullPath((Join-Path $RootFull $rel.Replace('/','\')))
  if (-not $full.StartsWith($RootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) { return $null }
  return $full
}

$listener = [System.Net.Sockets.TcpListener]::new($bindIp, $Port)
try {
  $listener.Start()
  Write-Log ("serving {0} on {1}:{2}" -f $RootFull, $bindIp, $Port)
  while ($true) {
    $client = $null
    try {
      $client = $listener.AcceptTcpClient()
      $stream = $client.GetStream()
      $stream.ReadTimeout = 5000
      $stream.WriteTimeout = 30000
      $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::ASCII)
      $line = $reader.ReadLine()
      while ($true) { $h = $reader.ReadLine(); if ([string]::IsNullOrEmpty($h)) { break } }
      if ($line -match '^(GET|HEAD) (\S+) HTTP/') {
        $method = $Matches[1]
        $headOnly = ($method -eq 'HEAD')
        $target = $Matches[2]
        $rawPath = $target.Split('?')[0]
        if ($rawPath -eq '/__health') {
          $body = [System.Text.Encoding]::ASCII.GetBytes("$serverId`n")
          Send-Bytes $stream 200 'OK' 'text/plain; charset=ascii' $body $headOnly
          Write-Log ("200 health {0}" -f $body.Length)
        } else {
          $full = $null
          try { $full = Resolve-RequestPath $target } catch { $full = $null }
          $fs = $null
          if ($full -and (Test-Path -LiteralPath $full -PathType Leaf)) {
            try {
              $fs = [System.IO.File]::OpenRead($full)
              $finalPath = [JpHttpPath]::GetFinalFilePath($fs.SafeFileHandle)
              if (-not $finalPath.StartsWith($RootCanonicalPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                $fs.Dispose(); $fs = $null
              }
            } catch {
              if ($fs) { $fs.Dispose(); $fs = $null }
            }
          }
          if ($fs) {
            try {
              $rel = $full.Substring($RootPrefix.Length)
              $len = $fs.Length
              $hdr = "HTTP/1.1 200 OK`r`nServer: $serverId`r`nContent-Type: application/octet-stream`r`nContent-Length: $len`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
              $hb = [System.Text.Encoding]::ASCII.GetBytes($hdr)
              $stream.Write($hb, 0, $hb.Length)
              if (-not $headOnly) { $fs.CopyTo($stream, 65536) }
              Write-Log ("200 {0} {1}" -f $len, $rel)
            } finally {
              $fs.Dispose()
            }
          } else {
            $body = [System.Text.Encoding]::ASCII.GetBytes("not found`n")
            Send-Bytes $stream 404 'Not Found' 'text/plain; charset=ascii' $body $headOnly
            Write-Log ("404 {0}" -f $rawPath)
          }
        }
        $stream.Flush()
      } else {
        $body = [System.Text.Encoding]::ASCII.GetBytes("bad request`n")
        Send-Bytes $stream 400 'Bad Request' 'text/plain; charset=ascii' $body $false
        Write-Log ("400 {0}" -f $line)
      }
    } catch {
      Write-Log ("err {0}" -f $_.Exception.Message)
    } finally {
      if ($client) { try { $client.Close() } catch {} }
    }
  }
} catch {
  Write-Log ("fatal {0}" -f $_.Exception.Message)
  throw
} finally {
  try { $listener.Stop() } catch {}
}
