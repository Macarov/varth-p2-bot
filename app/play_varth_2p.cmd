@echo off
rem Launch Varth with the autonomous P2 bot (MAME Lua autoboot script).
rem Close any already-running MAME Varth window first (this starts a fresh instance).
setlocal
cd /d "%~dp0"
rem Keep the previous run for bug reports.
if exist "scripts\varth_p2_bot.log" copy /Y "scripts\varth_p2_bot.log" "scripts\varth_p2_bot.prev.log" >nul 2>&1
if exist "scripts\varth_p2_telemetry.csv" copy /Y "scripts\varth_p2_telemetry.csv" "scripts\varth_p2_telemetry.prev.csv" >nul 2>&1
if exist "scripts\varth_p2_status.txt" del /Q "scripts\varth_p2_status.txt" >nul 2>&1
start "" "%~dp0mame.exe" varth -autoboot_script "%~dp0scripts\varth_p2_bot.lua"
rem Read-only live status window (minimized so it does not steal focus).
start "Varth 2P Monitor" /MIN powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\watch_varth_p2.ps1"
endlocal
