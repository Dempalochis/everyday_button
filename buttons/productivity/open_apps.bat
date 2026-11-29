@echo off
setlocal
title Open my apps
rem ---- Edit this list: one app, folder, file or website per line, in quotes ----
rem Examples: "outlook"  "msedge"  "C:\Program Files\App\app.exe"  "%USERPROFILE%\Documents"  "https://github.com"
for %%A in (
    "outlook"
    "msedge"
    "shell:AppsFolder\MSTeams_8wekyb3d8bbwe!MSTeams"
    "notepad++"
) do (
    echo Opening %%~A
    start "" "%%~A"
)
echo.
echo All apps launched.
timeout /t 3 >nul
