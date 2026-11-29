@echo off
setlocal
title Docker cleanup (safe)
where docker >nul 2>&1 || (echo Docker is not installed. & pause & exit /b 1)
docker info >nul 2>&1 || (echo Docker is not running. Start Docker Desktop, or run docker_restart.bat. & pause & exit /b 1)

echo ===========================================================
echo  DOCKER CLEANUP (safe)
echo  Removes: stopped containers, unused networks,
echo           untagged images and unused build cache.
echo  Keeps:   running containers, tagged images and all volumes.
echo ===========================================================
echo.
echo Stopped containers that will be removed:
docker ps -a --filter status=exited --filter status=created --format "  {{.Names}}  ({{.Image}}, {{.Status}})"
echo.
echo Disk usage before:
docker system df
echo.
set "OK="
set /p "OK=Continue? (Y/N): "
if /i not "%OK%"=="Y" (
    echo Cancelled. Nothing was removed.
    pause
    exit /b 0
)
echo.
docker system prune -f
echo.
echo Disk usage after:
docker system df
echo.
pause
