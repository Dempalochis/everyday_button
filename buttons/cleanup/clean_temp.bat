@echo off
setlocal
title Clean temp files
echo Cleaning your temporary files folder:
echo   %TEMP%
echo Files that are in use by open programs are skipped.
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
function Get-Size($path) {
    $sum = (Get-ChildItem -LiteralPath $path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    if ($sum) { $sum } else { 0 }
}
$p = $env:TEMP
$before = Get-Size $p
Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
$after = Get-Size $p
Write-Host ('Before : {0,10:N1} MB' -f ($before / 1MB))
Write-Host ('After  : {0,10:N1} MB   (files in use, skipped)' -f ($after / 1MB))
Write-Host ('Freed  : {0,10:N1} MB' -f (($before - $after) / 1MB)) -ForegroundColor Green
