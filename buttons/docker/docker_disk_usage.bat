@echo off
setlocal
title Docker disk usage
where docker >nul 2>&1 || (echo Docker is not installed. & pause & exit /b 1)
docker info >nul 2>&1 || (echo Docker is not running. Start Docker Desktop, or run docker_restart.bat. & pause & exit /b 1)
echo Collecting Docker disk usage...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
function ConvertTo-Bytes($text) {
    $units = @{ 'B' = 1; 'kB' = 1e3; 'MB' = 1e6; 'GB' = 1e9; 'TB' = 1e12 }
    if ($text -match '([\d.]+)\s*([kKMGT]?B)') { [double]$Matches[1] * $units[$Matches[2]] } else { 0 }
}

Write-Host '=== Summary (RECLAIMABLE = not used by any container) ==='
docker system df
Write-Host ''

$used = @(docker ps -a --format '{{.Image}}')
$images = docker image ls --format '{{.Repository}}:{{.Tag}}|{{.Size}}|{{.CreatedSince}}|{{.ID}}' | ForEach-Object {
    $p = $_ -split '\|'
    [pscustomobject]@{
        Image   = $p[0]
        Size    = $p[1]
        Bytes   = ConvertTo-Bytes $p[1]
        Created = $p[2]
        InUse   = if ($used -contains $p[0] -or $used -contains $p[3]) { 'yes' } else { '' }
    }
}
Write-Host '=== 15 largest images ==='
$images | Sort-Object Bytes -Descending | Select-Object -First 15 | Format-Table Image, @{n='Size'; e={$_.Size}; a='right'}, Created, @{n='In use'; e={$_.InUse}} -AutoSize | Out-String -Width 250 | Write-Host

$vols = @(docker volume ls -q --filter dangling=true)
Write-Host ('Volumes not attached to any container: {0}' -f $vols.Count)

$vhdx = Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Docker\wsl') -Recurse -Filter *.vhdx -ErrorAction SilentlyContinue
if ($vhdx) {
    Write-Host ('Docker data file on your disk: {0:N1} GB' -f (($vhdx | Measure-Object Length -Sum).Sum / 1GB))
}
Write-Host ''
Write-Host 'To free space: docker_cleanup.bat (safe) or docker_deep_clean.bat (removes all unused images).'
