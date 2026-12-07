@echo off
rem Tongle signage: stop everything (kiosk browser + background data updater). Double-click to close the board completely.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$me=$PID; Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $me -and ( (($_.Name -eq 'chrome.exe' -or $_.Name -eq 'msedge.exe') -and $_.CommandLine -match 'browser-profile') -or ($_.Name -eq 'powershell.exe' -and $_.CommandLine -match 'update-data\.ps1') -or ($_.Name -eq 'cmd.exe' -and $_.CommandLine -match 'start-signage') ) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
echo Signage stopped. Double-click start-signage.bat to start again.
timeout /t 3 >nul
