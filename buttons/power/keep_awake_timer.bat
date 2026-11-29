@echo off
setlocal
title Keep awake timer - close this window to allow sleep again
set "TRIES=0"

:ask
set "MINUTES="
set /p "MINUTES=Keep the computer awake for how many minutes? (1-1440, 0 = until this window is closed): "
set /a TRIES+=1
powershell -NoProfile -Command "if ($env:MINUTES -match '^\s*\d{1,4}\s*$' -and [int]$env:MINUTES -le 1440) { exit 0 } else { exit 1 }"
if not errorlevel 1 goto run
if %TRIES% GEQ 3 (
    echo Too many invalid entries.
    pause
    exit /b 1
)
echo Please enter a whole number from 0 to 1440.
goto ask

:run
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
Add-Type -Name P -Namespace W -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);'
$ES_KEEP_AWAKE = [uint32]2147483651   # ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED
$ES_CONTINUOUS = [uint32]2147483648
$m = [int]$env:MINUTES.Trim()
$start = Get-Date
$end = if ($m -gt 0) { $start.AddMinutes($m) } else { [datetime]::MaxValue }

Write-Host '==========================================================='
Write-Host ' KEEP AWAKE is ON - the computer and display will not sleep.'
if ($m -gt 0) { Write-Host (' Until: ' + $end.ToString('HH:mm:ss') + '   (close this window to stop early)') }
else { Write-Host ' Close this window (or press Ctrl+C) to turn it off.' }
Write-Host '==========================================================='

while ((Get-Date) -lt $end) {
    if ([W.P]::SetThreadExecutionState($ES_KEEP_AWAKE) -eq 0) { Write-Host 'ERROR: Windows refused the keep-awake request.' -ForegroundColor Red; exit 1 }
    $t = if ($m -gt 0) { $end - (Get-Date) } else { (Get-Date) - $start }
    $label = if ($m -gt 0) { 'Time left' } else { 'Awake for' }
    Write-Host -NoNewline ("`r{0}: {1:00}:{2:mm\:ss}   " -f $label, [math]::Floor($t.TotalHours), $t)
    Start-Sleep -Seconds 1
}
[void][W.P]::SetThreadExecutionState($ES_CONTINUOUS)
Write-Host ''
Write-Host 'Keep awake is OFF. Normal sleep settings apply again.' -ForegroundColor Green
