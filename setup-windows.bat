@echo off
chcp 65001 >nul
rem Tongle signage: Windows setup wizard (asks for administrator permission)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup-windows.ps1" %*
