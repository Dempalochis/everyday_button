@echo off
setlocal
title Create a restore point
net session >nul 2>&1
if not errorlevel 1 goto start
echo Creating a restore point needs administrator rights. Requesting them...
powershell -NoProfile -Command "try { Start-Process -FilePath '%~f0' -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
if not errorlevel 1 exit /b 0
echo.
echo Administrator rights were not granted. No restore point was created.
pause
exit /b 1

:start
echo Creating a system restore point. This can take a minute...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
$key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
$name = 'SystemRestorePointCreationFrequency'
$old = (Get-ItemProperty -Path $key -Name $name -ErrorAction SilentlyContinue).$name
$desc = 'Manual restore point ' + (Get-Date -Format 'yyyy-MM-dd HH:mm')
try {
    # Windows normally allows only one restore point per 24 hours; lift that limit just for this run.
    Set-ItemProperty -Path $key -Name $name -Value 0 -Type DWord
    $before = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
    Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
    $points = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue)
    if ($points.Count -gt $before) {
        Write-Host ('Restore point created: ' + $desc) -ForegroundColor Green
    } else {
        Write-Host 'Windows did not create a new restore point.' -ForegroundColor Yellow
    }
} catch {
    Write-Host ('Could not create a restore point: ' + $_.Exception.Message) -ForegroundColor Red
    Write-Host 'System Protection may be turned off for drive C:.'
    Write-Host 'Turn it on via: Start > "Create a restore point" > select C: > Configure.'
    exit 1
} finally {
    if ($null -eq $old) { Remove-ItemProperty -Path $key -Name $name -ErrorAction SilentlyContinue }
    else { Set-ItemProperty -Path $key -Name $name -Value $old -Type DWord }
}
