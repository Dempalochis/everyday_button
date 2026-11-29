@echo off
setlocal
title Shutdown now
echo ===========================================================
echo  SHUTDOWN NOW
echo  All open windows will be closed, then the PC shuts down.
echo ===========================================================
echo.
choice /c YN /t 5 /d Y /m "Shutting down in 5 seconds. Press N to cancel"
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
echo Shutting down...
shutdown /s /t 0
