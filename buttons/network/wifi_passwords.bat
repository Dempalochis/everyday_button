@echo off
setlocal
title Saved Wi-Fi passwords
echo Saved Wi-Fi networks on this computer:
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
$tmp = Join-Path $env:TEMP ('wifi_' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    netsh wlan export profile key=clear folder="$tmp" | Out-Null
    $rows = foreach ($f in Get-ChildItem -LiteralPath $tmp -Filter *.xml) {
        [xml]$x = Get-Content -LiteralPath $f.FullName -Raw
        $sec = $x.WLANProfile.MSM.security
        $auth = $sec.authEncryption.authentication
        $key = $sec.sharedKey
        $pw = if ($key -and $key.protected -eq 'false') { $key.keyMaterial }
              elseif ($key) { '(hidden - run as administrator)' }
              elseif ($auth -eq 'open') { '(none - open network)' }
              else { '(company login - no shared password)' }
        [pscustomobject]@{ Network = $x.WLANProfile.name; Security = $auth; Password = $pw }
    }
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
if (-not $rows) { Write-Host 'No saved Wi-Fi networks found (or Wi-Fi is not available).' -ForegroundColor Yellow; exit 0 }
$rows | Sort-Object Network | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
