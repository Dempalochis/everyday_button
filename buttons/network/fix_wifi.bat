@echo off
setlocal
title Fix Wi-Fi
set "SELF=%~f0"
if /i "%~1"=="/repair" goto repair

echo Checking the Wi-Fi adapter...
echo.
set "MODE=check"
call :ps
echo.
set "OK="
set /p "OK=Repair the Wi-Fi adapter now? (Y/N): "
if /i not "%OK%"=="Y" (
    echo No changes were made.
    goto done
)
net session >nul 2>&1
if not errorlevel 1 goto repair
echo Repairing needs administrator rights. Requesting them...
powershell -NoProfile -Command "try { Start-Process -FilePath $env:SELF -ArgumentList '/repair' -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
if errorlevel 1 (
    echo Administrator rights were not granted. No changes were made.
    goto done
)
echo The repair continues in a new window.
timeout /t 3 >nul
exit /b 0

:repair
net session >nul 2>&1
if errorlevel 1 (
    echo Repairing needs administrator rights. Run this file again and choose Y.
    goto done
)
set "MODE=repair"
call :ps

:done
echo.
pause
exit /b

:ps
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath $env:SELF -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
exit /b %errorlevel%

#__PS__#
$ProgressPreference = 'SilentlyContinue'

# ---- Wi-Fi radio (the on/off switch in Windows), via the Windows Runtime API ----
$script:asTask = $null
function Invoke-Await($op, $type) {
    if (-not $script:asTask) {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $script:asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
            $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
    }
    $t = $script:asTask.MakeGenericMethod($type).Invoke($null, @($op))
    [void]$t.Wait(10000)
    $t.Result
}
function Get-WifiRadio {
    try {
        [void][Windows.Devices.Radios.Radio, Windows.System.Devices, ContentType = WindowsRuntime]
        $radios = Invoke-Await ([Windows.Devices.Radios.Radio]::GetRadiosAsync()) ([System.Collections.Generic.IReadOnlyList[Windows.Devices.Radios.Radio]])
        $radios | Where-Object { "$($_.Kind)" -eq 'WiFi' } | Select-Object -First 1
    } catch { $null }
}

# ---- Overall Wi-Fi state ----
function Get-WifiState {
    $r = [ordered]@{ State = ''; Text = ''; Nic = $null; Pnp = $null; Radio = $null; IP = $null; Gateway = $null; Network = $null }
    $nic = Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue |
        Where-Object { $_.NdisPhysicalMedium -eq 9 -and $_.HardwareInterface -and -not $_.Virtual } | Select-Object -First 1
    if ($nic) { $pnp = Get-PnpDevice -InstanceId $nic.PnPDeviceID -ErrorAction SilentlyContinue }
    else {
        $pnp = Get-PnpDevice -Class Net -ErrorAction SilentlyContinue |
            Where-Object { $_.FriendlyName -match 'Wi-?Fi|Wireless|WLAN|802\.11' -and $_.FriendlyName -notmatch 'Virtual|Direct' } |
            Sort-Object @{ e = { "$($_.Status)" -eq 'Unknown' } } | Select-Object -First 1
    }
    $radio = Get-WifiRadio
    $r.Nic = $nic; $r.Pnp = $pnp; $r.Radio = $radio
    $problem = "$($pnp.Problem)"

    if (-not $nic -and -not $pnp) { $r.State = 'Missing'; $r.Text = 'No Wi-Fi adapter found. It may have crashed and disappeared from Windows.' }
    elseif ($pnp -and "$($pnp.Status)" -eq 'Unknown') { $r.State = 'Missing'; $r.Text = 'The Wi-Fi adapter is not detected by Windows (it may have crashed).' }
    elseif (($nic -and "$($nic.Status)" -eq 'Disabled') -or $problem -match 'DISABLED|^22$') { $r.State = 'Disabled'; $r.Text = 'The Wi-Fi adapter is disabled.' }
    elseif ($pnp -and "$($pnp.Status)" -ne 'OK') { $r.State = 'Error'; $r.Text = "Windows reports a problem with the Wi-Fi adapter ($problem)." }
    elseif (-not $nic) { $r.State = 'Error'; $r.Text = 'The Wi-Fi driver is loaded, but the Wi-Fi connection is missing.' }
    elseif ($radio -and "$($radio.State)" -ne 'On') { $r.State = 'RadioOff'; $r.Text = 'Wi-Fi is turned off (Wi-Fi switch or airplane mode).' }
    elseif ((Get-Service WlanSvc -ErrorAction SilentlyContinue).Status -ne 'Running') { $r.State = 'ServiceStopped'; $r.Text = 'The Windows Wi-Fi service (WLAN AutoConfig) is not running.' }
    elseif ("$($nic.Status)" -ne 'Up') { $r.State = 'NoNetwork'; $r.Text = 'The adapter is on, but not connected to a Wi-Fi network.' }
    else {
        $cfg = Get-NetIPConfiguration -InterfaceIndex $nic.ifIndex -ErrorAction SilentlyContinue
        $r.Network = (Get-NetConnectionProfile -InterfaceIndex $nic.ifIndex -ErrorAction SilentlyContinue).Name -join ', '
        $r.IP = $cfg.IPv4Address.IPAddress | Where-Object { $_ -notlike '169.254.*' } | Select-Object -First 1
        $r.Gateway = $cfg.IPv4DefaultGateway.NextHop | Select-Object -First 1
        if (-not $r.IP) { $r.State = 'NoIP'; $r.Text = 'Connected to Wi-Fi, but the router did not give an IP address.' }
        elseif (-not $r.Gateway) { $r.State = 'NoIP'; $r.Text = 'Connected to Wi-Fi, but there is no router (gateway).' }
        else {
            $reach = Test-Connection -ComputerName $r.Gateway -Count 2 -Quiet -ErrorAction SilentlyContinue
            if (-not $reach) {
                # Some routers ignore ping; a resolved hardware address also proves the router is reachable.
                $n = Get-NetNeighbor -IPAddress $r.Gateway -InterfaceIndex $nic.ifIndex -ErrorAction SilentlyContinue
                $reach = $n -and "$($n.State)" -in 'Reachable', 'Stale', 'Delay', 'Probe', 'Permanent' -and $n.LinkLayerAddress -notmatch '^(00-){5}00$'
            }
            if ($reach) { $r.State = 'OK'; $r.Text = 'Wi-Fi is working.' }
            else { $r.State = 'NoRouter'; $r.Text = 'Connected to Wi-Fi, but the router does not respond.' }
        }
    }
    [pscustomobject]$r
}

