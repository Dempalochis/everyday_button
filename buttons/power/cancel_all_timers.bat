@echo off
setlocal

echo Cancelling all sleep and shutdown timers...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$tasks = @(Get-ScheduledTask -TaskName 'SleepTimer*','ShutdownTimer*' -ErrorAction SilentlyContinue);" ^
 "if ($tasks.Count -eq 0) { Write-Host 'No timers found.' -ForegroundColor Yellow }" ^
 "foreach ($t in $tasks) { Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false; Write-Host ('Deleted: ' + $t.TaskName) }" ^
 "if (Get-ScheduledTask -TaskName 'SleepTimer*','ShutdownTimer*' -ErrorAction SilentlyContinue) { Write-Host 'Some timers could not be deleted!' -ForegroundColor Red; exit 1 }"
if errorlevel 1 (
    pause
    exit /b 1
)

rem Also abort a shutdown countdown that may already be running.
shutdown /a >nul 2>&1
if not errorlevel 1 echo Aborted a running shutdown countdown.

echo.
echo All timers cancelled. The computer will NOT sleep or shut down.
echo.
pause
