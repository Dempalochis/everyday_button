@echo off
setlocal
title Network info
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
Write-Host ('Computer name : ' + $env:COMPUTERNAME)
Write-Host ''

$configs = @(Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.NetAdapter.Status -eq 'Up' } |
    Sort-Object @{ e = { [bool]$_.IPv4DefaultGateway }; Descending = $true }, InterfaceAlias)
foreach ($c in $configs) {
    $main = [bool]$c.IPv4DefaultGateway
    Write-Host ('== ' + $c.InterfaceAlias + $(if ($main) { '  (internet connection)' } else { '' })) -ForegroundColor $(if ($main) { 'Green' } else { 'Gray' })
    Write-Host ('   Adapter     : ' + $c.InterfaceDescription)
    $profileName = (Get-NetConnectionProfile -InterfaceIndex $c.InterfaceIndex -ErrorAction SilentlyContinue).Name
    if ($profileName) { Write-Host ('   Network     : ' + ($profileName -join ', ')) }
    Write-Host ('   IP address  : ' + (($c.IPv4Address | ForEach-Object { $_.IPAddress + '/' + $_.PrefixLength }) -join ', '))
    if ($main) {
        Write-Host ('   Gateway     : ' + (($c.IPv4DefaultGateway | ForEach-Object NextHop) -join ', '))
        Write-Host ('   DNS servers : ' + ((($c.DNSServer | Where-Object AddressFamily -eq 2).ServerAddresses) -join ', '))
    }
    Write-Host ('   MAC address : ' + $c.NetAdapter.MacAddress)
    Write-Host ('   Speed       : ' + $c.NetAdapter.LinkSpeed)
    Write-Host ''
}
if (-not $configs) { Write-Host 'No active network adapters found.' -ForegroundColor Red; Write-Host '' }

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $public = Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 5
    Write-Host ('Public IP     : ' + $public)
} catch { Write-Host 'Public IP     : unknown (no internet?)' -ForegroundColor Yellow }
