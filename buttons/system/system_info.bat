@echo off
setlocal
title System info
echo Collecting system information...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
echo.
pause
exit /b

#__PS__#
$cs   = Get-CimInstance Win32_ComputerSystem
$os   = Get-CimInstance Win32_OperatingSystem
$bios = Get-CimInstance Win32_BIOS
$cpu  = Get-CimInstance Win32_Processor | Select-Object -First 1
$gpus = Get-CimInstance Win32_VideoController
$reg  = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$up   = (Get-Date) - $os.LastBootUpTime
$ramTotal = $cs.TotalPhysicalMemory / 1GB
$ramFree  = $os.FreePhysicalMemory * 1KB / 1GB

$lines = @(
    'SYSTEM INFORMATION  -  ' + (Get-Date -Format 'yyyy-MM-dd HH:mm')
    ''
    'Computer name : ' + $env:COMPUTERNAME
    'User          : ' + $env:USERDOMAIN + '\' + $env:USERNAME
    'Manufacturer  : ' + $cs.Manufacturer
    'Model         : ' + $cs.Model
    'Serial number : ' + $bios.SerialNumber
    'BIOS version  : ' + $bios.SMBIOSBIOSVersion
    ''
    'Windows       : ' + $os.Caption + ' ' + $reg.DisplayVersion + ' (build ' + $os.BuildNumber + '.' + $reg.UBR + ')'
    'Installed on  : ' + $os.InstallDate.ToString('yyyy-MM-dd')
    'Last restart  : ' + $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm') + ('  ({0} days {1} hours ago)' -f $up.Days, $up.Hours)
    ''
    'Processor     : ' + $cpu.Name.Trim() + (' ({0} cores, {1} threads)' -f $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
    'Memory (RAM)  : ' + ('{0:N1} GB total, {1:N1} GB in use' -f $ramTotal, ($ramTotal - $ramFree))
    'Graphics      : ' + (($gpus | ForEach-Object Name) -join ', ')
    ''
    'Disks:'
)
foreach ($d in Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3') {
    $lines += ('  {0}  {1,8:N1} GB free of {2,8:N1} GB' -f $d.DeviceID, ($d.FreeSpace / 1GB), ($d.Size / 1GB))
}
$lines += ''
$lines += 'Network:'
foreach ($c in Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4DefaultGateway }) {
    $lines += ('  {0}: {1}  (MAC {2})' -f $c.InterfaceAlias, (($c.IPv4Address.IPAddress) -join ', '), $c.NetAdapter.MacAddress)
}

$lines | ForEach-Object { Write-Host $_ }
$file = Join-Path ([Environment]::GetFolderPath('Desktop')) ('system_info_' + (Get-Date -Format 'yyyy-MM-dd_HHmm') + '.txt')
$lines | Set-Content -LiteralPath $file -Encoding UTF8
Write-Host ''
Write-Host ('Saved to: ' + $file) -ForegroundColor Green
