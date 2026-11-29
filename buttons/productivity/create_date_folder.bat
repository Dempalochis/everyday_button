@echo off
setlocal
title Create today's folder
rem Creates a folder named with today's date (for example 2026-10-05) and opens it.
rem By default it is created on your Desktop. Drag a folder onto this file to create it there instead.
set "PARENT=%~1"
if not defined PARENT for /f "delims=" %%D in ('powershell -NoProfile -Command "[Environment]::GetFolderPath('Desktop')"') do set "PARENT=%%D"
for /f %%D in ('powershell -NoProfile -Command "Get-Date -Format yyyy-MM-dd"') do set "TODAY=%%D"
set "FOLDER=%PARENT%\%TODAY%"

if exist "%FOLDER%\" (
    echo Folder already exists: %FOLDER%
) else (
    mkdir "%FOLDER%" || (
        echo ERROR: Could not create %FOLDER%
        pause
        exit /b 1
    )
    echo Created: %FOLDER%
)
if not "%NO_OPEN%"=="1" start "" "%FOLDER%"
timeout /t 3 >nul
