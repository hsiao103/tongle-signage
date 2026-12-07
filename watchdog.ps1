# 同樂電子看板：守護程式
# 由工作排程器每 10 分鐘執行一次：看板瀏覽器或資料更新程式不見了就自動拉起來。
# 加上 -Restart 時：先關閉看板瀏覽器再重新啟動（每日定時重啟用）。
param([switch]$Restart)

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$bat  = Join-Path $here 'start-signage.bat'
$log  = Join-Path $here 'watchdog.log'

function Log($m) {
    try {
        if ((Test-Path $log) -and ((Get-Item $log).Length -gt 100KB)) { Remove-Item $log -Force }
        Add-Content -Path $log -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $m) -Encoding UTF8
    } catch {}
}

# 看板瀏覽器主程序（有 --kiosk、沒有 --type= 的才是主程序）
function Get-KioskProcs {
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
        Where-Object { ($_.Name -eq 'chrome.exe' -or $_.Name -eq 'msedge.exe') -and $_.CommandLine -match '--kiosk' -and $_.CommandLine -notmatch '--type=' }
}
# 背景資料更新程式（-Loop 版本）
function Get-Updater {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'update-data\.ps1' -and $_.CommandLine -match '-Loop' }
}
function Start-Signage {
    Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList ('/c "' + $bat + '"') -WorkingDirectory $here -WindowStyle Hidden
}

if ($Restart) {
    $k = @(Get-KioskProcs)
    foreach ($p in $k) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    Log ('每日重啟：已關閉 {0} 個看板瀏覽器' -f $k.Count)
    Start-Sleep -Seconds 5
    Start-Signage
    Log '每日重啟：已重新啟動看板'
    exit
}

# 啟動腳本還在執行中（正在做第一次資料更新），先不要重複啟動
$starting = @(Get-CimInstance Win32_Process -Filter "Name='cmd.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match 'start-signage\.bat' })
if ($starting.Count -gt 0) { exit }

if (@(Get-KioskProcs).Count -eq 0) {
    Log '看板瀏覽器沒有在執行，重新啟動'
    Start-Signage
    exit
}
if (@(Get-Updater).Count -eq 0) {
    Log '資料更新程式沒有在背景執行，重新啟動'
    Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',('"' + (Join-Path $here 'update-data.ps1') + '"'),'-Loop' -WindowStyle Hidden
}
