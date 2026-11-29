@echo off
setlocal
title Empty Recycle Bin
set "MODE=check"
call :ps
if errorlevel 2 goto done
if errorlevel 1 goto done
echo.
set "OK="
set /p "OK=Permanently delete these items? (Y/N): "
if /i not "%OK%"=="Y" (
    echo Cancelled. Nothing was deleted.
    goto done
)
set "MODE=empty"
call :ps

:done
echo.
pause
exit /b

:ps
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
exit /b %errorlevel%

#__PS__#
function Get-BinInfo {
    $count = @((New-Object -ComObject Shell.Application).NameSpace(10).Items()).Count
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $size = 0
    foreach ($d in (Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3').DeviceID) {
        $bin = Join-Path $d ('\$Recycle.Bin\' + $sid)
        $s = (Get-ChildItem -LiteralPath $bin -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        if ($s) { $size += $s }
    }
    [pscustomobject]@{ Count = $count; Size = $size }
}

if ($env:MODE -eq 'check') {
    $i = Get-BinInfo
    if ($i.Count -eq 0) { Write-Host 'The Recycle Bin is already empty.' -ForegroundColor Green; exit 2 }
    Write-Host ('Recycle Bin: {0} items, {1:N1} MB' -f $i.Count, ($i.Size / 1MB))
    exit 0
}

Clear-RecycleBin -Force -ErrorAction SilentlyContinue
$i = Get-BinInfo
if ($i.Count -eq 0) { Write-Host 'Recycle Bin emptied.' -ForegroundColor Green }
else { Write-Host ('{0} items could not be deleted (probably in use).' -f $i.Count) -ForegroundColor Yellow; exit 1 }
