param([string]$ConfigPath = "$PSScriptRoot\workday.config.psd1", [switch]$ChooseTaskFolder)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Workday-Desktop.ps1"
. "$PSScriptRoot\Workday-EndSession.ps1"
. "$PSScriptRoot\Workday-Tools.ps1" -ConfigPath $ConfigPath
. "$PSScriptRoot\Workday-NextDay.ps1"
. "$PSScriptRoot\Workday-TaskFolder.ps1"

function Confirm-EndSessionAction {
    param($Form, [string]$Message)
    return ([Windows.Forms.MessageBox]::Show($Form, $Message, 'End session - please confirm',
            'YesNo', 'Warning', 'Button2') -eq 'Yes')
}

function Write-EndSessionMessage {
    param($State, [string]$Message)
    $State.Log.AppendText("$(Get-Date -Format 'HH:mm:ss') $Message`r`n")
}

function Update-EndSessionControls {
    param($State)
    # Reading sources needs Outlook, so steps (such as closing apps) wait for it; generation only needs
    # Ollama, so the other steps stay available while it runs in the background.
    $readingSources = ($null -ne $State.AI.Process) -and $State.AI.Operation -eq 'Sources'
    $busy = ($null -ne $State.Worker) -or ($State.Queue -and -not $State.Queue.Done) -or $readingSources
    foreach ($button in @($State.ReviewTasks, $State.PrepareNext, $State.Refresh, $State.CloseApps, $State.CloseTerminals, $State.QuitTray, $State.StopDocker, $State.StopOllama)) {
        $button.Enabled = -not $busy -and -not $State.MonitorFailed
    }
    $State.Grid.ReadOnly = [bool]$busy
    $State.KeepOpen.Enabled = ($State.Queue -and $null -ne $State.Queue.Active) -and -not $State.MonitorFailed
    $State.Shutdown.Enabled = $State.Reviewed.Checked -and -not $busy -and -not $State.AI.Process -and -not $State.MonitorFailed
    $config = Get-WorkdayConfiguration
    $State.ReviewTasks.Enabled = $State.ReviewTasks.Enabled -and $config.EndOfDay.ReviewTasks -and $config.Steps.Tasks
    $State.CloseApps.Enabled = $State.CloseApps.Enabled -and $config.EndOfDay.CloseApps
    $State.CloseTerminals.Enabled = $State.CloseTerminals.Enabled -and $config.EndOfDay.CloseApps -and -not $config.AI.Synthetic
    $State.AI.Button.Enabled = -not $busy -and -not $State.AI.Process
    $State.StopOllama.Enabled = $State.StopOllama.Enabled -and -not $State.AI.Process
    $State.PrepareNext.Enabled = $State.PrepareNext.Enabled -and $config.EndOfDay.PrepareNextWeekday -and $config.Steps.Tasks
    $State.QuitTray.Enabled = $State.QuitTray.Enabled -and $config.EndOfDay.QuitTrayApps -and
    (@($config.EndOfDay.TrayApps).Count -gt 0 -or $config.EndOfDay.QuitCopilotApp)
    $State.StopDocker.Enabled = $State.StopDocker.Enabled -and $config.EndOfDay.OfferDockerStop
    $State.StopOllama.Enabled = $State.StopOllama.Enabled -and $config.EndOfDay.OfferOllamaStop
    $State.Shutdown.Enabled = $State.Shutdown.Enabled -and $config.EndOfDay.OfferShutdown
    $working = $busy -or ($null -ne $State.AI.Process)
    $State.Busy.Visible = [bool]$working
    $State.BusyLabel.Visible = [bool]$working
    if ($working) {
        $State.BusyLabel.Text = if ($State.Worker) { "Working: $($State.WorkerName)... please wait." }
        elseif ($State.Queue -and -not $State.Queue.Done) { 'Working: closing selected apps. Answer any save prompts in those apps.' }
        elseif ($readingSources) { "Working: reading summary sources from Outlook ($([int]$State.AI.Clock.Elapsed.TotalSeconds)s)..." }
        else { "Ollama summary generating in the background ($([int]$State.AI.Clock.Elapsed.TotalSeconds)s); you can continue." }
    }
    $next = $null
    foreach ($step in $State.StepButtons) {
        $done = $State.Completed.Contains($step.Key)
        $step.Button.Text = $step.Label + $(if ($done) { '   - done' } else { '' })
        $step.Button.BackColor = [Drawing.SystemColors]::Control
        if (-not $done -and -not $next -and $step.Index -gt $State.LastStep -and $step.Button.Enabled) { $next = $step }
    }
    if ($next) { $next.Button.BackColor = [Drawing.Color]::LightSkyBlue }
}

