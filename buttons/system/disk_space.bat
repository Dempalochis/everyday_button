@echo off
setlocal
title Disk space
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
function Get-FolderSize($path) {
    $s = (Get-ChildItem -LiteralPath $path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    if ($s) { $s } else { 0 }
}
function Format-Size($bytes) { if ($bytes -ge 1GB) { '{0:N1} GB' -f ($bytes / 1GB) } else { '{0:N0} MB' -f ($bytes / 1MB) } }

Write-Host 'FREE DISK SPACE'
Write-Host ''
$low = $false
foreach ($d in Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3') {
    if (-not $d.Size) { continue }
    $freePct = 100 * $d.FreeSpace / $d.Size
    $used = [int][math]::Round(30 * (1 - $d.FreeSpace / $d.Size))
    $bar = ('#' * $used) + ('-' * (30 - $used))
    $color = if ($freePct -lt 10 -or $d.FreeSpace -lt 10GB) { 'Red' } elseif ($freePct -lt 20) { 'Yellow' } else { 'Green' }
    if ($color -eq 'Red') { $low = $true }
    $label = if ($d.VolumeName) { ' (' + $d.VolumeName + ')' } else { '' }
    Write-Host ('{0}  [{1}]  {2} free of {3}  ({4:N0}% free){5}' -f $d.DeviceID, $bar, (Format-Size $d.FreeSpace), (Format-Size $d.Size), $freePct, $label) -ForegroundColor $color
}
Write-Host ''
if ($low) { Write-Host 'WARNING: at least one drive is almost full!' -ForegroundColor Red; Write-Host '' }

Write-Host 'Space you can free up:'
$docker = Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Docker\wsl') -Recurse -Filter *.vhdx -ErrorAction SilentlyContinue | Measure-Object Length -Sum
if ($docker.Sum) { Write-Host ('  Docker data     : {0,10}   -> docker\docker_disk_usage.bat' -f (Format-Size $docker.Sum)) }
Write-Host ('  Temp files      : {0,10}   -> cleanup\clean_temp.bat' -f (Format-Size (Get-FolderSize $env:TEMP)))
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$bin = 0
foreach ($d in (Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3').DeviceID) { $bin += Get-FolderSize (Join-Path $d ('\$Recycle.Bin\' + $sid)) }
Write-Host ('  Recycle Bin     : {0,10}   -> cleanup\empty_recycle_bin.bat' -f (Format-Size $bin))
$dl = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
Write-Host ('  Downloads       : {0,10}   -> cleanup\empty_downloads.bat' -f (Format-Size (Get-FolderSize $dl)))
