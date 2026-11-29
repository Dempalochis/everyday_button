@echo off
setlocal
title Restart Docker Desktop
where docker >nul 2>&1 || (echo Docker is not installed. & pause & exit /b 1)
echo Restarting Docker Desktop. Running containers will stop
echo (containers with a restart policy start again automatically).
echo.
set "OK="
set /p "OK=Continue? (Y/N): "
if /i not "%OK%"=="Y" (
    echo Cancelled.
    pause
    exit /b 0
)
echo.
docker desktop restart
if errorlevel 1 (
    echo Restart command failed. Trying to start Docker Desktop instead...
    start "" "%ProgramFiles%\Docker\Docker\Docker Desktop.exe"
)

echo Waiting for the Docker engine to be ready...
for /l %%S in (1,1,36) do (
    docker info >nul 2>&1 && goto ready
    timeout /t 5 /nobreak >nul
)
echo Docker did not become ready within 3 minutes. Check the Docker Desktop window.
pause
exit /b 1

:ready
echo Docker is running.
docker ps --format "table {{.Names}}\t{{.Status}}"
echo.
pause