function Start-EndSessionTerminalSelection {
    param($State)
    $targets = @(Get-EndSessionTerminalTargets)
    if (-not $targets.Count) { Write-EndSessionMessage -State $State -Message 'No other eligible terminal windows. This procedure and its host are protected.'; return }
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'Select other terminals to close - running jobs may be lost'
    $dialog.Size = [Drawing.Size]::new(700, 420); $dialog.StartPosition = 'CenterParent'
    $list = New-Object Windows.Forms.CheckedListBox
    $list.Dock = 'Fill'; $list.CheckOnClick = $true
    foreach ($target in $targets) { [void]$list.Items.Add("$($target.Application): $($target.Title)", $false) }
    $warning = New-Object Windows.Forms.Label
    $warning.Dock = 'Top'; $warning.Height = 65
    $warning.Text = 'Save work and finish jobs first. Closing a terminal can terminate scripts, SSH sessions and unsaved shell history. Windows Terminal may close all tabs in that window. This procedure/host are excluded.'
    $ok = New-Object Windows.Forms.Button
    $ok.Dock = 'Bottom'; $ok.Height = 40; $ok.Text = 'Close selected terminals...'; $ok.DialogResult = 'OK'
    $dialog.Controls.AddRange(@($list, $warning, $ok))
    try {
        if ($dialog.ShowDialog($State.Form) -ne 'OK') { return }
        $selected = @(foreach ($index in $list.CheckedIndices) { $targets[$index] })
        if (-not $selected.Count) { return }
        if (-not (Confirm-EndSessionAction -Form $State.Form -Message "Close $($selected.Count) explicitly selected terminal window(s)? Running jobs may be interrupted. No force-close will be used.")) { return }
        $State.Queue = New-EndSessionCloseQueue -Targets $selected
        $State.QueueKey = 'Terminals'
        $State.Reviewed.Checked = $false
        Write-EndSessionMessage -State $State -Message 'Starting confirmed terminal-close queue. This procedure and host are protected.'
    } finally { $dialog.Dispose() }
}

function Complete-EndSessionStep {
    param($State, [string]$Key)
    [void]$State.Completed.Add($Key)
    $step = $State.StepButtons | Where-Object Key -EQ $Key | Select-Object -First 1
    if ($step -and $step.Index -gt $State.LastStep) { $State.LastStep = $step.Index }
}

function Start-EndSessionAutoSummary {
    param($State)
    $config = Get-WorkdayConfiguration
    if (-not $config.EndOfDay.AutoStartSummary -or $State.AutoSummaryStarted -or $State.AI.Process) { return }
    $State.AutoSummaryStarted = $true
    try {
        Start-WorkdaySummaryWorker -State $State.AI -Operation Sources
        Write-EndSessionMessage -State $State -Message 'Reflection summary started: reading sources from Outlook before apps close. Review them when prompted; nothing is sent to Ollama until you click Generate.'
    } catch {
        $State.AI.Output.Text = "ERROR: $($_.Exception.Message)"
        $State.AI.Status.Text = 'Summary could not start automatically. Use the summary button to retry.'
        Write-EndSessionMessage -State $State -Message "ERROR: Reflection summary could not start: $($_.Exception.Message)"
    } finally { Update-EndSessionControls -State $State }
}

