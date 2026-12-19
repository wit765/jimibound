# 停止指定训练进程树（暂停/收尾用）。
# 用法：powershell -File tools/stop_training_tree.ps1 -Pattern 'run_20261205|v13_seat'
param([string]$Pattern = 'run_20261205|v13_seat')
$p = Get-CimInstance Win32_Process | Where-Object {
  $_.ProcessId -ne $PID -and $_.CommandLine -and ($_.CommandLine -match $Pattern)
}
$p | ForEach-Object {
  try { Stop-Process -Id $_.ProcessId -Force -ErrorAction Stop } catch {}
}
"stopped $($p.Count) process(es) matching $Pattern"