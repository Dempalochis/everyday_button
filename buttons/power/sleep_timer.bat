@echo off
setlocal
title Sleep timer
set "TASK=SleepTimerCustom"
set "TRIES=0"

:ask
set "MINUTES="
set /p "MINUTES=Put the computer to sleep in how many minutes? (1-1440): "
set /a TRIES+=1
powershell -NoProfile -Command "if ($env:MINUTES -match '^\s*\d{1,4}\s*$' -and [int]$env:MINUTES -ge 1 -and [int]$env:MINUTES -le 1440) { exit 0 } else { exit 1 }"
if not errorlevel 1 goto create
if %TRIES% GEQ 3 (
    echo Too many invalid entries. No timer was set.
    pause
    exit /b 1
)
echo Please enter a whole number from 1 to 1440.
goto ask

:create
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
if errorlevel 1 echo ERROR: Failed to create the sleep timer.
echo.
echo To cancel: run cancel_all_timers.bat
pause
exit /b

#__PS__#
$m = [int]$env:MINUTES.Trim()
$cmd = 'Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.Application]::SetSuspendState([System.Windows.Forms.PowerState]::Suspend, $false, $false)'
$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -Command $cmd"
$tr = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes($m)
$set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $env:TASK -Action $a -Trigger $tr -Settings $set -Force -ErrorAction Stop | Out-Null

Write-Host 'Checking that the timer is active...'
$task = Get-ScheduledTask -TaskName $env:TASK -ErrorAction SilentlyContinue
if (-not $task) { Write-Host 'Timer NOT found!' -ForegroundColor Red; exit 1 }
$info = Get-ScheduledTaskInfo -TaskName $env:TASK
$left = $info.NextRunTime - (Get-Date)
Write-Host ('Task name : ' + $task.TaskName)
Write-Host ('State     : ' + $task.State)
Write-Host ('Sleeps at : ' + $info.NextRunTime)
Write-Host ('Time left : {0:00}:{1:mm\:ss}' -f [math]::Floor($left.TotalHours), $left)
if ($task.State -eq 'Ready') { Write-Host 'Timer is ACTIVE.' -ForegroundColor Green } else { Write-Host 'Timer is not active.' -ForegroundColor Red; exit 1 }
