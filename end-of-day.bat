@echo off
setlocal
rem Windows PowerShell rebuilds its default module path (user + machine) when PSModulePath is unset.
rem Clearing it keeps a launch from pwsh 7 (via cmd) from loading PowerShell 7 modules into 5.1.
set "PSModulePath="
title Everyday Button - End of day
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0End-Session.ps1" %*
set "result=%errorlevel%"
if not "%result%"=="0" pause
exit /b %result%
