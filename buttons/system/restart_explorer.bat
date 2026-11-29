@echo off
echo Restarting Windows Explorer (taskbar, Start menu, desktop)...
echo Your screen may flicker for a moment. Open apps are not affected.
echo.
taskkill /f /im explorer.exe >nul 2>&1
timeout /t 2 /nobreak >nul
start "" explorer.exe
timeout /t 3 /nobreak >nul

tasklist /fi "imagename eq explorer.exe" | find /i "explorer.exe" >nul
if errorlevel 1 (
    echo Explorer did not start. Trying again...
    start "" explorer.exe
) else (
    echo Explorer restarted successfully.
)
timeout /t 3 >nul
