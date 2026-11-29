@echo off
setlocal
title Back up a folder to a ZIP file
rem ---- Settings ----
rem Where the ZIP backups are saved (for example an external drive: E:\Backups).
set "DEST=%USERPROFILE%\Backups"
rem ZIP backups of the same folder older than this many days are deleted.
set "KEEP_DAYS=30"
rem Folder to back up. Leave empty to be asked each time (or drag a folder onto this file).
set "SOURCE="
rem ------------------

if not "%~1"=="" set "SOURCE=%~1"
if defined SOURCE goto check
echo Drag a folder into this window (or type its path) and press Enter:
set /p "SOURCE=> "
if not defined SOURCE goto nosource

:check
set "SOURCE=%SOURCE:"=%"
if "%SOURCE:~-1%"=="\" set "SOURCE=%SOURCE:~0,-1%"
if not exist "%SOURCE%\" goto nosource

echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

:nosource
echo.
echo Folder not found: "%SOURCE%"
pause
exit /b 1

#__PS__#
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$src = (Resolve-Path -LiteralPath $env:SOURCE).ProviderPath.TrimEnd('\')
$name = Split-Path $src -Leaf
if (-not $name -or $name -match ':') { $name = 'backup' }
New-Item -ItemType Directory -Force -Path $env:DEST | Out-Null
$zipPath = Join-Path $env:DEST ('{0}_{1}.zip' -f $name, (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
$destFull = (Resolve-Path -LiteralPath $env:DEST).ProviderPath.TrimEnd('\') + '\'

Write-Host ('Backing up : ' + $src)
Write-Host ('Saving to  : ' + $zipPath)
Write-Host ''

$ok = 0; $skipped = 0
$zip = [IO.Compression.ZipFile]::Open($zipPath, 'Create')
try {
    Get-ChildItem -LiteralPath $src -Recurse -File -Force -ErrorAction SilentlyContinue |
        Where-Object { -not $_.FullName.StartsWith($destFull, [StringComparison]::OrdinalIgnoreCase) } |
        ForEach-Object {
            $rel = $_.FullName.Substring($src.Length + 1).Replace('\', '/')
            try { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $rel, 'Optimal'); $ok++ }
            catch { $skipped++; Write-Host ('  Skipped (in use?): ' + $rel) -ForegroundColor Yellow }
        }
} finally { $zip.Dispose() }

$mb = (Get-Item -LiteralPath $zipPath).Length / 1MB
Write-Host ('Backup completed: {0} files, {1:N1} MB' -f $ok, $mb) -ForegroundColor Green
if ($skipped) { Write-Host ('{0} files could not be read and were skipped.' -f $skipped) -ForegroundColor Yellow }

$days = [int]$env:KEEP_DAYS
$old = Get-ChildItem -LiteralPath $env:DEST -Filter ($name + '_*.zip') -File |
    Where-Object { $_.Name -match ('^' + [regex]::Escape($name) + '_\d{4}-\d{2}-\d{2}_\d{6}\.zip$') -and $_.LastWriteTime -lt (Get-Date).AddDays(-$days) }
foreach ($f in $old) { Remove-Item -LiteralPath $f.FullName -Force; Write-Host ('Deleted old backup: ' + $f.Name) }
if (-not $old) { Write-Host ('No backups older than {0} days to delete.' -f $days) }
