@echo off
setlocal
title Docker container logs
where docker >nul 2>&1 || (echo Docker is not installed. & pause & exit /b 1)
docker info >nul 2>&1 || (echo Docker is not running. Start Docker Desktop, or run docker_restart.bat. & pause & exit /b 1)

echo Containers:
docker ps -a --format "table {{.Names}}\t{{.Image}}\t{{.Status}}"
echo.
set "NAME="
set /p "NAME=Type a container name and press Enter: "
if not defined NAME exit /b 0
echo.
echo ===== Last 200 lines of %NAME% =====
docker logs --tail 200 --timestamps "%NAME%"
if errorlevel 1 (
    pause
    exit /b 1
)
echo ===== end =====
echo.
set "FOLLOW="
set /p "FOLLOW=Watch new log lines live? (Y/N, Ctrl+C to stop watching): "
if /i "%FOLLOW%"=="Y" docker logs -f --tail 0 --timestamps "%NAME%"
pause