function Invoke-EndSessionUiAction {
    param($State, [scriptblock]$Action, [string]$Name = 'End-of-day action', [string]$StepKey)
    try {
        $status = 'Ready'
        if ($State.Run) {
            $result = Invoke-WorkdayStep -Run $State.Run -Name $Name -Action $Action
            if ($result.Status -eq 'Failed') { throw $result.Message }
            $status = $result.Status
        } else {
            $result = & $Action
            if ($result -and $result.PSObject.Properties['Status']) { $status = $result.Status }
        }
        if ($StepKey -and $status -eq 'Ready') { Complete-EndSessionStep -State $State -Key $StepKey }
    } catch {
        Write-EndSessionMessage -State $State -Message "ERROR: $($_.Exception.Message)"
        [void][Windows.Forms.MessageBox]::Show($State.Form, $_.Exception.Message, 'End session - action not completed', 'OK', 'Warning')
    } finally { Update-EndSessionControls -State $State }
}

function Prepare-EndSessionNextWorkday {
    param($State)
    $next = Get-NextWorkday
    if (-not (Confirm-EndSessionAction -Form $State.Form -Message (
                "Have you marked completed tasks [x] and saved today's file in Notepad++? Review unfinished tasks, add new tasks and optionally link meetings for $($next.ToString('yyyy-MM-dd'))? Source files will not be modified. If the next-day file already exists, close Notepad++ before saving the merge (including inactive tabs)."
            ))) { return (New-WorkdayActionResult -Status Skipped -Message 'Carry-over preparation cancelled.') }
    $plan = New-NextWorkdayPlan -Date $next
    $dialog = New-NextWorkdayForm -Plan $plan
    try {
        if ($dialog.ShowDialog($State.Form) -ne 'OK') { return (New-WorkdayActionResult -Status Skipped -Message 'Next-day planning cancelled; no file changes saved.') }
        Write-EndSessionMessage -State $State -Message "Next workday prepared: $($dialog.Tag.SavedPath). Consolidated unfinished tasks, new tasks and reviewed meeting links saved."
        $State.Reviewed.Checked = $false
    } finally { $dialog.Dispose() }
}

function Refresh-EndSessionList {
    param($State)
    $State.Reviewed.Checked = $false
    $State.Grid.Rows.Clear()
    $windows = @(Get-EndSessionWindows)
    foreach ($window in ($windows | Where-Object { -not $_.Protection } | Sort-Object Application, Title)) {
        $index = $State.Grid.Rows.Add(@($true, $window.Application, $window.Title, 'Open'))
        $State.Grid.Rows[$index].Tag = $window
    }
    $manual = @($windows | Where-Object { $_.Protection } |
            ForEach-Object { "$($_.Application): $($_.Protection)" } | Sort-Object -Unique)
    $docker = @(Get-EndSessionBackgroundProcesses -Names @('Docker Desktop', 'com.docker.backend', 'dockerd'))
    $ollama = @(Get-EndSessionBackgroundProcesses -Names @('ollama app', 'ollama', 'ollama_llama_server'))
    $State.Manual.Text = "Manual review (not auto-closed):`r`n" + ($manual -join "`r`n") +
    "`r`nDocker processes in this session: $($docker.Count); Ollama: $($ollama.Count). Background tools are optional to stop."
    $State.Status.Text = "$($State.Grid.Rows.Count) application windows available. Save your work, then request closure of selected windows."
    Update-EndSessionControls -State $State
}

function Start-EndSessionCloseSelection {
    param($State)
    [void]$State.Grid.EndEdit()
    $targets = @(
        foreach ($row in $State.Grid.Rows) {
            if ($row.Cells[0].Value) { $row.Tag }
        }
    )
    if ($targets.Count -eq 0) { throw 'Select at least one application window to close.' }
    $message = "Request closure of $($targets.Count) selected window(s)?`r`n`r`n" +
    'This does NOT save documents automatically. Save browser forms and drafts first. ' +
    'Apps may show their own save prompts. The queue waits for each window; nothing is force-closed.'
    if (-not (Confirm-EndSessionAction -Form $State.Form -Message $message)) { return }
    $State.Reviewed.Checked = $false
    $State.Queue = New-EndSessionCloseQueue -Targets $targets
    $State.QueueKey = 'Close'
    Write-EndSessionMessage -State $State -Message "Starting $($targets.Count) graceful window-close requests."
    Update-EndSessionControls -State $State
}

