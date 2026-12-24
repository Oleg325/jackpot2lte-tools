param(
  [string]$Cmd = 'echo SERIAL_OK; hostname; uptime',
  [string]$Password = $env:JP_PASSWORD
)
if (-not $Password) { throw 'Set JP_PASSWORD or pass -Password' }
$p = New-Object System.IO.Ports.SerialPort COM16,115200,None,8,one
$p.ReadTimeout = 100
$p.WriteTimeout = 2000
$p.DtrEnable = $true
$p.RtsEnable = $true
function ReadFor([int]$ms) {
  $all = ''
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $ms) {
    try { $all += $p.ReadExisting() } catch {}
    Start-Sleep -Milliseconds 40
  }
  return ($all -replace "`0",'')
}
function WaitFor([string]$pat, [int]$ms) {
  $all = ''
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $ms) {
    try { $all += $p.ReadExisting() } catch {}
    if ($all -match $pat) { return $all }
    Start-Sleep -Milliseconds 60
  }
  return $all
}
try {
  $p.Open()
  Start-Sleep -Milliseconds 300
  $p.DiscardInBuffer()
  $out = ''
  $p.Write("`r")
  $o = WaitFor 'login:' 2500
  $out += $o
  if ($out -notmatch 'login:') {
    $p.Write("`r")
    $out += WaitFor 'login:' 2500
  }
  if ($out -match 'login:') {
    $p.Write("root`r")
    $out += WaitFor 'Password:' 3000
    if ($out -match 'Password:') {
      $p.Write("$Password`r")
      $out += WaitFor '(#|~ #|/ #)\s*$' 4000
    }
  }
  Start-Sleep -Milliseconds 300
  $p.Write("$Cmd; echo __SL_DONE__`r")
  $out += WaitFor '__SL_DONE__' 8000
  Start-Sleep -Milliseconds 500
  $out += ReadFor 500
  ($out -replace "`r",'') -replace "`0",''
} catch {
  "ERR: $_"
} finally {
  try { $p.Close() } catch {}
}
