@echo off
rem Tongle signage launcher: sync data once, start background updater, open board fullscreen.
cd /d "%~dp0"

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0update-data.ps1"
start "" /min powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0update-data.ps1" -Loop

set "PAGE=file:///%~dp0index.html"
set "PAGE=%PAGE:\=/%"

set "BROWSER=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if exist "%BROWSER%" goto run_chrome
set "BROWSER=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if exist "%BROWSER%" goto run_chrome
set "BROWSER=%LocalAppData%\Google\Chrome\Application\chrome.exe"
if exist "%BROWSER%" goto run_chrome
goto run_edge

:run_chrome
start "" "%BROWSER%" --kiosk --user-data-dir="%~dp0browser-profile" --no-first-run --noerrdialogs --disable-session-crashed-bubble --disable-infobars "%PAGE%"
exit /b

:run_edge
start "" msedge --kiosk --user-data-dir="%~dp0browser-profile" --no-first-run "%PAGE%" --edge-kiosk-type=fullscreen
exit /b
