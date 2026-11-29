@echo off
setlocal
title Rename files
rem Adds a prefix and/or suffix to the name of every file in a folder (subfolders are not touched).
rem You can drag a folder onto this file, or you will be asked for one.
set "FOLDER=%~1"
if defined FOLDER goto got
echo Drag a folder into this window (or type its path) and press Enter:
set /p "FOLDER=> "
if not defined FOLDER goto nofolder
:got
set "FOLDER=%FOLDER:"=%"
if not exist "%FOLDER%\" goto nofolder

echo.
set "PREFIX="
set /p "PREFIX=Text to add at the START of each name (Enter = none): "
set "SUFFIX="
set /p "SUFFIX=Text to add at the END of each name, before the extension (Enter = none): "
if not defined PREFIX if not defined SUFFIX (
    echo Nothing to add. No files were renamed.
    pause
    exit /b 0
)

echo.
set "MODE=preview"
call :ps
if errorlevel 1 goto done
echo.
set "OK="
set /p "OK=Rename these files? (Y/N): "
if /i not "%OK%"=="Y" (
    echo Cancelled. No files were renamed.
    goto done
)
set "MODE=rename"
call :ps

:done
echo.
pause
exit /b

:nofolder
echo Folder not found: "%FOLDER%"
pause
exit /b 1

:ps
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
exit /b %errorlevel%

#__PS__#
$prefix = "$env:PREFIX"; $suffix = "$env:SUFFIX"
$bad = [IO.Path]::GetInvalidFileNameChars()
if (($prefix + $suffix).IndexOfAny($bad) -ge 0) { Write-Host 'The text contains characters that are not allowed in file names ( \ / : * ? " < > | ).' -ForegroundColor Red; exit 1 }

$files = @(Get-ChildItem -LiteralPath $env:FOLDER -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' } | Sort-Object Name)
if ($files.Count -eq 0) { Write-Host 'There are no files in this folder.' -ForegroundColor Yellow; exit 1 }
$plan = foreach ($f in $files) { [pscustomobject]@{ File = $f; NewName = $prefix + $f.BaseName + $suffix + $f.Extension } }

if ($env:MODE -eq 'preview') {
    Write-Host ('{0} files in {1}' -f $files.Count, $env:FOLDER)
    Write-Host 'Preview:'
    $plan | Select-Object -First 10 | ForEach-Object { Write-Host ('  {0}  ->  {1}' -f $_.File.Name, $_.NewName) }
    if ($files.Count -gt 10) { Write-Host ('  ...and {0} more.' -f ($files.Count - 10)) }
    exit 0
}

$ok = 0; $skipped = 0
foreach ($p in $plan) {
    $target = Join-Path $p.File.DirectoryName $p.NewName
    if (Test-Path -LiteralPath $target) { $skipped++; Write-Host ('  Skipped, name already exists: ' + $p.NewName) -ForegroundColor Yellow; continue }
    try { Rename-Item -LiteralPath $p.File.FullName -NewName $p.NewName -ErrorAction Stop; $ok++ }
    catch { $skipped++; Write-Host ('  Could not rename (in use?): ' + $p.File.Name) -ForegroundColor Yellow }
}
Write-Host ('Renamed {0} files.' -f $ok) -ForegroundColor Green
if ($skipped) { Write-Host ('{0} files were skipped.' -f $skipped) -ForegroundColor Yellow }
