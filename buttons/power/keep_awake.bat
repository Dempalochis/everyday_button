@echo off
title Keep Awake - close this window to allow sleep again
echo ===========================================================
echo  KEEP AWAKE is ON
echo  The computer and display will not go to sleep.
echo  Close this window (or press Ctrl+C) to turn it off.
echo ===========================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "Add-Type -Name P -Namespace W -MemberDefinition '[DllImport(\"kernel32.dll\")] public static extern uint SetThreadExecutionState(uint f);';" ^
 "$start = Get-Date;" ^
 "while ($true) {" ^
 "  [void][W.P]::SetThreadExecutionState([uint32]'0x80000003');" ^
 "  $up = (Get-Date) - $start;" ^
 "  Write-Host -NoNewline ('`rAwake for {0:hh\:mm\:ss}  ' -f $up);" ^
 "  Start-Sleep -Seconds 30" ^
 "}"
