@echo off
setlocal
title Timed screenshots - close this window to stop
set "TRIES=0"

:ask
set "INTERVAL="
set /p "INTERVAL=Take a screenshot every how many seconds? (5-3600, Enter = 60): "
if not defined INTERVAL set "INTERVAL=60"
set "COUNT="
set /p "COUNT=How many screenshots? (Enter = until this window is closed): "
if not defined COUNT set "COUNT=0"
set /a TRIES+=1
powershell -NoProfile -Command "if ($env:INTERVAL -match '^\s*\d{1,4}\s*$' -and [int]$env:INTERVAL -ge 5 -and [int]$env:INTERVAL -le 3600 -and $env:COUNT -match '^\s*\d{1,6}\s*$') { exit 0 } else { exit 1 }"
if not errorlevel 1 goto run
if %TRIES% GEQ 3 (
    echo Too many invalid entries.
    pause
    exit /b 1
)
echo Please enter whole numbers only.
goto ask

:run
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
Add-Type -Name D -Namespace W -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
[void][W.D]::SetProcessDPIAware()
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$interval = [int]$env:INTERVAL.Trim()
$count = [int]$env:COUNT.Trim()
$dir = Join-Path ([Environment]::GetFolderPath('MyPictures')) ('Timed Screenshots\' + (Get-Date -Format 'yyyy-MM-dd'))
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Write-Host ('Saving to: ' + $dir)
Write-Host ('Every {0} seconds, {1}. Close this window or press Ctrl+C to stop.' -f $interval, $(if ($count) { "$count screenshots" } else { 'until stopped' }))
Write-Host ''

$n = 0
while ($count -eq 0 -or $n -lt $count) {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $b.Size)
        $file = Join-Path $dir ('screenshot_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '.png')
        $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png)
        $n++
        Write-Host ('[{0}] saved {1}' -f (Get-Date -Format 'HH:mm:ss'), (Split-Path $file -Leaf))
    } catch {
        Write-Host ('[{0}] skipped (screen locked?)' -f (Get-Date -Format 'HH:mm:ss')) -ForegroundColor Yellow
    } finally { $g.Dispose(); $bmp.Dispose() }
    if ($count -eq 0 -or $n -lt $count) { Start-Sleep -Seconds $interval }
}
Write-Host ''
Write-Host ('Done: {0} screenshots saved.' -f $n) -ForegroundColor Green