function Start-EndSessionBackgroundStop {
    param($State, [ValidateSet('Docker', 'Ollama', 'Tray')][string]$Application)
    $config = Get-WorkdayConfiguration
    $warning = if ($Application -eq 'Docker') {
        'Stop Docker Desktop? Running containers and services will be interrupted, including work that may be using them. No forced stop will be used.'
    } elseif ($Application -eq 'Ollama') {
        'Stop local Ollama processes? This terminates active inference requests and unloads models. Model files are not deleted.'
    } else {
        $names = @(@($config.EndOfDay.TrayApps) + @(if ($config.EndOfDay.QuitCopilotApp) { 'GitHub Copilot desktop app' }))
        "Quit tray applications ($($names -join ', '))? Closing their windows only hides them in the notification area. " +
        'Active calls end, unsent chat drafts may be lost, and running Copilot agent sessions stop. ' +
        'Only processes owned by you in this session are stopped; Copilot is not waited for.'
    }
    if (-not (Confirm-EndSessionAction -Form $State.Form -Message $warning)) { return }
    $State.Reviewed.Checked = $false
    $State.Worker = [PowerShell]::Create()
    [void]$State.Worker.AddScript({
            param($Path, $Application, $Timeout, $TrayApps, $QuitCopilot)
            $ErrorActionPreference = 'Stop'
            . $Path
            if ($Application -eq 'Docker') { Stop-EndSessionDocker -Confirmed $true -TimeoutSeconds $Timeout }
            elseif ($Application -eq 'Ollama') { Stop-EndSessionOllama -Confirmed $true }
            else { Invoke-EndSessionTrayQuit -Confirmed $true -Names $TrayApps -QuitCopilot $QuitCopilot }
        }).AddArgument($State.CorePath).AddArgument($Application).AddArgument($config.Apps.DockerTimeoutSeconds).AddArgument([string[]]@($config.EndOfDay.TrayApps)).AddArgument([bool]$config.EndOfDay.QuitCopilotApp)
    $State.WorkerStarted = Get-Date
    $State.WorkerClock = [Diagnostics.Stopwatch]::StartNew()
    $State.WorkerName = if ($Application -eq 'Tray') { 'Quit tray apps' } else { "Stop $Application" }
    $State.WorkerKey = $Application
    $State.Pending = $State.Worker.BeginInvoke()
    $State.Status.Text = "$($State.WorkerName) is running in the background. Please wait before closing this window."
    Write-EndSessionMessage -State $State -Message "Explicitly confirmed: $($State.WorkerName)."
    Update-EndSessionControls -State $State
}

function Request-EndSessionShutdown {
    param($State)
    if (-not $State.Reviewed.Checked) { throw 'Complete the final review checkbox first.' }
    $remaining = @(Get-EndSessionWindows | Where-Object { -not $_.Protection })
    if ($remaining.Count) { throw "$($remaining.Count) application window(s) are still open. Refresh and finish closing them first." }
    $message = 'Shut down Windows now?' + "`r`n`r`n" +
    'Confirm that documents and web drafts are saved, cloud sync has finished, and terminal jobs and installers are safe to end. ' +
    'Protected/background tools may still be running. Windows can still show its own shutdown blockers. No forced-close flag will be used.'
    if (-not (Confirm-EndSessionAction -Form $State.Form -Message $message)) { return }
    Invoke-EndSessionShutdown -Reviewed $true -Confirmed $true
    Complete-EndSessionStep -State $State -Key 'Shutdown'
    Write-EndSessionMessage -State $State -Message 'Windows accepted the shutdown request.'
}

