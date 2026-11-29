@echo off
setlocal
title Docker status
where docker >nul 2>&1 || (echo Docker is not installed. & pause & exit /b 1)
docker info >nul 2>&1 || (echo Docker is not running. Start Docker Desktop, or run docker_restart.bat. & pause & exit /b 1)

echo === Docker ===
docker desktop status 2>nul
docker version --format "Engine version: {{.Server.Version}}"
echo.
echo === Running containers ===
docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"
echo.
echo === CPU and memory of running containers ===
docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}"
echo.
echo === Stopped containers ===
docker ps --filter status=exited --filter status=created --format "table {{.Names}}\t{{.Image}}\t{{.Status}}"
echo.
echo === Disk usage ===
docker system df
echo.
pause
