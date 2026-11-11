@echo off
setlocal
title Everyday Button - End of day
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0End-Session.ps1" %*
set "result=%errorlevel%"
if not "%result%"=="0" pause
exit /b %result%
