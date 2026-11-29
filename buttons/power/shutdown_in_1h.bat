@echo off
setlocal
set "TASK=ShutdownTimer1h"

echo Scheduling shutdown in exactly 1 hour...
rem Task fires at 59 min and starts a 60 s Windows countdown, so shutdown happens at exactly 1 hour.
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$t = (Get-Date).AddMinutes(59);" ^
 "$a = New-ScheduledTaskAction -Execute 'shutdown.exe' -Argument '/s /t 60 /c \"Shutdown timer: the computer will shut down in 1 minute. Run cancel_all_timers.bat to abort.\"';" ^
 "$tr = New-ScheduledTaskTrigger -Once -At $t;" ^
 "$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries;" ^
 "Register-ScheduledTask -TaskName '%TASK%' -Action $a -Trigger $tr -Settings $s -Force | Out-Null"
if errorlevel 1 (
    echo ERROR: Failed to create the shutdown timer.
    pause
    exit /b 1
)

echo.
echo Checking that the timer is active...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$task = Get-ScheduledTask -TaskName '%TASK%' -ErrorAction SilentlyContinue;" ^
 "if (-not $task) { Write-Host 'Timer NOT found!' -ForegroundColor Red; exit 1 }" ^
 "$info = Get-ScheduledTaskInfo -TaskName '%TASK%';" ^
 "$off = $info.NextRunTime.AddMinutes(1);" ^
 "$left = $off - (Get-Date);" ^
 "Write-Host ('Task name     : ' + $task.TaskName);" ^
 "Write-Host ('State         : ' + $task.State);" ^
 "Write-Host ('Shuts down at : ' + $off);" ^
 "Write-Host ('Time left     : {0:hh\:mm\:ss}' -f $left);" ^
 "if ($task.State -eq 'Ready') { Write-Host 'Timer is ACTIVE.' -ForegroundColor Green } else { Write-Host 'Timer is not active.' -ForegroundColor Red }"

echo.
echo To cancel: run cancel_all_timers.bat
pause
