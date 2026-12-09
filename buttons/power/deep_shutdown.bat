@echo off
setlocal
title Deep shutdown
echo ===========================================================
echo  DEEP SHUTDOWN
echo  All open windows will be closed, then the PC shuts down
echo  completely. Fast Startup is skipped, so the next start is
echo  a cold boot that reloads Windows and every driver.
echo ===========================================================
echo.
choice /c YN /t 5 /d Y /m "Deep shutdown in 5 seconds. Press N to cancel"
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
echo Shutting down completely...
rem /full skips Fast Startup (no hibernated kernel). /t 0 keeps it a normal,
rem non-forced shutdown: apps that still refuse to close can stop it.
shutdown /s /full /t 0
if errorlevel 1 (
    echo ERROR: Windows did not accept the shutdown request.
    pause
    exit /b 1
)
