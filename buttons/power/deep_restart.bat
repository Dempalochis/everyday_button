@echo off
setlocal
title Deep restart
echo ===========================================================
echo  DEEP RESTART
echo  All open windows will be closed, then the PC restarts
echo  completely. Windows and every driver are reloaded from
echo  scratch (a restart never uses Fast Startup).
echo ===========================================================
echo.
choice /c YN /t 5 /d Y /m "Deep restart in 5 seconds. Press N to cancel"
if errorlevel 2 (
    echo Cancelled.
    timeout /t 2 >nul
    exit /b 0
)

echo.
echo Closing all windows...
rem Ask every app with a window to close normally (like clicking X).
rem Explorer and console hosts are skipped so this script keeps running.
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$skip = 'explorer','conhost','cmd','WindowsTerminal','OpenConsole','powershell','pwsh','ShellExperienceHost','StartMenuExperienceHost','SearchHost','TextInputHost','ApplicationFrameHost';" ^
 "$apps = Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $skip -notcontains $_.ProcessName };" ^
 "foreach ($p in $apps) { Write-Host ('  Closing ' + $p.ProcessName + ' - ' + $p.MainWindowTitle); [void]$p.CloseMainWindow() };" ^
 "$deadline = (Get-Date).AddSeconds(15);" ^
 "while ((Get-Date) -lt $deadline -and ($apps | Where-Object { -not $_.HasExited })) { Start-Sleep -Milliseconds 500 };" ^
 "$left = @($apps | Where-Object { -not $_.HasExited });" ^
 "if ($left.Count) { Write-Host ''; Write-Host ('Still open (probably unsaved work): ' + (($left | ForEach-Object ProcessName) -join ', ')) -ForegroundColor Yellow }"

echo.
echo Restarting...
rem /t 0 keeps it a normal, non-forced restart: apps that still refuse to
rem close can stop it.
shutdown /r /t 0
if errorlevel 1 (
    echo ERROR: Windows did not accept the restart request.
    pause
    exit /b 1
)
