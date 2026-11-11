@echo off
setlocal
title Everyday Button - Start of day
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Workday.ps1" %*
set "result=%errorlevel%"
if not "%result%"=="0" pause
exit /b %result%
