function Set-WorkdayMute {
    if (-not ('EverydayButton.Audio' -as [type])) {
        Add-Type -Path "$PSScriptRoot\Workday-Audio.cs"
    }
    [EverydayButton.Audio]::MuteDefaultPlayback()
    return (New-WorkdayActionResult -Message 'Default output devices muted; their previous volume levels were preserved.')
}

function Test-WorkdayToolRunning {
    param([ValidateSet('Timer', 'Dashboard', 'Updates')][string]$Mode)
    try {
        $mutex = [Threading.Mutex]::OpenExisting((Get-WorkdayMutexName -Mode $Mode))
        $mutex.Dispose()
        return $true
    }
    catch [Threading.WaitHandleCannotBeOpenedException] { return $false }
}

function Start-WorkdayTool {
    param([ValidateSet('Timer', 'Dashboard', 'Updates')][string]$Mode, [string]$TaskPath)

    if (Test-WorkdayToolRunning -Mode $Mode) {
        return (New-WorkdayActionResult -Status Skipped -Message "$Mode is already open; leaving it unchanged.")
    }
    $hostPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = '-NoProfile -STA -ExecutionPolicy Bypass -File '
    $style = 'Hidden'
    if ($Mode -eq 'Updates') {
        $arguments += "`"$PSScriptRoot\Workday-Maintenance.ps1`""
        $style = 'Minimized'
    }
    else {
        $arguments += "`"$PSScriptRoot\Workday-Tools.ps1`" -Mode $Mode"
    }
    $arguments += " -ConfigPath `"$((Get-WorkdayConfiguration).Runtime.ConfigPath)`""
    if ($Mode -eq 'Timer' -and $TaskPath) { $arguments += " -TaskPath `"$TaskPath`"" }
    $launchedAt = (Get-Date).AddSeconds(-1)
    $process = Start-Process -FilePath $hostPath -ArgumentList $arguments -WindowStyle $style -PassThru
    # Windows PowerShell needs a cached handle to retain fast-exiting child exit codes.
    $null = $process.Handle
    if (-not $script:WorkdayToolProcesses) { $script:WorkdayToolProcesses = @{} }
    $script:WorkdayToolProcesses[$Mode] = [pscustomobject]@{ Process = $process; Started = $launchedAt }
    if ($process.WaitForExit(500) -and $process.ExitCode -ne 0) {
        throw "$Mode failed to launch (exit code $($process.ExitCode))."
    }
    return (New-WorkdayActionResult -Message "$Mode launched separately; background completion/errors are recorded in its own log.")
}

function Invoke-DefenderCommand {
    param([ValidateSet('Get-MpComputerStatus', 'Update-MpSignature')][string]$Name)

    $command = Get-Command -Name "Defender\$Name" -ErrorAction Stop
    & $command -ErrorAction Stop
}

function Update-DefenderDefinitions {
    if (-not (Get-Command 'Defender\Update-MpSignature' -ErrorAction SilentlyContinue)) {
        throw 'Microsoft Defender update commands are unavailable. Use Windows Security or your organization''s antivirus tools.'
    }
    $status = Invoke-DefenderCommand -Name 'Get-MpComputerStatus'
    if (-not $status.AntivirusEnabled) {
        throw 'Microsoft Defender antivirus is inactive. Use your active antivirus provider for security updates.'
    }
    Invoke-DefenderCommand -Name 'Update-MpSignature' | Out-Host
    $status = Invoke-DefenderCommand -Name 'Get-MpComputerStatus'
    Write-Host "Defender definitions: $($status.AntivirusSignatureVersion); updated $($status.AntivirusSignatureLastUpdated)."
}

function Get-PendingWindowsUpdates {
    $session = $null
    $searcher = $null
    $result = $null
    try {
        $session = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        $result = $searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
        if ([int]$result.ResultCode -ne 2) {
            throw "Windows Update search did not fully succeed (result code $($result.ResultCode))."
        }
        foreach ($update in $result.Updates) {
            [pscustomobject]@{ Title = $update.Title }
        }
    }
    finally {
        foreach ($item in @($result, $searcher, $session)) {
            if ($null -ne $item -and [Runtime.InteropServices.Marshal]::IsComObject($item)) {
                [void][Runtime.InteropServices.Marshal]::ReleaseComObject($item)
            }
        }
    }
}

