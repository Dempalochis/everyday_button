@echo off
setlocal
set "TASK=SleepTimer1h"

echo Scheduling sleep in exactly 1 hour...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$t = (Get-Date).AddHours(1);" ^
 "$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -WindowStyle Hidden -Command Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.Application]::SetSuspendState([System.Windows.Forms.PowerState]::Suspend, $false, $false)';" ^
 "$tr = New-ScheduledTaskTrigger -Once -At $t;" ^
 "$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries;" ^
 "Register-ScheduledTask -TaskName '%TASK%' -Action $a -Trigger $tr -Settings $s -Force | Out-Null"
if errorlevel 1 (
    echo ERROR: Failed to create the sleep timer.
    pause
    exit /b 1
)

echo.
echo Checking that the timer is active...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$task = Get-ScheduledTask -TaskName '%TASK%' -ErrorAction SilentlyContinue;" ^
 "if (-not $task) { Write-Host 'Timer NOT found!' -ForegroundColor Red; exit 1 }" ^
 "$info = Get-ScheduledTaskInfo -TaskName '%TASK%';" ^
 "$left = $info.NextRunTime - (Get-Date);" ^
 "Write-Host ('Task name : ' + $task.TaskName);" ^
 "Write-Host ('State     : ' + $task.State);" ^
 "Write-Host ('Sleeps at : ' + $info.NextRunTime);" ^
 "Write-Host ('Time left : {0:hh\:mm\:ss}' -f $left);" ^
 "if ($task.State -eq 'Ready') { Write-Host 'Timer is ACTIVE.' -ForegroundColor Green } else { Write-Host 'Timer is not active.' -ForegroundColor Red }"

echo.
echo To cancel: run cancel_all_timers.bat
pause
