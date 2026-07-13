@echo off
cd /d "%~dp0"
start "" /min powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -STA -File "%~dp0bundler.ps1"