function Test-WorkdayPackageUpdate {
    param([string]$PackageId)
    $winget = Get-Command winget -ErrorAction Stop
    # Unlike "upgrade --id", "list --id" only reports versions; it never installs.
    & $winget.Source list --id $PackageId --exact --source winget --accept-source-agreements --disable-interactivity | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$PackageId version check failed (exit code $LASTEXITCODE)." }
    return (New-WorkdayActionResult -Message "$PackageId versions checked; review this transcript's WinGet table for available updates. Installation is manual.")
}

function Get-WorkdayConnectivityFlags {
    $manager = $null
    try {
        $type = [type]::GetTypeFromCLSID([guid]'DCB00C01-570F-4A9B-8D69-199FDBA5723B')
        $manager = [Activator]::CreateInstance($type)
        return [int]$manager.GetConnectivity()
    }
    finally {
        if ($manager -and [Runtime.InteropServices.Marshal]::IsComObject($manager)) {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($manager)
        }
    }
}

function Get-WorkdayNetworkState {
    try {
        $flags = Get-WorkdayConnectivityFlags
        if (($flags -band 0x440) -ne 0) { return [pscustomobject]@{ State = 'Online'; Message = 'Windows reports Internet access.' } }
        $state = if ($flags -eq 0) { 'Offline' } else { 'Limited' }
        return [pscustomobject]@{
            State = $state
            Message = "$state connectivity: Windows does not report Internet access; rerun maintenance when online."
        }
    }
    catch {
        return [pscustomobject]@{ State = 'Unknown'; Message = "Connectivity could not be determined: $($_.Exception.Message). Normal command errors remain visible." }
    }
}

function Invoke-WorkdayMaintenanceCheck {
    param([string]$Key, [int]$Days, [scriptblock]$Action, [switch]$Force, [string]$SkipReason)
    if (-not $Force -and -not (Test-WorkdayDue -Key $Key -Days $Days)) {
        return (New-WorkdayActionResult -Status Skipped -Message "$Key was checked within the last $Days day(s).")
    }
    if ($SkipReason) { return (New-WorkdayActionResult -Status Skipped -Message $SkipReason) }
    $result = @(& $Action)
    if (@($result | Where-Object { $_ -and $_.PSObject.Properties['Status'] -and $_.Status -ne 'Ready' }).Count -eq 0) {
        Set-WorkdayLastChecked -Key $Key
    }
    return $result
}

