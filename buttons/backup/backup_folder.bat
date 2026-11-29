@echo off
setlocal
title Back up a folder
rem ---- Settings ----
rem Where backups are saved (for example an external drive: E:\Backups).
set "DEST=%USERPROFILE%\Backups"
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

for %%F in ("%SOURCE%") do set "NAME=%%~nxF"
if not defined NAME set "NAME=backup"
for /f %%D in ('powershell -NoProfile -Command "Get-Date -Format yyyy-MM-dd_HHmmss"') do set "STAMP=%%D"
set "TARGET=%DEST%\%NAME%_%STAMP%"

echo.
echo Backing up : %SOURCE%
echo Saving to  : %TARGET%
echo.
robocopy "%SOURCE%" "%TARGET%" /E /R:1 /W:1 /XJ /MT:8 /NP /NFL /NDL /NJH /XD "%DEST%"
if errorlevel 8 (
    echo.
    echo ERROR: Some files could not be copied. See the summary above.
    pause
    exit /b 1
)
echo.
echo Backup completed: %TARGET%
pause
exit /b 0

:nosource
echo.
echo Folder not found: "%SOURCE%"
pause
exit /b 1