function Show-State($s) {
    $color = switch ($s.State) { 'OK' { 'Green' } 'NoNetwork' { 'Yellow' } default { 'Red' } }
    Write-Host ('Result: ' + $s.Text) -ForegroundColor $color
}

# =========================== CHECK ===========================
if ($env:MODE -eq 'check') {
    $s = Get-WifiState
    $name = if ($s.Nic) { $s.Nic.InterfaceDescription } elseif ($s.Pnp) { $s.Pnp.FriendlyName } else { '(not found)' }
    Write-Host ('Adapter      : ' + $name)
    if ($s.Nic) { Write-Host ('Driver       : version {0}, dated {1}' -f $s.Nic.DriverVersionString, $s.Nic.DriverDate) }
    if ($s.Pnp) { Write-Host ('Device state : ' + $s.Pnp.Status) }
    Write-Host ('Wi-Fi switch : ' + $(if ($s.Radio) { $s.Radio.State } else { 'unknown' }))
    Write-Host ('Wi-Fi service: ' + (Get-Service WlanSvc -ErrorAction SilentlyContinue).Status)
    if ($s.Nic) { Write-Host ('Connection   : ' + $s.Nic.Status) }
    if ($s.Network) { Write-Host ('Network      : ' + $s.Network) }
    if ($s.IP) { Write-Host ('IP address   : ' + $s.IP) }
    if ($s.Gateway) { Write-Host ('Router       : ' + $s.Gateway + $(if ($s.State -eq 'OK') { ' (responds)' } else { ' (no response)' })) }
    $inet = Test-Connection -ComputerName 1.1.1.1 -Count 1 -Quiet -ErrorAction SilentlyContinue
    Write-Host ('Internet     : ' + $(if ($inet) { 'OK' } else { 'not reachable' }))

    $providers = @('Microsoft-Windows-WLAN-AutoConfig')
    if ($s.Nic) {
        $svc = (Get-CimInstance Win32_NetworkAdapter -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -eq $s.Nic.PnPDeviceID } | Select-Object -First 1).ServiceName
        if ($svc) { $providers += $svc }
    }
    $events = foreach ($p in $providers) {
        try { Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = $p; Level = 1, 2, 3; StartTime = (Get-Date).AddDays(-7) } -ErrorAction Stop } catch { }
    }
    $events = @($events | Sort-Object TimeCreated -Descending)
    Write-Host ''
    if ($events.Count) {
        Write-Host ('Wi-Fi problems logged by Windows in the last 7 days: ' + $events.Count) -ForegroundColor Yellow
        $events | Select-Object -First 5 | ForEach-Object { Write-Host ('  {0:yyyy-MM-dd HH:mm}  {1}' -f $_.TimeCreated, (($_.Message -split "`r?`n")[0])) }
    } else { Write-Host 'No Wi-Fi problems logged by Windows in the last 7 days.' }
    Write-Host ''
    Show-State $s
    if ($s.State -eq 'NoNetwork') { Write-Host 'If no networks show up in the Wi-Fi menu (Windows+A), the adapter has probably crashed: repair it.' }
    elseif ($s.State -ne 'OK') { Write-Host 'Recommended: repair the adapter.' }
    exit 0
}

