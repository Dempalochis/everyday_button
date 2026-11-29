@echo off
setlocal
title Stop all Docker containers
where docker >nul 2>&1 || (echo Docker is not installed. & pause & exit /b 1)
docker info >nul 2>&1 || (echo Docker is not running. & pause & exit /b 0)

set "ANY="
for /f %%I in ('docker ps -q') do set "ANY=1"
if not defined ANY (
    echo No containers are running.
    pause
    exit /b 0
)
echo Running containers:
docker ps --format "  {{.Names}}  ({{.Image}}, {{.Status}})"
echo.
set "OK="
set /p "OK=Stop all of them? (Y/N): "
if /i not "%OK%"=="Y" (
    echo Cancelled.
    pause
    exit /b 0
)
for /f %%I in ('docker ps -q') do (
    for /f "delims=" %%N in ('docker stop %%I') do echo Stopped %%N
)
echo.
echo Still running:
docker ps --format "  {{.Names}}"
echo.
pause
