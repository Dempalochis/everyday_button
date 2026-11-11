. "$PSScriptRoot\Workday-Config.ps1"

function New-WorkdayActionResult {
    param([ValidateSet('Ready', 'Skipped', 'Warning')][string]$Status = 'Ready', [string]$Message = 'Done')
    return [pscustomobject]@{ Status = $Status; Message = $Message }
}

function Get-WorkdayProgressPath {
    return (Join-Path (Get-WorkdayDataRoot) "$((Get-WorkdayConfiguration).Name)-startup-progress.json")
}

function Get-WorkdayMutexName {
    param([string]$Mode)
    $name = "Local\EverydayButton.$Mode"
    $profile = (Get-WorkdayConfiguration).Name
    if ($profile -ne 'default' -and $Mode -in @('Timer', 'Dashboard', 'EndSession')) { $name += ".$profile" }
    return $name
}

function Write-WorkdayProgress {
    [CmdletBinding()]
    param($Run, [string]$Current, [bool]$Finished = $false)
    if ($Run.Kind -ne 'startup') { return }
    $path = Get-WorkdayProgressPath
    $temporary = "$path.$([guid]::NewGuid().ToString('N')).tmp"
    $state = @{
        RunId = $Run.Id; Started = $Run.Started.ToString('o'); Updated = (Get-Date).ToString('o')
        Current = $Current; CurrentStarted = (Get-Date).ToString('o'); Finished = $Finished
        Results = @($Run.Results.ToArray())
        MaintenancePid = if ($script:WorkdayToolProcesses -and $script:WorkdayToolProcesses['Updates']) {
            $script:WorkdayToolProcesses['Updates'].Process.Id
        } else { $null }
    }
    # The dashboard reads this file every second, so replacing it can briefly collide with
    # that reader. Progress is informational: retry, then warn instead of aborting startup.
    try {
        [IO.File]::WriteAllText($temporary, ($state | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
        for ($attempt = 1; ; $attempt++) {
            try {
                if ([IO.File]::Exists($path)) { [IO.File]::Replace($temporary, $path, [NullString]::Value) }
                else { [IO.File]::Move($temporary, $path) }
                break
            }
            catch [IO.IOException], [UnauthorizedAccessException] {
                if ($attempt -ge 20) { throw }
                Start-Sleep -Milliseconds 50
            }
        }
    }
    catch { Write-Warning "Startup progress could not be updated: $($_.Exception.Message)" }
    finally { if ([IO.File]::Exists($temporary)) { try { [IO.File]::Delete($temporary) } catch { } } }
}

function New-WorkdayRun {
    param([string]$Kind = 'startup')
    $config = Get-WorkdayConfiguration
    $root = Join-Path (Get-WorkdayDataRoot) 'logs'
    [void][IO.Directory]::CreateDirectory($root)
    $runId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N')
    $cutoff = (Get-Date).AddDays(-$config.Logging.RetentionDays)
    Get-ChildItem -LiteralPath $root -File | Where-Object {
        $_.LastWriteTime -lt $cutoff -and $_.Name -match '^\d{8}-\d{6}-[a-f0-9]+-'
    } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -ErrorAction Stop }
    $run = [pscustomobject]@{
        Id = $runId; Kind = $Kind; Profile = $config.Name
        Started = Get-Date; Clock = [Diagnostics.Stopwatch]::StartNew()
        CsvPath = Join-Path $root "$runId-$Kind.steps.csv"
        TranscriptPath = Join-Path $root "$runId-$Kind.transcript.txt"
        TranscriptStarted = $false
        Results = [Collections.Generic.List[object]]::new()
    }
    if ($config.Logging.Transcript) {
        Start-Transcript -LiteralPath $run.TranscriptPath -ErrorAction Stop | Out-Host
        $run.TranscriptStarted = $true
    }
    Write-WorkdayProgress -Run $run -Current 'Starting procedure'
    return $run
}

function Enable-WorkdaySpinner {
    $script:WorkdaySpinnerEnabled = ($Host.Name -eq 'ConsoleHost') -and -not [Console]::IsOutputRedirected
}

function Start-WorkdaySpinner {
    param([string]$Label, [int]$DelayMilliseconds = 700)
    if (-not $script:WorkdaySpinnerEnabled) { return $null }
    try {
        if (-not ('EverydayButton.ConsoleSpinner' -as [type])) { Add-Type -Path "$PSScriptRoot\Workday-Desktop.cs" }
        return [EverydayButton.ConsoleSpinner]::new($Label, $DelayMilliseconds)
    }
    catch {
        Write-Verbose "Progress indicator unavailable: $($_.Exception.Message)"
        return $null
    }
}

function Invoke-WorkdayStep {
    param($Run, [string]$Name, [scriptblock]$Action, [bool]$Enabled = $true)
    $started = Get-Date
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $status = 'Skipped'
    $message = 'Disabled in this profile.'
    Write-Host "`n>> $Name" -ForegroundColor Cyan
    Write-WorkdayProgress -Run $Run -Current $Name
    if ($Enabled) {
        $spinner = Start-WorkdaySpinner -Label "$Name in progress..."
        try {
            $output = @(& $Action)
            $actionResults = @($output | Where-Object { $_ -and $_.PSObject.Properties['Status'] -and $_.PSObject.Properties['Message'] })
            $status = 'Ready'
            $message = 'Done'
            if ($actionResults.Count -gt 0) {
                $status = if (@($actionResults | Where-Object Status -eq 'Failed').Count) { 'Failed' }
                    elseif (@($actionResults | Where-Object Status -eq 'Warning').Count) { 'Warning' }
                    elseif (@($actionResults | Where-Object Status -ne 'Skipped').Count) { 'Ready' } else { 'Skipped' }
                $message = ($actionResults.Message -join '; ')
            }
        }
        catch { $status = 'Failed'; $message = $_.Exception.Message }
        finally { if ($spinner) { $spinner.Dispose() } }
    }
    $clock.Stop()
    return (Save-WorkdayStepResult -Run $Run -Name $Name -Status $status -Message $message `
        -Started $started -DurationMs $clock.Elapsed.TotalMilliseconds)
}

function Save-WorkdayStepResult {
    param($Run, [string]$Name, [string]$Status, [string]$Message, [datetime]$Started, [double]$DurationMs)
    $result = [pscustomobject]@{
        RunId = $Run.Id; Profile = $Run.Profile; Name = $Name
        Status = $Status; Message = $Message
        Started = $Started.ToString('o')
        DurationMs = [math]::Round($DurationMs, 1)
    }
    $result | Export-Csv -LiteralPath $Run.CsvPath -NoTypeInformation -Append -Encoding UTF8
    $Run.Results.Add($result)
    Write-WorkdayProgress -Run $Run -Current "$Name - $Status"
    $color = if ($Status -eq 'Failed') { 'Red' } elseif ($Status -eq 'Warning') { 'Yellow' } else { 'Gray' }
    Write-Host "[$Status] $Name ($($result.DurationMs) ms): $Message" -ForegroundColor $color
    return $result
}

function Complete-WorkdayRun {
    param($Run)
    $Run.Clock.Stop()
    try {
        $status = if (@($Run.Results | Where-Object Status -EQ 'Failed').Count) { 'Failed' }
            elseif (@($Run.Results | Where-Object Status -EQ 'Warning').Count) { 'Warning' } else { 'Ready' }
        $null = Save-WorkdayStepResult -Run $Run -Name Total -Status $status -Message 'Entire run' `
            -Started $Run.Started -DurationMs $Run.Clock.Elapsed.TotalMilliseconds
        Write-Host "`nTotal: $([math]::Round($Run.Clock.Elapsed.TotalSeconds, 2)) seconds. Timing CSV: $($Run.CsvPath)"
        Write-WorkdayProgress -Run $Run -Current 'Startup finished' -Finished $true
    }
    finally {
        if ($Run.TranscriptStarted) { Stop-Transcript -ErrorAction Stop | Out-Host; $Run.TranscriptStarted = $false }
    }
}

function Test-WorkdayDue {
    param([string]$Key, [int]$Days, [datetime]$Now = [datetime]::UtcNow)
    $path = Join-Path (Get-WorkdayDataRoot) 'maintenance-state.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $true }
    $state = Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $property = $state.PSObject.Properties[$Key]
    if (-not $property) { return $true }
    $last = [datetime]::Parse($property.Value, [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
    if ($last -gt $Now) { throw "Maintenance timestamp for $Key is in the future. Inspect $path." }
    return (($Now.ToUniversalTime() - $last).TotalDays -ge $Days)
}

function Set-WorkdayLastChecked {
    param([string]$Key, [datetime]$Now = [datetime]::UtcNow)
    $root = Get-WorkdayDataRoot
    [void][IO.Directory]::CreateDirectory($root)
    $path = Join-Path $root 'maintenance-state.json'
    $state = @{}
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $existing = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop
        foreach ($property in $existing.PSObject.Properties) { $state[$property.Name] = $property.Value }
    }
    $state[$Key] = $Now.ToUniversalTime().ToString('o')
    $temporary = "$path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temporary, ($state | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination $path -Force -ErrorAction Stop
    }
    finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary } }
}
