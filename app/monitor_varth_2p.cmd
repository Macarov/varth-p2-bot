@echo off
rem Open/reopen the read-only live monitor for the Varth 2P bot.
cd /d "%~dp0"
start "Varth 2P Monitor" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\watch_varth_p2.ps1"