function Invoke-WorkdayMaintenance {
    param([switch]$InstallUpdates)
    $created = $false
    $mutex = [Threading.Mutex]::new($false, 'Local\EverydayButton.Maintenance', [ref]$created)
    if (-not $created) { $mutex.Dispose(); Write-Host 'Maintenance is already running.'; return 0 }
    $run = $null
    try {
        $config = Get-WorkdayConfiguration
        $settings = $config.Maintenance
        $run = New-WorkdayRun -Kind maintenance
        Write-Host 'Windows updates are check-only; no restart is requested. Docker/Ollama installation requires explicit Maintenance mode.'
        $network = @{ Snapshot = $null }
        $networkRequired = $settings.Docker -or $settings.Ollama -or $settings.Copilot -or $settings.Defender -or $settings.Windows
        $null = Invoke-WorkdayStep -Run $run -Name 'Network preflight' -Enabled ($networkRequired -and $settings.SkipWhenOffline) -Action {
            $network.Snapshot = Get-WorkdayNetworkState
            $status = if ($network.Snapshot.State -eq 'Online') { 'Ready' } else { 'Warning' }
            New-WorkdayActionResult -Status $status -Message $network.Snapshot.Message
        }
        $networkSkipMessage = ''
        if ($network.Snapshot -and $network.Snapshot.State -in @('Offline', 'Limited')) { $networkSkipMessage = $network.Snapshot.Message }
        foreach ($app in @('Docker', 'Ollama')) {
            $packageId = if ($app -eq 'Docker') { 'Docker.DockerDesktop' } else { 'Ollama.Ollama' }
            $names = if ($app -eq 'Docker') { @('Docker Desktop', 'com.docker.backend', 'dockerd') } else { @('ollama', 'ollama app') }
            $packageAction = {
                if ($InstallUpdates) { Update-WorkdayApp -PackageId $packageId -ProcessNames $names }
                else { Test-WorkdayPackageUpdate -PackageId $packageId }
            }
            $dueAction = {
                Invoke-WorkdayMaintenanceCheck -Key $packageId -Days $settings.CheckIntervalDays -Action $packageAction -Force:$InstallUpdates -SkipReason $networkSkipMessage
            }
            $null = Invoke-WorkdayStep -Run $run -Name $packageId -Enabled $settings[$app] -Action $dueAction
        }
        $null = Invoke-WorkdayStep -Run $run -Name 'Copilot update' -Enabled $settings.Copilot -Action {
            Invoke-WorkdayMaintenanceCheck -Key Copilot -Days $settings.CheckIntervalDays -Force:$InstallUpdates -SkipReason $networkSkipMessage -Action { Update-Copilot }
        }
        $null = Invoke-WorkdayStep -Run $run -Name 'Defender definitions' -Enabled $settings.Defender -Action {
            Invoke-WorkdayMaintenanceCheck -Key Defender -Days $settings.WindowsIntervalDays -SkipReason $networkSkipMessage -Action { Update-DefenderDefinitions }
        }
        $null = Invoke-WorkdayStep -Run $run -Name 'Windows Update check' -Enabled $settings.Windows -Action {
            Invoke-WorkdayMaintenanceCheck -Key Windows -Days $settings.WindowsIntervalDays -SkipReason $networkSkipMessage -Action {
                if ($settings.OpenSettings) { Start-Process 'ms-settings:windowsupdate' | Out-Null }
                $updates = @(Get-PendingWindowsUpdates)
                foreach ($update in $updates) { Write-Host "Available: $($update.Title)" }
                New-WorkdayActionResult -Message "$($updates.Count) Windows/software updates found; none installed."
            }
        }
        if (@($run.Results | Where-Object Status -EQ 'Failed').Count) { return 1 }
        return 0
    }
    finally { if ($run) { Complete-WorkdayRun -Run $run }; $mutex.Dispose() }
}

function Get-WorkdayHealth {
    $config = Get-WorkdayConfiguration
    $messages = [Collections.Generic.List[string]]::new()
    $warning = $false
    try {
        $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:SystemRoot))
        $free = [math]::Round($drive.AvailableFreeSpace / 1GB, 1)
        $messages.Add("System disk: $free GiB free")
        if ($free -lt $config.Health.MinimumFreeGB) { $warning = $true; $messages.Add('LOW DISK SPACE') }
    }
    catch { $warning = $true; $messages.Add("Disk unavailable: $($_.Exception.Message)") }
    try {
        $os = Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 5 -ErrorAction Stop
        $days = [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalDays, 1)
        $messages.Add("Uptime: $days days")
        if ($days -ge $config.Health.UptimeWarningDays) { $warning = $true }
    }
    catch { $warning = $true; $messages.Add("Uptime unavailable: $($_.Exception.Message)") }
    try {
        $pending = $false
        foreach ($key in @(
            'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired',
            'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
        )) { if (Test-Path -LiteralPath $key -ErrorAction Stop) { $pending = $true } }
        $session = Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction Stop
        if ($session.PendingFileRenameOperations) { $pending = $true }
        if ($pending) { $warning = $true; $messages.Add('Reboot: pending') }
        else { $messages.Add('Reboot: no standard pending flags detected') }
    }
    catch { $warning = $true; $messages.Add("Reboot state unknown: $($_.Exception.Message)") }
    $status = if ($warning) { 'Warning' } else { 'Ready' }
    return (New-WorkdayActionResult -Status $status -Message ($messages -join ' | '))
}
