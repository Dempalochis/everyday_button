@echo off
setlocal
title Empty Downloads folder
rem Empties your Downloads folder by moving everything to the Recycle Bin.
rem Tip: drag any other folder onto this file to empty that folder instead.
set "TARGET=%~1"
set "MODE=check"
call :ps
if errorlevel 1 goto done
echo.
set "OK="
set /p "OK=Move all of these to the Recycle Bin? (Y/N): "
if /i not "%OK%"=="Y" (
    echo Cancelled. Nothing was moved.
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
$dir = if ($env:TARGET) { $env:TARGET } else { (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path }
if (-not (Test-Path -LiteralPath $dir -PathType Container)) { Write-Host ('Folder not found: ' + $dir) -ForegroundColor Red; exit 1 }
$items = @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })

function Get-ItemSize($item) {
    if ($item.PSIsContainer) {
        $s = (Get-ChildItem -LiteralPath $item.FullName -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        if ($s) { $s } else { 0 }
    } else { $item.Length }
}

if ($env:MODE -eq 'check') {
    Write-Host ('Folder: ' + $dir)
    if ($items.Count -eq 0) { Write-Host 'The folder is already empty.' -ForegroundColor Green; exit 2 }
    $list = $items | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Size = (Get-ItemSize $_); Modified = $_.LastWriteTime } } | Sort-Object Size -Descending
    $total = ($list | Measure-Object Size -Sum).Sum
    Write-Host ('{0} items, {1:N1} MB in total. Largest items:' -f $items.Count, ($total / 1MB))
    $list | Select-Object -First 15 | Format-Table Name, @{n='Size (MB)'; e={'{0:N1}' -f ($_.Size / 1MB)}; a='right'}, @{n='Modified'; e={$_.Modified.ToString('yyyy-MM-dd')}} -AutoSize | Out-String -Width 200 | Write-Host
    if ($items.Count -gt 15) { Write-Host ('...and {0} more.' -f ($items.Count - 15)) }
    exit 0
}

Add-Type -AssemblyName Microsoft.VisualBasic
$ok = 0; $failed = 0
foreach ($item in $items) {
    try {
        if ($item.PSIsContainer) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin') }
        else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin') }
        $ok++
    } catch { $failed++; Write-Host ('  Could not move (in use?): ' + $item.Name) -ForegroundColor Yellow }
}
Write-Host ('Moved {0} items to the Recycle Bin.' -f $ok) -ForegroundColor Green
if ($failed) { Write-Host ('{0} items could not be moved.' -f $failed) -ForegroundColor Yellow }
Write-Host 'The space is freed once you empty the Recycle Bin (empty_recycle_bin.bat).'
