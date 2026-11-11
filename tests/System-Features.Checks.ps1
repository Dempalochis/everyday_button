$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Workday-System.ps1"
. "$PSScriptRoot\..\Workday-Metrics.ps1"
. "$PSScriptRoot\..\Workday-Tools.ps1"
. "$PSScriptRoot\Test-Helpers.ps1"
Initialize-WorkdayForms
[Windows.Forms.Application]::SetUnhandledExceptionMode('ThrowException')

function Assert {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-Throws {
    param([scriptblock]$Action, [string]$Pattern)
    $caught = $false
    try { & $Action } catch {
        $caught = $true
        Assert ($_.Exception.Message -like $Pattern) "Unexpected error: $($_.Exception.Message)"
    }
    Assert $caught "Expected an error matching: $Pattern"
}

$fixture = New-WorkdayTestFixture
try {
    & {
        function Test-WorkdayToolRunning { return $true }
        function Start-Process { throw 'Already open tools must not be relaunched.' }
        Start-WorkdayTool -Mode Timer
        Start-WorkdayTool -Mode Dashboard
        Start-WorkdayTool -Mode Updates
    }

    & {
        function Test-WorkdayToolRunning { return $false }
        function Start-Process {
            param($FilePath, $ArgumentList, $WindowStyle)
            $script:toolArguments = $ArgumentList
            $script:toolStyle = $WindowStyle
            $process = [pscustomobject]@{ ExitCode = 0 }
            $process | Add-Member ScriptMethod WaitForExit { param($Timeout); return $false }
            return $process
        }
        Start-WorkdayTool -Mode Timer
        Assert ($script:toolArguments -like '*Workday-Tools.ps1" -Mode Timer -ConfigPath *') 'Timer was not launched with its profile in its own process.'
        Assert ($script:toolStyle -eq 'Hidden') 'Timer console was not hidden.'
        Start-WorkdayTool -Mode Updates
        Assert ($script:toolArguments -like '*Workday-Maintenance.ps1" -ConfigPath *') 'Maintenance script was not selected with its profile.'
        Assert ($script:toolStyle -eq 'Minimized') 'Maintenance was not launched minimized.'
    }

    & {
        $settings = (Get-WorkdayConfiguration).Maintenance
        $settings.Docker = $false
        $settings.Ollama = $false
        $settings.Copilot = $false
        $settings.OpenSettings = $true
        function Get-Command { return $true }
        $script:defenderCalls = 0
        function Invoke-DefenderCommand {
            param($Name)
            if ($Name -eq 'Update-MpSignature') { $script:defenderCalls++; return }
            return @{ AntivirusEnabled = $true; AntivirusSignatureVersion = 'test'; AntivirusSignatureLastUpdated = 'test' }
        }
        Update-DefenderDefinitions
        Assert ($script:defenderCalls -eq 1) 'Defender definitions were not requested.'
        function Invoke-DefenderCommand { throw 'Access denied' }
        Assert-Throws { Update-DefenderDefinitions } '*Access denied*'
        function Invoke-DefenderCommand { return @{ AntivirusEnabled = $false } }
        Assert-Throws { Update-DefenderDefinitions } '*inactive*'
    }

    & {
        $script:searchResult = [pscustomobject]@{
            ResultCode = 2
            Updates    = @([pscustomobject]@{ Title = 'Test security update' })
        }
        $script:searcher = New-Object PSObject
        $script:searcher | Add-Member ScriptMethod Search {
            param($Criteria)
            $script:searchCriteria = $Criteria
            return $script:searchResult
        }
        $script:updateSession = New-Object PSObject
        $script:updateSession | Add-Member ScriptMethod CreateUpdateSearcher { return $script:searcher }
        function New-Object { return $script:updateSession }
        $updates = @(Get-PendingWindowsUpdates)
        Assert ($updates.Count -eq 1 -and $updates[0].Title -eq 'Test security update') 'Update search lost its results.'
        Assert ($script:searchCriteria -eq "IsInstalled=0 and IsHidden=0 and Type='Software'") 'Search included installed or hidden updates.'
        $script:searchResult.ResultCode = 3
        Assert-Throws { Get-PendingWindowsUpdates } '*did not fully succeed*'
    }

    & {
        $script:maintenanceCalls = [Collections.Generic.List[string]]::new()
        function Get-WorkdayNetworkState { return @{ State = 'Online'; Message = 'Test online state' } }
        function Start-Process { param($FilePath); $script:maintenanceCalls.Add($FilePath) }
        function Update-DefenderDefinitions { $script:maintenanceCalls.Add('defender'); throw 'Access denied' }
        function Get-PendingWindowsUpdates { $script:maintenanceCalls.Add('search'); return @() }
        Assert ((Invoke-WorkdayMaintenance) -eq 1) 'Restricted security updates were reported as successful.'
        Assert (($script:maintenanceCalls -join ',') -eq 'defender,ms-settings:windowsupdate,search') 'A failed Defender update stopped Windows update checking.'
    }

    & {
        $samples = @(
            @{ Name = 'pid_1_luid_0x00000000_0x1234_phys_0_eng_0_engtype_3D'; UtilizationPercentage = 30 }
            @{ Name = 'pid_2_luid_0x00000000_0x1234_phys_0_eng_0_engtype_3D'; UtilizationPercentage = 40 }
            @{ Name = 'pid_1_luid_0x00000000_0x1234_phys_0_eng_1_engtype_Copy'; UtilizationPercentage = 50 }
            @{ Name = 'pid_3_luid_0x00000000_0x5678_phys_0_eng_0_engtype_3D'; UtilizationPercentage = 120 }
        )
        $loads = @(Get-GpuLoads -Samples $samples)
        Assert ($loads.Count -eq 2) 'GPU adapters were combined.'
        Assert ($loads[0].Percent -eq 70) 'GPU load did not sum processes on one engine and select the busiest engine.'
        Assert ($loads[1].Percent -eq 100) 'GPU transient utilization was not capped.'
        Assert (@(Get-GpuLoads -Samples @()).Count -eq 0) 'Missing GPU counters were reported as zero load.'
    }

    & {
        function Read-PerformanceData {
            param($ClassName)
            switch ($ClassName) {
                'Win32_PerfFormattedData_PerfOS_Processor' { return @{ PercentProcessorTime = 0 } }
                'Win32_OperatingSystem' { return @{ TotalVisibleMemorySize = 8MB; FreePhysicalMemory = 2MB } }
                'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine' { throw 'GPU counters restricted' }
                'Win32_PerfFormattedData_PerfDisk_PhysicalDisk' { return @{ PercentIdleTime = 70; DiskReadBytesPersec = 2MB; DiskWriteBytesPersec = 1MB } }
                'Win32_LogicalDisk' { return @{ DeviceID = 'C:'; Size = 100GB; FreeSpace = 25GB } }
                'Win32_PerfFormattedData_PerfProc_Process' {
                    return @(
                        @{ Name = 'example#1'; IDProcess = 123; PercentProcessorTime = [Environment]::ProcessorCount * 25; WorkingSetPrivate = 20MB }
                        @{ Name = 'Idle'; IDProcess = 0; PercentProcessorTime = 0; WorkingSetPrivate = 0 }
                    )
                }
            }
        }
        $snapshot = Get-SystemSnapshot
        Assert ($snapshot.Cpu -eq 0) 'Idle CPU was confused with unavailable CPU.'
        Assert ($snapshot.Ram.Percent -eq 75 -and $snapshot.Ram.UsedGB -eq 6) 'RAM units or usage were incorrect.'
        Assert ($snapshot.Disk.ActivePercent -eq 30 -and $snapshot.Disk.ReadMBps -eq 2) 'Disk counters were incorrect.'
        Assert ($snapshot.Drives[0].UsedPercent -eq 75) 'Storage capacity was incorrect.'
        Assert ($snapshot.Processes.Count -eq 1 -and $snapshot.Processes[0].CpuPercent -eq 25) 'Per-process CPU was not normalized.'
        Assert ($snapshot.Processes[0].PrivateMB -eq 20) 'Per-process private working set was incorrect.'
        Assert ($snapshot.Gpus.Count -eq 0 -and $snapshot.Errors[0] -like '*GPU counters restricted*') 'Restricted counters were silently replaced.'

        $dashboard = New-PerformanceDashboardForm
        try {
            Show-DashboardSnapshot -State $dashboard.Tag -Snapshot $snapshot
            Assert ($dashboard.Tag.Summary.Text -like '*CPU: 0%*') 'Dashboard lost idle CPU.'
            Assert ($dashboard.Tag.Summary.Text -like '*GPU busiest engine: Unavailable*') 'Dashboard hid unavailable GPU data.'
            Assert ($dashboard.Tag.Errors.Text -like '*GPU counters restricted*') 'Dashboard did not explain restricted metrics.'
            Assert ($dashboard.Tag.Grid.DataSource.Rows.Count -eq 1) 'Process table did not contain running tasks.'
        } finally { $dashboard.Tag.Pulse.Dispose(); $dashboard.Dispose() }
    }

    (Get-WorkdayConfiguration).AI.Synthetic = $true
    $timer = New-FocusTimerForm
    try {
        $timer.Show()
        [Windows.Forms.Application]::DoEvents()
        $state = $timer.Tag
        Assert (-not $state.Clock.IsRunning -and $state.Countdown.Text -eq '01:00:00') 'Timer started automatically or had the wrong duration.'
        $state.Toggle.PerformClick()
        Assert $state.Clock.IsRunning 'Start did not start the timer.'
        $state.Toggle.PerformClick()
        Assert (-not $state.Clock.IsRunning) 'Pause did not pause the timer.'
        $state.Reset.PerformClick()
        Assert ($state.Remaining -eq 3600 -and -not $state.Clock.IsRunning) 'Reset did not leave one hour paused.'
        $state.Duration.Value = 15
        Assert ($state.Remaining -eq 3600) 'Editing the duration changed an active block before applying it.'
        $state.ApplyDuration.PerformClick()
        Assert ($state.Remaining -eq 900 -and $state.DurationSeconds -eq 900 -and
            $state.Countdown.Text -eq '00:15:00' -and -not $state.Clock.IsRunning) 'Applying a duration did not reset the timer paused.'
        $state.Toggle.PerformClick()
        $state.Duration.Value = 20
        $state.ApplyDuration.PerformClick()
        Assert ($state.Remaining -eq 1200 -and -not $state.Clock.IsRunning -and -not $state.Started) 'Changing a running block did not reset its session.'
        $timer.WindowState = 'Minimized'
        $state.Remaining = 0.001
        $state.Clock.Start()
        Start-Sleep -Milliseconds 20
        Update-FocusTimer -State $state
        Assert ($state.Remaining -eq 0 -and -not $state.Clock.IsRunning) 'Expired timer kept running.'
        Assert ($state.Countdown.Text -eq '00:00:00') 'Expired timer displayed a negative duration.'
        Assert ($timer.Visible -and $timer.WindowState -eq 'Normal' -and $timer.TopMost) 'Expired timer was not restored above other windows.'
        $state.Reset.PerformClick()
        Assert ($state.Remaining -eq 1200 -and -not $timer.TopMost -and -not $state.Clock.IsRunning) 'Reset lost the adjusted duration or kept the alert on top.'
        $state.Pulse.Stop()
        $morning = [datetime]'2026-11-11T11:59:30'
        $meetings = @(
            @{ Start = '2026-11-11T13:30:00'; End = '2026-11-11T14:00:00'; Time = '13:30-14:00'; Subject = 'Later meeting' }
            @{ Start = '2026-11-11T00:00:00'; End = '2026-11-12T00:00:00'; Time = 'All day'; Subject = 'All-day note' }
            @{ Start = '2026-11-11T11:00:00'; End = '2026-11-11T12:15:00'; Time = '11:00-12:15'; Subject = 'Already started' }
            @{ Start = '2026-11-11T12:30:00'; End = '2026-11-11T13:00:00'; Time = '12:30-13:00'; Subject = 'Next meeting' }
            @{ Start = '2026-11-12T09:00:00'; End = '2026-11-12T10:00:00'; Time = '09:00-10:00'; Subject = 'Tomorrow' }
        )
        $options = Get-FocusTimerEndOptions -Meetings $meetings -Now $morning
        Assert ($options.Lunch -eq $morning.Date.AddHours(12) -and -not $options.DuringLunch -and
            $options.NextMeeting.Subject -eq 'Next meeting') 'Shortcuts did not choose the nearest future timed meeting and noon lunch.'
        $state.Meetings = $meetings
        $state.CalendarLoaded = $true
        $state.CalendarMessage = 'Synthetic test calendar.'
        $state.ScheduleStarted = $false
        Update-FocusTimerSchedule -State $state -Now $morning
        Assert ($state.LunchEnd.Enabled -and $state.MeetingEnd.Enabled -and
            $state.MeetingEnd.Tag -eq [datetime]'2026-11-11T12:30:00') 'Meeting and lunch shortcuts were not available before their start.'
        Assert ($state.Remaining -eq 1200 -and -not $state.Deadline) 'Schedule refresh shortened a custom block without user selection.'
        foreach ($time in @('12:00:00', '12:59:59', '13:00:00')) {
            $now = [datetime]"2026-11-11T$time"
            Update-FocusTimerSchedule -State $state -Now $now
            Assert (-not $state.LunchEnd.Enabled) 'Lunch shortcut offered an end time in the past.'
            $expected = if ($time -eq '13:00:00') { 'Lunch finished*' } else { 'Lunch now*' }
            Assert ($state.LunchEnd.Text -like $expected) 'The full 12:00-13:00 lunch interval was not recognized.'
        }
        Update-FocusTimerSchedule -State $state -Now ([datetime]'2026-11-11T14:00:00')
        Assert (-not $state.MeetingEnd.Enabled -and -not $state.MeetingEnd.Tag) 'A passed or next-day meeting remained selectable.'
        Set-FocusTimerDeadline -State $state -End $options.Lunch -Now $morning
        Assert ($state.Remaining -eq 30 -and $state.Countdown.Text -eq '00:00:30' -and -not $state.Clock.IsRunning) 'A sub-minute shortcut rounded past the meeting/lunch boundary or started immediately.'
        Update-FocusTimer -State $state -Now $options.Lunch.AddSeconds(1)
        Assert (-not $state.CompletedNotified -and -not $timer.TopMost -and -not $state.Toggle.Enabled) 'An unstarted shortcut logged/alerted as a completed block.'
        Set-FocusTimerDeadline -State $state -End $options.Lunch -Now $morning
        $state.Started = $morning
        $state.ActiveSeconds = 10.0
        Update-FocusTimer -State $state -Now $options.Lunch.AddSeconds(5)
        Assert ($state.CompletedNotified -and $state.DurationSeconds -eq 10 -and
            $state.Completed -eq $options.Lunch -and $timer.TopMost) 'Pausing extended a fixed end time or counted paused time as focus.'
        Set-FocusTimerDeadline -State $state -End $options.Lunch -Now $morning
        $state.Started = $morning
        $state.ActiveSeconds = 5.0
        $state.SegmentStarted = $options.Lunch.AddSeconds(-10)
        $state.Clock.Start()
        Update-FocusTimer -State $state -Now $options.Lunch.AddSeconds(5)
        Assert ($state.DurationSeconds -eq 15) 'Delayed expiry counted time beyond the chosen deadline.'
        Reset-FocusTimer -State $state -Minutes $state.CustomMinutes
        Assert (-not $state.Deadline -and $state.Remaining -eq 1200 -and -not $timer.TopMost) 'Reset did not return from a shortcut to the last custom duration.'
        & {
            function Start-CalendarRead {
                param($Date, [switch]$UseResultFile)
                Assert ($Date -eq [datetime]'2026-11-11' -and $UseResultFile) 'Timer calendar did not request today with an early atomic result.'
                $process = [pscustomobject]@{}
                $process | Add-Member ScriptMethod WaitForExit { return $true }
                return [pscustomobject]@{
                    Process = $process; ResultPath = ''; Clock = [Diagnostics.Stopwatch]::StartNew(); TimeoutSeconds = 60
                }
            }
            function Receive-CalendarRead { return $meetings }
            $config = Get-WorkdayConfiguration
            $config.AI.Synthetic = $false
            try {
                Start-FocusTimerCalendar -State $state -Now $morning
                Update-FocusTimerSchedule -State $state -Now $morning
                Assert ($state.CalendarLoaded -and $state.MeetingEnd.Enabled -and -not $state.CalendarRead) 'Background calendar results did not populate meeting shortcuts.'
                $config.Planning.IncludeMeetingSubjects = $false
                Update-FocusTimerSchedule -State $state -Now $morning
                Assert (-not $state.ScheduleStatus.Text.Contains('Next meeting')) 'Timer displayed a hidden meeting subject.'
                function Receive-CalendarRead { throw 'Synthetic calendar failure' }
                Start-FocusTimerCalendar -State $state -Now $morning
                Update-FocusTimerSchedule -State $state -Now $morning
                Assert (-not $state.CalendarLoaded -and -not $state.MeetingEnd.Enabled -and
                    $state.ScheduleStatus.Text -like '*Synthetic calendar failure*' -and $state.LunchEnd.Enabled) 'Calendar failure left stale meeting shortcuts or disabled independent lunch choices.'
            } finally { $config.AI.Synthetic = $true; $config.Planning.IncludeMeetingSubjects = $true }
        }
    } finally {
        $timer.Close()
        $timer.Dispose()
        [Windows.Forms.Application]::ExitThread()
    }

    Write-Host 'System controls, metrics, and timer/dashboard UI tests passed.' -ForegroundColor Green
} finally { Remove-WorkdayTestFixture -Fixture $fixture }
exit 0