# =========================== REPAIR ===========================
Write-Host '==========================================================='
Write-Host ' REPAIRING WI-FI - each step is tried until Wi-Fi works.'
Write-Host ' Wi-Fi will disconnect for a moment.'
Write-Host '==========================================================='
$vpn = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.InterfaceDescription -match 'AnyConnect|VPN|WireGuard|Forti|GlobalProtect|Pulse|TAP-|OpenVPN|Zscaler' }
if ($vpn) { Write-Host ('Note: your VPN (' + $vpn[0].InterfaceDescription + ') may disconnect and need to reconnect.') -ForegroundColor Yellow }
Write-Host ''

function Wait-Wifi([int]$Seconds = 45) {
    Write-Host -NoNewline '    Waiting for Wi-Fi to reconnect'
    $deadline = (Get-Date).AddSeconds($Seconds)
    do {
        Start-Sleep -Seconds 3
        Write-Host -NoNewline '.'
        $st = Get-WifiState
        if ($st.State -eq 'OK') { break }
    } while ((Get-Date) -lt $deadline)
    Write-Host ''
    $st
}

$s = Get-WifiState
$steps = @(
    @{ Title = 'Turning the Wi-Fi switch on'; When = { $s.State -eq 'RadioOff' }; Do = {
        [void](Invoke-Await ([Windows.Devices.Radios.Radio]::RequestAccessAsync()) ([Windows.Devices.Radios.RadioAccessStatus]))
        $res = Invoke-Await ($s.Radio.SetStateAsync([Windows.Devices.Radios.RadioState]::On)) ([Windows.Devices.Radios.RadioAccessStatus])
        if ("$res" -ne 'Allowed') { throw "Windows did not allow it ($res). Turn Wi-Fi on in the Wi-Fi menu (Windows+A)." } } }
    @{ Title = 'Restarting the Windows Wi-Fi service (WLAN AutoConfig)'; When = { $true }; Do = {
        Restart-Service -Name WlanSvc -Force -ErrorAction Stop } }
    @{ Title = 'Turning the Wi-Fi adapter off and on'; When = { [bool]$s.Nic -or [bool]$s.Pnp }; Do = {
        if ($s.Nic) {
            if ("$($s.Nic.Status)" -ne 'Disabled') { Disable-NetAdapter -Name $s.Nic.Name -IncludeHidden -Confirm:$false -ErrorAction Stop; Start-Sleep -Seconds 5 }
            Enable-NetAdapter -Name $s.Nic.Name -IncludeHidden -Confirm:$false -ErrorAction Stop
        } else {
            $out = pnputil /enable-device "$($s.Pnp.InstanceId)" 2>&1
            if ($LASTEXITCODE -ne 0) { throw ($out | Select-Object -Last 1) }
        } } }
    @{ Title = 'Restarting the Wi-Fi driver'; When = { [bool]$s.Pnp }; Do = {
        $out = pnputil /restart-device "$($s.Pnp.InstanceId)" 2>&1
        if ($LASTEXITCODE -eq 3010) { throw 'Windows needs a restart to finish this step.' }
        if ($LASTEXITCODE -ne 0) { throw ($out | Select-Object -Last 1) } } }
    @{ Title = 'Searching for the Wi-Fi adapter again (scan for hardware changes)'; When = { $true }; Do = {
        $out = pnputil /scan-devices 2>&1
        if ($LASTEXITCODE -ne 0) { throw ($out | Select-Object -Last 1) } } }
)

$n = 0
foreach ($step in $steps) {
    if (-not (& $step.When)) { continue }
    $n++
    Write-Host ('[{0}] {1}...' -f $n, $step.Title)
    try { & $step.Do } catch { Write-Host ('    Could not do this step: ' + $_.Exception.Message) -ForegroundColor Yellow }
    $s = Wait-Wifi
    if ($s.State -eq 'OK') {
        Write-Host ''
        Write-Host ('Wi-Fi is working again' + $(if ($s.Network) { ' (connected to ' + $s.Network + ').' } else { '.' })) -ForegroundColor Green
        exit 0
    }
    Write-Host ('    Not fixed yet: ' + $s.Text)
}

Write-Host ''
Show-State $s
if ($s.State -eq 'NoNetwork') {
    Write-Host 'The adapter works again, but is not connected. Open the Wi-Fi menu (Windows+A) and choose a network.'
    Write-Host 'If no networks show up, restart the computer.'
} else {
    Write-Host 'The adapter could not be repaired without a restart. Please restart the computer.' -ForegroundColor Yellow
}
if ($s.Nic) {
    Write-Host ''
    Write-Host ('If this happens often, update the Wi-Fi driver (yours is version {0}, dated {1:yyyy-MM-dd}).' -f $s.Nic.DriverVersionString, $s.Nic.DriverDate)
    Write-Host "Use your PC maker's support app or website, or Settings > Windows Update > Advanced options > Optional updates."
}
exit 1
