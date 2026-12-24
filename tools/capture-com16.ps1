param([int]$Seconds = 25)
$p = New-Object System.IO.Ports.SerialPort COM16,115200,None,8,one
$p.ReadTimeout = 300
$p.DtrEnable = $true
$p.RtsEnable = $true
try {
  $p.Open()
  Start-Sleep -Milliseconds 300
  $p.DiscardInBuffer()
  # try sysrq over serial: BREAK then 'h'
  $p.BreakState = $true
  Start-Sleep -Milliseconds 300
  $p.BreakState = $false
  Start-Sleep -Milliseconds 300
  $p.Write('h')
  Start-Sleep -Milliseconds 800
  $h = $p.ReadExisting()
  "SYSRQ_H=[" + ($h -replace "`0","") + "]"
  # reboot
  $p.BreakState = $true
  Start-Sleep -Milliseconds 300
  $p.BreakState = $false
  Start-Sleep -Milliseconds 300
  $p.Write('b')
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $all = ''
  while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
    try { $all += $p.ReadExisting() } catch {}
    Start-Sleep -Milliseconds 80
  }
  $all = $all -replace "`0",""
  "LOG_LEN=$($all.Length)"
  $all | Set-Content -Path (Join-Path ([System.IO.Path]::GetTempPath()) 'com16-boot.log') -Encoding UTF8
  "TAIL:"
  ($all -split "`n" | Select-Object -Last 40) -join "`n"
} catch {
  "ERR: $_"
} finally {
  $p.Close()
}