function Update-EndSessionProgress {
    param($State)
    Update-WorkdaySummaryPanel -State $State.AI
    if ($State.Worker -and $State.Pending.IsCompleted) {
        $status = 'Ready'
        $message = ''
        try {
            $result = $State.Worker.EndInvoke($State.Pending)
            if ($State.Worker.Streams.Error.Count) { throw ($State.Worker.Streams.Error -join '; ') }
            Write-EndSessionMessage -State $State -Message ($result -join ' ')
            $message = $result -join ' '
            Complete-EndSessionStep -State $State -Key $State.WorkerKey
            $State.Status.Text = 'Background command finished. Refresh the checklist to inspect current processes.'
        } catch {
            $status = 'Failed'
            $message = $_.Exception.Message
            Write-EndSessionMessage -State $State -Message "ERROR: $($_.Exception.Message)"
            $State.Status.Text = 'The background stop did not complete successfully. See the error below; no retry or force-stop was attempted.'
        } finally {
            try {
                if ($State.Run) {
                    $null = Save-WorkdayStepResult -Run $State.Run -Name $State.WorkerName -Status $status -Message $message `
                        -Started $State.WorkerStarted -DurationMs $State.WorkerClock.Elapsed.TotalMilliseconds
                }
            } finally { $State.Worker.Dispose(); $State.Worker = $null }
        }
    }
    if ($State.Queue -and -not $State.Queue.Done) {
        Step-EndSessionCloseQueue -Queue $State.Queue
        $State.Status.Text = $State.Queue.Status
        foreach ($row in $State.Grid.Rows) {
            foreach ($result in $State.Queue.Results) {
                if ($row.Tag.Handle -eq $result.Target.Handle -and $row.Tag.ProcessId -eq $result.Target.ProcessId) {
                    $row.Cells[3].Value = $result.Status
                }
            }
            if ($State.Queue.Active -and $row.Tag.Handle -eq $State.Queue.Active.Handle) {
                $row.Cells[3].Value = 'Close requested; awaiting save/close'
            }
        }
        if ($State.Queue.Done) {
            Complete-EndSessionStep -State $State -Key $State.QueueKey
            Write-EndSessionMessage -State $State -Message $State.Queue.Status
            if ($State.QueueKey -eq 'Close') {
                # The refresh replaces per-row statuses, so keep anything not closed in the log.
                foreach ($result in $State.Queue.Results | Where-Object { $_.Status -notlike 'Window closed*' -and $_.Status -ne 'Already closed' }) {
                    Write-EndSessionMessage -State $State -Message "$($result.Target.Application): $($result.Status)"
                }
                try {
                    Refresh-EndSessionList -State $State
                    Write-EndSessionMessage -State $State -Message 'Application list refreshed automatically.'
                } catch { Write-EndSessionMessage -State $State -Message "ERROR: Automatic list refresh failed: $($_.Exception.Message). Use Refresh list." }
            }
        }
    }
    Update-EndSessionControls -State $State
}

function New-EndSessionForm {
    param($Run)
    $form = New-Object Windows.Forms.Form
    $form.Text = 'Everyday Button - End of day'
    $form.ClientSize = [Drawing.Size]::new(1120, 780)
    $form.MinimumSize = [Drawing.Size]::new(900, 650)
    $form.StartPosition = 'CenterScreen'
    $form.Font = [Drawing.Font]::new('Segoe UI', 10)
    $header = New-Object Windows.Forms.Label
    $header.Dock = 'Top'
    $header.Height = 65
    $header.Padding = [Windows.Forms.Padding]::new(10)
    $header.Text = 'Work through the numbered steps from top to bottom. Skip any step you do not need. Nothing closes or stops until you confirm.'
    $steps = New-Object Windows.Forms.FlowLayoutPanel
    $steps.Dock = 'Left'
    $steps.Width = 380
    $steps.FlowDirection = 'TopDown'
    $steps.WrapContents = $false
    $steps.AutoScroll = $true
    $steps.Padding = [Windows.Forms.Padding]::new(10, 0, 10, 10)
    $newButton = {
        param([string]$Text, [int]$Width = 350)
        $button = New-Object Windows.Forms.Button
        $button.Text = $Text
        $button.Width = $Width
        $button.Height = 40
        $button.TextAlign = 'MiddleLeft'
        $button.Margin = [Windows.Forms.Padding]::new(0, 3, 0, 3)
        $button
    }
    $review = & $newButton "1. Review today's tasks"
    $prepare = & $newButton '2. Prepare next workday...'
    $refresh = & $newButton '3. Refresh open-app list'
    $close = & $newButton '4. Close selected apps...'
    $keep = & $newButton '    Keep current app open / next' 320
    $keep.Margin = [Windows.Forms.Padding]::new(30, 0, 0, 3)
    $keep.Height = 32
    $terminals = & $newButton '5. Close other terminals...'
    $tray = & $newButton '6. Quit Teams / Copilot / tray apps...'
    $docker = & $newButton '7. Stop Docker...'
    $ollama = & $newButton '8. Stop Ollama (after summary)...'
    $reviewed = New-Object Windows.Forms.CheckBox
    $reviewed.Text = '9. I saved my work and checked cloud sync, terminal jobs, and updates/installers.'
    $reviewed.Width = 350
    $reviewed.Height = 60
    $shutdown = & $newButton '10. Shut down Windows...'
    $steps.Controls.AddRange(@($review, $prepare, $refresh, $close, $keep, $terminals, $tray, $docker, $ollama, $reviewed, $shutdown))

    $busyPanel = New-Object Windows.Forms.FlowLayoutPanel
    $busyPanel.Dock = 'Top'
    $busyPanel.Height = 36
    $busy = New-Object Windows.Forms.ProgressBar
    $busy.Style = 'Marquee'
    $busy.MarqueeAnimationSpeed = 30
    $busy.Width = 160
    $busy.Visible = $false
    $busyLabel = New-Object Windows.Forms.Label
    $busyLabel.AutoSize = $true
    $busyLabel.Font = [Drawing.Font]::new('Segoe UI', 10, [Drawing.FontStyle]::Bold)
    $busyLabel.Visible = $false
    $busyPanel.Controls.AddRange(@($busy, $busyLabel))

    $grid = New-Object Windows.Forms.DataGridView
    $grid.Dock = 'Fill'
    $grid.AllowUserToAddRows = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.RowHeadersVisible = $false
    $check = New-Object Windows.Forms.DataGridViewCheckBoxColumn
    $check.HeaderText = 'Close'
    $check.Width = 55
    [void]$grid.Columns.Add($check)
    foreach ($name in @('Application', 'Window', 'Status')) {
        $column = New-Object Windows.Forms.DataGridViewTextBoxColumn
        $column.HeaderText = $name
        $column.ReadOnly = $true
        $column.AutoSizeMode = 'Fill'
        [void]$grid.Columns.Add($column)
    }
    $manual = New-Object Windows.Forms.TextBox
    $manual.Dock = 'Bottom'
    $manual.Height = 100
    $manual.Multiline = $true
    $manual.ReadOnly = $true
    $manual.ScrollBars = 'Vertical'
    $status = New-Object Windows.Forms.Label
    $status.Dock = 'Bottom'
    $status.Height = 55
    $log = New-Object Windows.Forms.TextBox
    $log.Dock = 'Bottom'
    $log.Height = 120
    $log.Multiline = $true
    $log.ReadOnly = $true
    $log.ScrollBars = 'Vertical'
    $right = New-Object Windows.Forms.Panel
    $right.Dock = 'Fill'
    $ai = New-WorkdaySummaryPanel -Purpose Reflection
    $right.Controls.AddRange(@($grid, $busyPanel, $manual, $status, $log, $ai))
    $form.Controls.AddRange(@($right, $steps, $header))
    $stepButtons = @(
        @{ Index = 1; Key = 'Review'; Button = $review }
        @{ Index = 2; Key = 'Prepare'; Button = $prepare }
        @{ Index = 3; Key = 'Refresh'; Button = $refresh }
        @{ Index = 4; Key = 'Close'; Button = $close }
        @{ Index = 5; Key = 'Terminals'; Button = $terminals }
        @{ Index = 6; Key = 'Tray'; Button = $tray }
        @{ Index = 7; Key = 'Docker'; Button = $docker }
        @{ Index = 8; Key = 'Ollama'; Button = $ollama }
        @{ Index = 10; Key = 'Shutdown'; Button = $shutdown }
    ) | ForEach-Object { $_.Label = $_.Button.Text; [pscustomobject]$_ }
    $state = [pscustomobject]@{
        Form = $form; Grid = $grid; Manual = $manual; Status = $status; Log = $log
        ReviewTasks = $review; PrepareNext = $prepare; Refresh = $refresh; CloseApps = $close; KeepOpen = $keep
        CloseTerminals = $terminals; AI = $ai.Tag; QueueKey = 'Close'
        QuitTray = $tray; StopDocker = $docker; StopOllama = $ollama; Reviewed = $reviewed; Shutdown = $shutdown
        Busy = $busy; BusyLabel = $busyLabel; StepButtons = $stepButtons
        Completed = [Collections.Generic.HashSet[string]]::new(); LastStep = 0
        Queue = $null; Worker = $null; Pending = $null; MonitorFailed = $false; AutoSummaryStarted = $false
        Run = $Run; WorkerStarted = $null; WorkerClock = $null; WorkerName = ''; WorkerKey = ''
        CorePath = "$PSScriptRoot\Workday-EndSession.ps1"
        Pulse    = [Windows.Forms.Timer]::new()
    }
    $form.Tag = $state
    $review.Add_Click({
            Invoke-EndSessionUiAction -State $state -Name 'Review daily tasks and focus summary' -StepKey 'Review' -Action {
                Open-EndSessionTasks
                $summary = Get-DailyTaskSummary
                $state.Reviewed.Checked = $false
                Write-EndSessionMessage -State $state -Message "$($summary.Completed) completed; $($summary.Open) open; $($summary.FocusBlocks) focus blocks ($($summary.FocusMinutes) min). Mark [x], save in Notepad++, then prepare the next workday."
            }
            # Without a preparation step, opening the review is the last chance to read Outlook before apps close.
            if ($state.Completed.Contains('Review') -and -not (Get-WorkdayConfiguration).EndOfDay.PrepareNextWeekday) { Start-EndSessionAutoSummary -State $state }
        }.GetNewClosure())
    $prepare.Add_Click({
            Invoke-EndSessionUiAction -State $state -Name 'Prepare next workday' -StepKey 'Prepare' -Action { Prepare-EndSessionNextWorkday -State $state }
            # Preparation confirms that today's tasks were reviewed and saved, so the summary can read them now.
            if ($state.Completed.Contains('Prepare')) { Start-EndSessionAutoSummary -State $state }
        }.GetNewClosure())
    $refresh.Add_Click({ Invoke-EndSessionUiAction -State $state -Name 'Refresh final checklist' -StepKey 'Refresh' -Action { Refresh-EndSessionList -State $state } }.GetNewClosure())
    $close.Add_Click({ Invoke-EndSessionUiAction -State $state -Name 'Request app closure' -Action { Start-EndSessionCloseSelection -State $state } }.GetNewClosure())
    $terminals.Add_Click({ Invoke-EndSessionUiAction -State $state -Name 'Confirm terminal closure' -Action { Start-EndSessionTerminalSelection -State $state } }.GetNewClosure())
    $keep.Add_Click({ Skip-EndSessionActiveWindow -Queue $state.Queue; Update-EndSessionProgress -State $state }.GetNewClosure())
    $tray.Add_Click({ Invoke-EndSessionUiAction -State $state -Name 'Confirm tray app quit' -Action { Start-EndSessionBackgroundStop -State $state -Application Tray } }.GetNewClosure())
    $docker.Add_Click({ Invoke-EndSessionUiAction -State $state -Name 'Confirm Docker stop' -Action { Start-EndSessionBackgroundStop -State $state -Application Docker } }.GetNewClosure())
    $ollama.Add_Click({ Invoke-EndSessionUiAction -State $state -Name 'Confirm Ollama stop' -Action { Start-EndSessionBackgroundStop -State $state -Application Ollama } }.GetNewClosure())
    $shutdown.Add_Click({ Invoke-EndSessionUiAction -State $state -Name 'Confirm Windows shutdown' -Action { Request-EndSessionShutdown -State $state } }.GetNewClosure())
    $reviewed.Add_CheckedChanged({
            if ($state.Reviewed.Checked -and $state.LastStep -lt 9) { $state.LastStep = 9 }
            Update-EndSessionControls -State $state
        }.GetNewClosure())
    $state.Pulse.Interval = 500
    $state.Pulse.Add_Tick({
            try { Update-EndSessionProgress -State $state }
            catch {
                $state.Pulse.Stop()
                $state.MonitorFailed = $true
                Update-EndSessionControls -State $state
                Write-EndSessionMessage -State $state -Message "Monitor stopped: $($_.Exception.Message). Finish manually; no forced actions were taken."
            }
        }.GetNewClosure())
    $form.Add_Shown({
            Invoke-EndSessionUiAction -State $state -Action { Refresh-EndSessionList -State $state }
            $state.Pulse.Start()
        }.GetNewClosure())
    $form.Add_FormClosing({
            param($sender, $eventArgs)
            if ($state.Worker -and -not $state.Pending.IsCompleted) {
                $eventArgs.Cancel = $true
                [void][Windows.Forms.MessageBox]::Show($sender, 'Wait for the background stop operation to finish before closing.', 'Operation still running')
            } elseif ($state.Worker) {
                Invoke-EndSessionUiAction -State $state -Name 'Finish background stop' -Action { Update-EndSessionProgress -State $state }
            }
        }.GetNewClosure())
    $form.Add_FormClosed({
            $state.Pulse.Stop()
            $state.Pulse.Dispose()
            if ($state.Worker) { $state.Worker.Dispose() }
            Stop-WorkdaySummaryWorker -State $state.AI
        }.GetNewClosure())
    Update-EndSessionControls -State $state
    return $form
}

if ($MyInvocation.InvocationName -ne '.') {
    Initialize-WorkdayConfiguration -Path $ConfigPath
    $created = $false
    $mutex = [Threading.Mutex]::new($false, (Get-WorkdayMutexName -Mode EndSession), [ref]$created)
    if (-not $created) { $mutex.Dispose(); exit 0 }
    $run = $null
    try {
        # Choose the task folder before the window and its review, preparation or summary helpers start.
        if ($ChooseTaskFolder -or (Test-WorkdayTaskFolderNeeded -Entry End)) {
            $null = Resolve-WorkdayTaskFolder -Interactive:([Environment]::UserInteractive) -Choose:$ChooseTaskFolder
        }
        $run = New-WorkdayRun -Kind end-of-day
        Initialize-WorkdayForms
        Initialize-DesktopInterop
        $form = New-EndSessionForm -Run $run
        $form.Add_Shown({
                param($sender, $eventArgs)
                [EverydayButton.Desktop]::RevealWindow($sender.Handle)
            })
        try { [Windows.Forms.Application]::Run($form) }
        finally { $form.Dispose(); [Windows.Forms.Application]::ExitThread() }
    } catch {
        Write-Error $_ -ErrorAction Continue
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'End session failed; finish saving and closing manually.')
        exit 1
    } finally { if ($run) { Complete-WorkdayRun -Run $run }; $mutex.Dispose() }
    exit 0
}
