param(
    [ValidateSet('Timer', 'Dashboard')][string]$Mode = 'Dashboard',
    [string]$ConfigPath = "$PSScriptRoot\workday.config.psd1",
    [string]$TaskPath
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Workday-Core.ps1"
. "$PSScriptRoot\Workday-Planning.ps1"
. "$PSScriptRoot\Workday-Intelligence.ps1"

function Initialize-WorkdayForms {
    if ($script:WorkdayFormsInitialized) { return }
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode('ThrowException')
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $script:WorkdayFormsInitialized = $true
}

function Update-FocusTimer {
    param($State, [datetime]$Now = (Get-Date))

    $seconds = if ($State.Deadline) { [math]::Max(0, ($State.Deadline - $Now).TotalSeconds) }
    else { [math]::Max(0, $State.Remaining - $State.Clock.Elapsed.TotalSeconds) }
    if ($State.Deadline) {
        $State.Remaining = $seconds
        $State.Toggle.Enabled = $seconds -gt 0
        if ($seconds -le 0 -and -not $State.Started) {
            $State.Status.Text = 'The selected end time has passed. Choose a new end time or reset.'
        }
    }
    $rounded = [math]::Ceiling($seconds)
    $State.Countdown.Text = '{0:00}:{1:00}:{2:00}' -f [math]::Floor($rounded / 3600),
    [math]::Floor(($rounded % 3600) / 60), ($rounded % 60)
    if ($seconds -le 0 -and -not $State.CompletedNotified -and (-not $State.Deadline -or $State.Started)) {
        if ($State.Deadline) {
            $State.DurationSeconds = $State.ActiveSeconds
            if ($State.Clock.IsRunning) {
                $State.DurationSeconds += [math]::Max(0, ($State.Deadline - $State.SegmentStarted).TotalSeconds)
            }
        }
        $State.Clock.Reset()
        $State.Remaining = 0
        $State.Toggle.Text = 'Start'
        $State.Status.Text = 'Time is up. Reset when you are ready for another focus block.'
        $State.Countdown.ForeColor = [Drawing.Color]::ForestGreen
        $State.Completed = if ($State.Deadline) { $State.Deadline } else { $Now }
        $State.CompletedNotified = $true
        $State.Form.Show()
        $State.Form.WindowState = 'Normal'
        $State.Form.TopMost = $true
        $State.Form.BringToFront()
        $State.Form.Activate()
        if ($State.FlashOnExpiry) { [EverydayButton.Desktop]::FlashWindow($State.Form.Handle) }
        Save-TimerCompletion -State $State
    }
}

function Save-TimerCompletion {
    param($State)
    if (-not $State.LogEnabled -or $State.Logged) { return }
    try {
        Save-FocusSession -TaskPath $State.TaskPath -SessionId $State.SessionId -Started $State.Started `
            -Completed $State.Completed -Minutes ($State.DurationSeconds / 60)
        $State.Logged = $true
        $State.Retry.Visible = $false
        $State.Status.Text = if ($State.TaskPath) { 'Time is up. Completed focus block logged to CSV and the task file.' }
        else { 'Time is up. Completed focus block logged to CSV (daily tasks disabled).' }
    } catch {
        $State.Status.Text = "Time is up. Logging needs attention: $($_.Exception.Message)"
        $State.Retry.Visible = $true
    }
}

function Reset-FocusTimer {
    param($State, [ValidateRange(1, 1440)][int]$Minutes)
    if ($State.CompletedNotified -and $State.LogEnabled -and -not $State.Logged) {
        Save-TimerCompletion -State $State
        if (-not $State.Logged) { return }
    }
    $State.Clock.Reset()
    $State.DurationSeconds = [double]($Minutes * 60)
    $State.CustomMinutes = $Minutes
    $State.Duration.Value = $Minutes
    $State.Deadline = $null
    $State.ActiveSeconds = 0.0
    $State.SegmentStarted = $null
    $State.Remaining = $State.DurationSeconds
    $State.CompletedNotified = $false
    $State.Logged = $false
    $State.Started = $null
    $State.Completed = $null
    $State.SessionId = [guid]::NewGuid().ToString('N')
    $State.Form.TopMost = $false
    $State.Toggle.Text = 'Start'
    $State.Toggle.Enabled = $true
    $State.Status.Text = 'Ready. Click Start when you are ready.'
    $State.Countdown.ForeColor = [Drawing.Color]::Black
    Update-FocusTimer -State $State
}

function Get-FocusTimerEndOptions {
    param([object[]]$Meetings, [datetime]$Now = (Get-Date))
    $lunch = $Now.Date.AddHours(12)
    $next = $Meetings | Where-Object {
        $_.Time -ne 'All day' -and [datetime]$_.Start -gt $Now -and
        ([datetime]$_.Start).Date -eq $Now.Date
    } | Sort-Object { [datetime]$_.Start } | Select-Object -First 1
    return [pscustomobject]@{
        Lunch       = $lunch
        DuringLunch = $Now -ge $lunch -and $Now -lt $lunch.AddHours(1)
        NextMeeting = $next
    }
}

function Start-FocusTimerCalendar {
    param($State, [datetime]$Now = (Get-Date))
    Stop-CalendarRead -Read $State.CalendarRead
    $State.CalendarRead = $null
    $State.CalendarDate = $Now.Date
    $State.CalendarNextRead = $Now.AddMinutes(5)
    $State.Meetings = @()
    $State.CalendarLoaded = $false
    $config = Get-WorkdayConfiguration
    if (-not $config.Planning.IncludeMeetings) {
        $State.CalendarMessage = 'Meeting shortcuts disabled by Planning.IncludeMeetings. Lunch and custom durations remain available.'
        return
    }
    if ($config.AI.Synthetic) {
        $State.CalendarMessage = 'Meeting shortcuts unavailable in synthetic mode; real Outlook was not read.'
        return
    }
    try {
        $State.CalendarRead = Start-CalendarRead -Date $Now.Date -UseResultFile
        $State.CalendarMessage = 'Reading today''s classic Outlook calendar in the background...'
    } catch { $State.CalendarMessage = "Meeting shortcuts unavailable: $($_.Exception.Message)" }
}

function Update-FocusTimerSchedule {
    param($State, [datetime]$Now = (Get-Date))
    if ($State.ScheduleStarted -and ($State.CalendarDate -ne $Now.Date -or
            (-not $State.CalendarRead -and $Now -ge $State.CalendarNextRead))) {
        Start-FocusTimerCalendar -State $State -Now $Now
    }
    $read = $State.CalendarRead
    if ($read -and ([IO.File]::Exists($read.ResultPath) -or $read.Process.WaitForExit(0) -or
            $read.Clock.Elapsed.TotalSeconds -ge $read.TimeoutSeconds)) {
        try {
            $meetings = @(Receive-CalendarRead -Read $read)
            foreach ($meeting in $meetings) {
                [void][datetime]::Parse($meeting.Start)
                [void][datetime]::Parse($meeting.End)
            }
            $State.Meetings = $meetings
            $State.CalendarLoaded = $true
            $State.CalendarMessage = "Calendar updated $($Now.ToString('HH:mm'))."
        } catch {
            $State.Meetings = @()
            $State.CalendarLoaded = $false
            $State.CalendarMessage = "Meeting shortcuts unavailable: $($_.Exception.Message)"
        } finally { $State.CalendarRead = $null }
    }
    $options = Get-FocusTimerEndOptions -Meetings $State.Meetings -Now $Now
    $State.LunchEnd.Enabled = $Now -lt $options.Lunch
    $State.LunchEnd.Tag = $options.Lunch
    $State.LunchEnd.Text = if ($options.DuringLunch) { 'Lunch now (12:00-13:00)' }
    elseif ($Now -ge $options.Lunch) { 'Lunch finished (12:00-13:00)' }
    else { 'End at lunch (12:00)' }
    $State.MeetingEnd.Enabled = $null -ne $options.NextMeeting
    $State.MeetingEnd.Tag = if ($options.NextMeeting) { [datetime]$options.NextMeeting.Start } else { $null }
    $State.MeetingEnd.Text = if ($options.NextMeeting) {
        "End at next meeting ($($State.MeetingEnd.Tag.ToString('HH:mm')))"
    } else { 'No upcoming meeting shortcut' }
    $detail = if ($options.NextMeeting -and (Get-WorkdayConfiguration).Planning.IncludeMeetingSubjects) {
        ' Next: ' + ($options.NextMeeting.Subject -replace '[\r\n]+', ' ')
    } elseif ($State.CalendarLoaded -and -not $options.NextMeeting) { ' No more timed meetings today.' } else { '' }
    $State.ScheduleStatus.Text = "$($State.CalendarMessage)$detail`r`nLunch: 12:00-13:00. Shortcuts keep their end time when paused."
}

function Set-FocusTimerDeadline {
    param($State, [datetime]$End, [datetime]$Now = (Get-Date))
    if ($End -le $Now) {
        $State.Status.Text = 'That end time has passed. Choose another shortcut or a custom duration.'
        return
    }
    Reset-FocusTimer -State $State -Minutes $State.CustomMinutes
    if ($State.CompletedNotified) { return }
    $State.Deadline = $End
    $State.DurationSeconds = ($End - $Now).TotalSeconds
    $State.Remaining = $State.DurationSeconds
    $State.Status.Text = "End at $($End.ToString('HH:mm')). Click Start; pauses do not move the end time."
    Update-FocusTimer -State $State -Now $Now
}

function New-FocusTimerForm {
    param([ValidateRange(1, 1440)][int]$Minutes = 60, [string]$TaskPath, [bool]$EnableLogging = $false, [bool]$FlashOnExpiry = $false, [string]$Notice)
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Everyday Button - Focus timer'
    $form.ClientSize = [Drawing.Size]::new(440, 465)
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.StartPosition = 'CenterScreen'

    $countdown = New-Object System.Windows.Forms.Label
    $countdown.Text = '01:00:00'
    $countdown.Font = [Drawing.Font]::new('Segoe UI', 38)
    $countdown.TextAlign = 'MiddleCenter'
    $countdown.SetBounds(10, 10, 420, 85)
    $status = New-Object System.Windows.Forms.Label
    $status.Text = 'Ready. The timer will not start until you click Start.'
    if ($Notice) { $status.Text = $Notice }
    $status.TextAlign = 'MiddleCenter'
    $status.SetBounds(10, 100, 420, 45)
    $durationLabel = New-Object System.Windows.Forms.Label
    $durationLabel.Text = 'Minutes:'
    $durationLabel.SetBounds(20, 157, 75, 25)
    $duration = New-Object System.Windows.Forms.NumericUpDown
    $duration.Minimum = 1; $duration.Maximum = 1440; $duration.Value = $Minutes
    $duration.AccessibleName = 'Focus duration in minutes'
    $duration.SetBounds(95, 153, 90, 30)
    $applyDuration = New-Object System.Windows.Forms.Button
    $applyDuration.Text = 'Set duration (reset)'
    $applyDuration.SetBounds(205, 150, 215, 36)
    $toggle = New-Object System.Windows.Forms.Button
    $toggle.Text = 'Start'
    $toggle.SetBounds(95, 200, 115, 36)
    $reset = New-Object System.Windows.Forms.Button
    $reset.Text = 'Reset'
    $reset.SetBounds(230, 200, 115, 36)
    $retry = New-Object System.Windows.Forms.Button
    $retry.Text = 'Retry logging'
    $retry.SetBounds(155, 420, 130, 32)
    $retry.Visible = $false
    $shortcutLabel = New-Object System.Windows.Forms.Label
    $shortcutLabel.Text = 'End-time shortcuts (reset paused):'
    $shortcutLabel.SetBounds(10, 242, 420, 25)
    $lunchEnd = New-Object System.Windows.Forms.Button
    $lunchEnd.SetBounds(10, 270, 270, 36)
    $refreshCalendar = New-Object System.Windows.Forms.Button
    $refreshCalendar.Text = 'Refresh calendar'
    $refreshCalendar.SetBounds(290, 270, 140, 36)
    $meetingEnd = New-Object System.Windows.Forms.Button
    $meetingEnd.SetBounds(10, 312, 420, 36)
    $scheduleStatus = New-Object System.Windows.Forms.Label
    $scheduleStatus.SetBounds(10, 355, 420, 60)
    $form.Controls.AddRange(@($countdown, $status, $durationLabel, $duration, $applyDuration, $toggle, $reset, $retry,
            $shortcutLabel, $lunchEnd, $refreshCalendar, $meetingEnd, $scheduleStatus))

    $state = [pscustomobject]@{
        Clock             = [Diagnostics.Stopwatch]::new()
        Remaining         = [double]($Minutes * 60)
        DurationSeconds   = [double]($Minutes * 60)
        CustomMinutes     = $Minutes
        Deadline          = $null
        ActiveSeconds     = 0.0
        SegmentStarted    = $null
        Countdown         = $countdown
        Status            = $status
        Toggle            = $toggle
        Reset             = $reset
        Duration          = $duration
        ApplyDuration     = $applyDuration
        Retry             = $retry
        Form              = $form
        TaskPath          = $TaskPath
        LogEnabled        = $EnableLogging
        Logged            = $false
        CompletedNotified = $false
        FlashOnExpiry     = $FlashOnExpiry
        SessionId         = [guid]::NewGuid().ToString('N')
        Started           = $null
        Completed         = $null
        LunchEnd = $lunchEnd; MeetingEnd = $meetingEnd; ScheduleStatus = $scheduleStatus
        RefreshCalendar = $refreshCalendar; ScheduleStarted = $false
        CalendarRead = $null; CalendarDate = $null; CalendarNextRead = [datetime]::MinValue
        CalendarLoaded = $false; CalendarMessage = 'Calendar loads when the timer opens.'; Meetings = @()
        Pulse             = [Windows.Forms.Timer]::new()
    }
    $form.Tag = $state
    $toggle.Add_Click({
            $now = Get-Date
            if ($state.Deadline -and $now -ge $state.Deadline) {
                Update-FocusTimer -State $state -Now $now
                return
            }
            if ($state.Clock.IsRunning) {
                if ($state.Deadline) {
                    $state.ActiveSeconds += [math]::Max(0, ($now - $state.SegmentStarted).TotalSeconds)
                } else { $state.Remaining = [math]::Max(0, $state.Remaining - $state.Clock.Elapsed.TotalSeconds) }
                $state.Clock.Reset()
                $state.Toggle.Text = 'Start'
                $state.Status.Text = if ($state.Deadline) { "Paused. End time stays $($state.Deadline.ToString('HH:mm'))." } else { 'Paused.' }
            } elseif ($state.Remaining -gt 0) {
                if (-not $state.Started) { $state.Started = $now }
                $state.SegmentStarted = $now
                $state.Clock.Start()
                $state.Toggle.Text = 'Pause'
                $state.Status.Text = if ($state.Deadline) { "Focus time. Ends at $($state.Deadline.ToString('HH:mm')); pauses do not extend it." }
                else { 'Focus time. You can pause at any time.' }
            }
            Update-FocusTimer -State $state
        }.GetNewClosure())
    $reset.Add_Click({
            Reset-FocusTimer -State $state -Minutes $state.CustomMinutes
        }.GetNewClosure())
    $applyDuration.Add_Click({
            Reset-FocusTimer -State $state -Minutes ([int]$state.Duration.Value)
        }.GetNewClosure())
    $retry.Add_Click({ Save-TimerCompletion -State $state }.GetNewClosure())
    $lunchEnd.Add_Click({
            Update-FocusTimerSchedule -State $state
            if ($state.LunchEnd.Enabled) { Set-FocusTimerDeadline -State $state -End $state.LunchEnd.Tag }
        }.GetNewClosure())
    $meetingEnd.Add_Click({
            Update-FocusTimerSchedule -State $state
            if ($state.MeetingEnd.Enabled) { Set-FocusTimerDeadline -State $state -End $state.MeetingEnd.Tag }
        }.GetNewClosure())
    $refreshCalendar.Add_Click({
            Start-FocusTimerCalendar -State $state
            Update-FocusTimerSchedule -State $state
        }.GetNewClosure())
    $state.Pulse.Interval = 250
    $state.Pulse.Add_Tick({
            Update-FocusTimer -State $state
            Update-FocusTimerSchedule -State $state
        }.GetNewClosure())
    $state.Pulse.Start()
    $form.Add_FormClosing({
            param($sender, $eventArgs)
            if ($state.CompletedNotified -and $state.LogEnabled -and -not $state.Logged) {
                Save-TimerCompletion -State $state
                if (-not $state.Logged) {
                    $answer = [Windows.Forms.MessageBox]::Show($sender,
                        'Focus logging is incomplete. Close anyway? Check the local focus CSV before recovering the task-file entry.',
                        'Unlogged focus block', 'YesNo', 'Warning', 'Button2')
                    $eventArgs.Cancel = ($answer -ne 'Yes')
                }
            }
        }.GetNewClosure())
    $form.Add_Shown({
            $state.ScheduleStarted = $true
            Start-FocusTimerCalendar -State $state
            Update-FocusTimerSchedule -State $state
        }.GetNewClosure())
    $form.Add_FormClosed({
            $state.Pulse.Stop(); $state.Pulse.Dispose()
            Stop-CalendarRead -Read $state.CalendarRead
        }.GetNewClosure())
    Update-FocusTimer -State $state
    Update-FocusTimerSchedule -State $state
    return $form
}

function Show-DashboardSnapshot {
    param($State, $Snapshot)

    $cpu = if ($null -eq $Snapshot.Cpu) { 'Unavailable' } else { "$($Snapshot.Cpu)%" }
    $ram = if ($null -eq $Snapshot.Ram) { 'Unavailable' } else {
        "$($Snapshot.Ram.Percent)% ($($Snapshot.Ram.UsedGB) / $($Snapshot.Ram.TotalGB) GiB)"
    }
    $gpu = if ($Snapshot.Gpus.Count -eq 0) { 'Unavailable' } else {
        ($Snapshot.Gpus | ForEach-Object { "$($_.Name): $($_.Percent)%" }) -join '; '
    }
    $disk = if ($null -eq $Snapshot.Disk) { 'Unavailable' } else {
        "$($Snapshot.Disk.ActivePercent)% active (average), read $($Snapshot.Disk.ReadMBps) / write $($Snapshot.Disk.WriteMBps) MiB/s"
    }
    $storage = if ($Snapshot.Drives.Count -eq 0) { 'Unavailable' } else {
        ($Snapshot.Drives | ForEach-Object { "$($_.Name) $($_.UsedPercent)% used; $($_.FreeGB) / $($_.TotalGB) GiB free" }) -join ' | '
    }
    $State.Summary.Text = "CPU: $cpu`r`nRAM: $ram`r`nGPU busiest engine: $gpu`r`nDisk I/O: $disk`r`nStorage: $storage"
    $table = New-Object System.Data.DataTable
    [void]$table.Columns.Add('Process', [string])
    [void]$table.Columns.Add('PID', [int])
    [void]$table.Columns.Add('CPU %', [double])
    [void]$table.Columns.Add('Private RAM MiB', [double])
    foreach ($process in $Snapshot.Processes) {
        [void]$table.Rows.Add($process.Name, $process.Id, $process.CpuPercent, $process.PrivateMB)
    }
    $old = $State.Grid.DataSource
    $State.Grid.DataSource = $table
    if ($old) { $old.Dispose() }
    $State.Errors.Text = $Snapshot.Errors -join "`r`n"
    $State.Status.Text = "Updated $($Snapshot.Timestamp.ToString('HH:mm:ss')); $($Snapshot.Processes.Count) processes. Read-only; no elevation."
}

function Start-DashboardSample {
    param($State)
    $State.Worker = [PowerShell]::Create()
    [void]$State.Worker.AddScript('param($Path) . $Path; Get-SystemSnapshot').AddArgument($State.MetricsPath)
    $State.Pending = $State.Worker.BeginInvoke()
}

function Update-DashboardSample {
    param($State)

    if ($State.Worker) {
        if (-not $State.Pending.IsCompleted) { return }
        try {
            $snapshots = $State.Worker.EndInvoke($State.Pending)
            if ($State.Worker.Streams.Error.Count -gt 0) {
                throw ($State.Worker.Streams.Error -join '; ')
            }
            if ($snapshots.Count -ne 1) { throw 'The performance sampler did not return one snapshot.' }
            Show-DashboardSnapshot -State $State -Snapshot $snapshots[0]
        } catch {
            $State.Status.Text = 'Refresh failed. Any displayed readings are stale; retrying shortly.'
            $State.Errors.Text = $_.Exception.Message
        } finally {
            $State.Worker.Dispose()
            $State.Worker = $null
            $State.NextSample = [datetime]::UtcNow.AddSeconds(3)
        }
    } elseif ([datetime]::UtcNow -ge $State.NextSample) {
        Start-DashboardSample -State $State
    }
}

function Update-DashboardWorkflow {
    param($State)
    try {
        $path = Get-WorkdayProgressPath
        if (-not [IO.File]::Exists($path)) { $State.Workflow.Text = 'No startup progress recorded for this profile yet.'; return }
        $stream = [IO.FileStream]::new($path, [IO.FileMode]::Open, [IO.FileAccess]::Read,
            [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
        try { $text = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8).ReadToEnd() }
        finally { $stream.Dispose() }
        $progress = $text | ConvertFrom-Json
        $now = Get-Date
        $end = if ($progress.Finished) { [datetime]$progress.Updated } else { $now }
        $elapsed = [math]::Max(0, [int]($end - [datetime]$progress.Started).TotalSeconds)
        $waiting = [math]::Max(0, [int]($now - [datetime]$progress.CurrentStarted).TotalSeconds)
        $results = @($progress.Results)
        $maintenance = @()
        $launch = $results | Where-Object { $_.Name -eq 'Launch background maintenance' -and $_.Status -eq 'Ready' }
        $maintenanceState = ''
        if ($launch) {
            $file = Get-ChildItem -LiteralPath (Join-Path (Get-WorkdayDataRoot) 'logs') -Filter '*-maintenance.steps.csv' -File |
                Where-Object { $_.LastWriteTime -ge [datetime]$progress.Started } |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($file) { $maintenance = @(Import-Csv -LiteralPath $file.FullName) }
            if (@($maintenance | Where-Object Name -EQ Total).Count) { $maintenanceState = 'Maintenance finished.' }
            elseif ($progress.MaintenancePid -and (Get-Process -Id $progress.MaintenancePid -ErrorAction SilentlyContinue)) {
                $maintenanceState = "Waiting for maintenance: $([int]($now - [datetime]$launch.Started).TotalSeconds)s elapsed; $($maintenance.Count) checks recorded."
            } else { $maintenanceState = 'Maintenance exited without a final result. Check its transcript; it may already be running in another window.' }
        }
        $issues = @(@($results) + @($maintenance) | Where-Object { $_.Status -in @('Failed', 'Warning') })
        $headline = if ($progress.Finished) {
            if ($issues.Count) { 'STARTUP FINISHED - needs attention' } else { 'STARTUP FINISHED' }
        } else { "In progress: $($progress.Current) - waiting ${waiting}s" }
        $State.Workflow.Text = "$headline | startup ${elapsed}s | $($results.Count) step results`r`n$maintenanceState"
        $State.Workflow.ForeColor = if ($issues.Count) { [Drawing.Color]::Firebrick } else { [Drawing.Color]::DarkBlue }
        $State.WorkflowDetails.Text = (@($results) + @($maintenance) | ForEach-Object { "[$($_.Status)] $($_.Name): $($_.Message)" }) -join "`r`n"
        $State.TaskList.Text = if ((Get-WorkdayConfiguration).Steps.Tasks) { Get-WorkdayMorningTaskList }
        else { 'Daily tasks are disabled for this profile.' }
        if ($progress.Finished -and ([datetime]$progress.Started).Date -eq $now.Date -and
            (Get-WorkdayConfiguration).Startup.AutoStartSummary -and -not $State.AutoSummaryStarted) {
            $State.AutoSummaryStarted = $true
            if (-not $State.AI.Process) {
                try { Start-WorkdaySummaryWorker -State $State.AI -Operation Sources }
                catch {
                    $State.AI.Output.Text = "ERROR: $($_.Exception.Message)"
                    $State.AI.Status.Text = 'Morning summary could not start automatically. Use the summary button to retry.'
                }
            }
        }
    } catch {
        $State.Workflow.Text = "Progress unavailable: $($_.Exception.Message)"
        $State.Workflow.ForeColor = [Drawing.Color]::Firebrick
    }
}

function New-PerformanceDashboardForm {
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Everyday Button - Performance dashboard'
    $form.ClientSize = [Drawing.Size]::new(1040, 960)
    $form.MinimumSize = [Drawing.Size]::new(900, 800)
    $form.StartPosition = 'CenterScreen'
    $form.Font = [Drawing.Font]::new('Segoe UI', 10)
    # Keep startup progress visible while other apps open and take focus.
    $form.TopMost = $true

    $summary = New-Object System.Windows.Forms.Label
    $summary.Text = 'Loading CPU, RAM, GPU, disk, storage, and processes...'
    $summary.Dock = 'Top'
    $summary.Height = 155
    $summary.Padding = [Windows.Forms.Padding]::new(10)
    $grid = New-Object System.Windows.Forms.DataGridView
    $grid.Dock = 'Fill'
    $grid.ReadOnly = $true
    $grid.AllowUserToAddRows = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.RowHeadersVisible = $false
    $grid.AutoSizeColumnsMode = 'Fill'
    $errors = New-Object System.Windows.Forms.TextBox
    $errors.Dock = 'Bottom'
    $errors.Height = 90
    $errors.Multiline = $true
    $errors.ReadOnly = $true
    $errors.ScrollBars = 'Vertical'
    $status = New-Object System.Windows.Forms.Label
    $status.Dock = 'Bottom'
    $status.Height = 35
    $status.Text = 'Collecting read-only metrics. Restricted metrics will be shown as unavailable.'
    $workflow = New-Object Windows.Forms.Label
    $workflow.Dock = 'Top'; $workflow.Height = 55; $workflow.Padding = [Windows.Forms.Padding]::new(10, 0, 10, 0)
    $details = New-Object Windows.Forms.TextBox
    $details.Dock = 'Top'; $details.Height = 90; $details.Multiline = $true; $details.ReadOnly = $true; $details.ScrollBars = 'Vertical'
    $ai = New-WorkdaySummaryPanel -Purpose Morning
    $logs = New-Object Windows.Forms.TabControl
    $logs.Dock = 'Fill'
    $logPage = New-Object Windows.Forms.TabPage
    $logPage.Text = 'Startup logs'
    $taskPage = New-Object Windows.Forms.TabPage
    $taskPage.Text = 'All unfinished tasks'
    $taskList = New-Object Windows.Forms.TextBox
    $taskList.Dock = 'Fill'; $taskList.Multiline = $true; $taskList.ReadOnly = $true; $taskList.ScrollBars = 'Vertical'
    $logPage.Controls.Add($details); $taskPage.Controls.Add($taskList)
    $logs.TabPages.AddRange(@($logPage, $taskPage))
    $content = New-Object Windows.Forms.TableLayoutPanel
    $content.Dock = 'Fill'; $content.ColumnCount = 1; $content.RowCount = 3
    [void]$content.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 100))
    foreach ($percent in @(35, 20, 45)) {
        [void]$content.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', $percent))
    }
    $details.Dock = 'Fill'; $ai.Dock = 'Fill'
    $content.Controls.Add($logs, 0, 0)
    $content.Controls.Add($grid, 0, 1)
    $content.Controls.Add($ai, 0, 2)
    $form.Controls.AddRange(@($content, $workflow, $summary, $errors, $status))

    $state = [pscustomobject]@{
        Summary            = $summary
        Grid               = $grid
        Errors             = $errors
        Status             = $status
        Workflow           = $workflow
        WorkflowDetails    = $details
        TaskList           = $taskList
        AI                 = $ai.Tag
        AutoSummaryStarted = $false
        MetricsPath        = "$PSScriptRoot\Workday-Metrics.ps1"
        Worker             = $null
        Pending            = $null
        NextSample         = [datetime]::MinValue
        Pulse              = [Windows.Forms.Timer]::new()
    }
    $form.Tag = $state
    $state.Pulse.Interval = 1000
    $state.Pulse.Add_Tick({
            Update-DashboardWorkflow -State $state
            Update-WorkdaySummaryPanel -State $state.AI
            Update-DashboardSample -State $state
        }.GetNewClosure())
    $form.Add_Shown({ $state.Pulse.Start(); Update-DashboardSample -State $state }.GetNewClosure())
    $form.Add_FormClosed({
            $state.Pulse.Stop()
            $state.Pulse.Dispose()
            if ($state.Worker) { $state.Worker.Stop(); $state.Worker.Dispose() }
            if ($state.Grid.DataSource) { $state.Grid.DataSource.Dispose() }
            Stop-WorkdaySummaryWorker -State $state.AI
        }.GetNewClosure())
    return $form
}

if ($MyInvocation.InvocationName -ne '.') {
    Initialize-WorkdayConfiguration -Path $ConfigPath
    $created = $false
    $mutex = [Threading.Mutex]::new($false, (Get-WorkdayMutexName -Mode $Mode), [ref]$created)
    if (-not $created) { $mutex.Dispose(); exit 0 }
    try {
        Initialize-WorkdayForms
        if (-not ('EverydayButton.Desktop' -as [type])) {
            Add-Type -Path "$PSScriptRoot\Workday-Desktop.cs"
        }
        $config = Get-WorkdayConfiguration
        $notice = ''
        if ($Mode -eq 'Timer' -and $config.Steps.Tasks -and -not $TaskPath) {
            # A standalone timer never prompts for the task folder; without one it logs to CSV only.
            try { $TaskPath = Get-DailyTaskPath -Date (Get-Date) }
            catch { $notice = "CSV-only logging: $($_.Exception.Message)" }
        }
        $form = if ($Mode -eq 'Timer') {
            New-FocusTimerForm -Minutes $config.Timer.Minutes -TaskPath $TaskPath -Notice $notice `
                -EnableLogging $config.Timer.LogCompletedSessions -FlashOnExpiry $config.Timer.FlashOnExpiry
        } else { New-PerformanceDashboardForm }
        # A hidden PowerShell startup can also hide the form's first native show.
        $form.Add_Shown({
                param($sender, $eventArgs)
                [EverydayButton.Desktop]::RevealWindow($sender.Handle)
            })
        try { [Windows.Forms.Application]::Run($form) }
        finally {
            $form.Dispose()
            [Windows.Forms.Application]::ExitThread()
        }
    } catch {
        Write-Error $_ -ErrorAction Continue
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, "Everyday Button - $Mode failed")
        exit 1
    } finally { $mutex.Dispose() }
    exit 0
}
