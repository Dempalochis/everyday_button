@echo off
setlocal
title Docker deep clean
where docker >nul 2>&1 || (echo Docker is not installed. & pause & exit /b 1)
docker info >nul 2>&1 || (echo Docker is not running. Start Docker Desktop, or run docker_restart.bat. & pause & exit /b 1)

echo ===========================================================
echo  DOCKER DEEP CLEAN
echo  Step 1 removes ALL images not used by a container, stopped
echo  containers, unused networks and ALL build cache.
echo  Images you need again will have to be downloaded or built again.
echo ===========================================================
echo.
docker system df
echo.
set "OK="
set /p "OK=Type YES to run step 1 (anything else skips it): "
if not "%OK%"=="YES" (
    echo Step 1 skipped.
    goto volumes
)
echo.
docker system prune -a -f

:volumes
echo.
echo ===========================================================
echo  Step 2: unused VOLUMES
echo  Volumes can hold DATA such as databases. Removing them
echo  deletes that data permanently.
echo ===========================================================
echo.
echo Volumes not attached to any container:
docker volume ls --filter dangling=true --format "  {{.Name}}"
echo.
set "OK="
set /p "OK=Type DELETE to remove these volumes (anything else skips it): "
if not "%OK%"=="DELETE" (
    echo Step 2 skipped. No volumes were removed.
    goto summary
)
docker volume prune -a -f

:summary
echo.
echo Disk usage now:
docker system df
echo.
powershell -NoProfile -Command "$v = Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Docker\wsl') -Recurse -Filter *.vhdx -ErrorAction SilentlyContinue; if ($v) { 'Docker data file on your disk: {0:N1} GB (it may not shrink right away)' -f (($v | Measure-Object Length -Sum).Sum / 1GB) }"
echo.
pause
