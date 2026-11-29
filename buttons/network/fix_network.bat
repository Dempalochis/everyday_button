@echo off
setlocal
net session >nul 2>&1
if not errorlevel 1 goto start
if /i "%~1"=="/noadmin" goto start
echo Renewing the IP address needs administrator rights. Requesting them...
powershell -NoProfile -Command "try { Start-Process -FilePath '%~f0' -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
if not errorlevel 1 exit /b 0
echo Administrator rights were not granted.
echo Continuing with the steps that do not need them.
echo.

:start
set "ADMIN="
net session >nul 2>&1 && set "ADMIN=1"
echo ===========================================================
echo  FIX THE NETWORK
if defined ADMIN echo  Your connection will drop for a few seconds.
echo ===========================================================
echo.

echo [1/4] Clearing DNS cache...
ipconfig /flushdns >nul 2>&1 && (echo       Done.) || (echo       FAILED.)

if defined ADMIN (
    echo [2/4] Releasing IP address...
    ipconfig /release >nul 2>&1
    echo       Done.
    echo [3/4] Getting a new IP address, this may take a moment...
    ipconfig /renew >nul 2>&1
    echo       Done.
) else (
    echo [2/4] Releasing IP address...  SKIPPED - needs administrator rights
    echo [3/4] Getting a new IP address... SKIPPED - needs administrator rights
)

echo [4/4] Testing the connection...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "Start-Sleep -Seconds 3;" ^
 "$ping = Test-Connection -ComputerName 1.1.1.1 -Count 2 -Quiet;" ^
 "try { [void][System.Net.Dns]::GetHostAddresses('www.microsoft.com'); $dns = $true } catch { $dns = $false };" ^
 "if ($ping) { Write-Host '      Internet: OK' -ForegroundColor Green } else { Write-Host '      Internet: NOT reachable' -ForegroundColor Red };" ^
 "if ($dns)  { Write-Host '      DNS     : OK' -ForegroundColor Green } else { Write-Host '      DNS     : NOT working' -ForegroundColor Red };" ^
 "if (-not ($ping -and $dns)) { Write-Host ''; Write-Host 'Still not working? Try restarting your router or the computer.' -ForegroundColor Yellow }"

echo.
pause
