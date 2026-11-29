@echo off
title Teams Keep Active - close this window to stop
echo ===========================================================
echo  TEAMS KEEP ACTIVE is ON
echo  Your Teams status stays "Available" while this window is open.
echo  The computer and display will not go to sleep.
echo  Close this window (or press Ctrl+C) to stop.
echo ===========================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
exit /b

#__PS__#
Add-Type -Namespace W -Name K -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
[DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO p);
[DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);
public static uint IdleSeconds() {
    LASTINPUTINFO i = new LASTINPUTINFO(); i.cbSize = (uint)Marshal.SizeOf(i);
    GetLastInputInfo(ref i);
    return ((uint)Environment.TickCount - i.dwTime) / 1000;
}
public static void PressF15() {
    keybd_event(0x7E, 0, 0, UIntPtr.Zero);
    keybd_event(0x7E, 0, 2, UIntPtr.Zero);
}
'@

$teams = Get-Process -Name 'ms-teams', 'Teams' -ErrorAction SilentlyContinue
if (-not $teams) { Write-Host 'Note: Teams does not seem to be running right now. The button keeps working anyway.' -ForegroundColor Yellow; Write-Host '' }

$start = Get-Date
$presses = 0
while ($true) {
    # Keep the system and display awake
    [void][W.K]::SetThreadExecutionState([uint32]'0x80000003')
    # Only "press" F15 when you are idle, so it never gets in your way
    if ([W.K]::IdleSeconds() -ge 30) { [W.K]::PressF15(); $presses++ }
    $up = (Get-Date) - $start
    Write-Host -NoNewline ("`rActive for {0:hh\:mm\:ss}  (nudges sent: {1})   " -f $up, $presses)
    Start-Sleep -Seconds 30
}
