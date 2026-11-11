function Get-NextDayGridTasks {
    param($Grid)
    [void]$Grid.EndEdit()
    foreach ($row in $Grid.Rows) {
        [pscustomobject]@{
            Project = ([string]$row.Cells['Project'].Value).Trim()
            Text    = ([string]$row.Cells['Task'].Value).Trim()
            Status  = [string]$row.Cells['Status'].Value
            Planned = ([string]$row.Cells['Planned'].Value).Trim()
            Meeting = ([string]$row.Cells['Meeting'].Value).Trim()
            Indent  = if ($row.Tag) { $row.Tag.Indent } else { '' }
        }
    }
}

function Add-NextDayTaskRow {
    param($Grid, $Task)
    $index = $Grid.Rows.Add(@($Task.Project, $Task.Text, $Task.Status, $Task.Planned, $Task.Meeting, $Task.Origin))
    $Grid.Rows[$index].Tag = $Task
}

function Update-NextDayMeetings {
    param($State)
    if (-not $State.Read) { return }
    $read = $State.Read
    if (-not [IO.File]::Exists($read.ResultPath) -and -not $read.Process.WaitForExit(0) -and
        $read.Clock.Elapsed.TotalSeconds -lt $read.TimeoutSeconds) { return }
    try {
        $meetings = @(Receive-CalendarRead -Read $read)
        $State.MeetingLines = @(
            foreach ($meeting in ($meetings | Sort-Object Start)) {
                $subject = if ((Get-WorkdayConfiguration).Planning.IncludeMeetingSubjects) {
                    $meeting.Subject -replace '[\r\n]+', ' '
                } else { 'Meeting (subject hidden)' }
                $label = "$(([datetime]$meeting.Start).ToString('yyyy-MM-dd')) $($meeting.Time) $subject"
                $index = $State.Meetings.Rows.Add(@(([datetime]$meeting.Start).ToString('yyyy-MM-dd'), $meeting.Time, $subject))
                $State.Meetings.Rows[$index].Tag = $label
                $label
            }
        )
        if (-not $State.MeetingLines.Count) { $State.MeetingLines = @('No meetings found in the default classic Outlook calendar for these 10 weekdays.') }
        $State.CalendarStatus.Text = 'Calendar loaded. Select a meeting to create a task or link a selected task; nothing is added automatically.'
        $State.CalendarFailed = $false
    } catch {
        $State.MeetingLines = @("Calendar unavailable: $($_.Exception.Message)")
        $State.CalendarStatus.Text = $State.MeetingLines[0] + ' Retry, or explicitly save without the meeting list.'
        $State.CalendarFailed = $true
    } finally {
        $State.Read = $null
        $State.Content = $null
        $State.Save.Enabled = $false
        $State.Reload.Enabled = $true
    }
}

function Start-NextDayMeetings {
    param($State)
    $State.Meetings.Rows.Clear()
    $State.Content = $null
    $State.Save.Enabled = $false
    $State.MeetingLines = @()
    $State.Reload.Enabled = $false
    try {
        if ((Get-WorkdayConfiguration).AI.Synthetic) {
            $State.CalendarFailed = $true
            $State.MeetingLines = @('Calendar not read in synthetic mode; no real Outlook data was accessed.')
            $State.CalendarStatus.Text = $State.MeetingLines[0]
            $State.Reload.Enabled = $true
            return
        }
        $State.Read = Start-CalendarRead -Date $State.Plan.Date -WorkingDays 10
        $State.CalendarStatus.Text = 'Reading the next 10 weekdays in the background. You can review and add tasks while waiting.'
    } catch {
        $State.CalendarFailed = $true
        $State.MeetingLines = @("Calendar unavailable: $($_.Exception.Message)")
        $State.CalendarStatus.Text = $State.MeetingLines[0]
        $State.Reload.Enabled = $true
    }
}

function New-NextWorkdayForm {
    param($Plan)
    $form = New-Object Windows.Forms.Form
    $form.Text = "Prepare next day - $($Plan.Date.ToString('yyyy-MM-dd'))"
    $form.ClientSize = [Drawing.Size]::new(1150, 800)
    $form.MinimumSize = [Drawing.Size]::new(950, 650)
    $form.StartPosition = 'CenterParent'
    $form.Font = [Drawing.Font]::new('Segoe UI', 10)
    $tabs = New-Object Windows.Forms.TabControl
    $tabs.Dock = 'Fill'
    $tasksPage = New-Object Windows.Forms.TabPage
    $tasksPage.Text = '1. Unfinished + new tasks'
    $meetingPage = New-Object Windows.Forms.TabPage
    $meetingPage.Text = '2. Upcoming meetings'
    $previewPage = New-Object Windows.Forms.TabPage
    $previewPage.Text = '3. Preview'
    $tabs.TabPages.AddRange(@($tasksPage, $meetingPage, $previewPage))
    $grid = New-Object Windows.Forms.DataGridView
    $grid.Dock = 'Fill'; $grid.AllowUserToAddRows = $false; $grid.AllowUserToDeleteRows = $false
    $grid.RowHeadersVisible = $false; $grid.SelectionMode = 'FullRowSelect'; $grid.MultiSelect = $false
    foreach ($name in @('Project', 'Task', 'Status', 'Planned', 'Meeting', 'Origin')) {
        $column = if ($name -eq 'Status') { New-Object Windows.Forms.DataGridViewComboBoxColumn }
        else { New-Object Windows.Forms.DataGridViewTextBoxColumn }
        $column.Name = $name; $column.HeaderText = $name
        if ($name -eq 'Status') { $column.Items.AddRange(@('Open', 'Completed', 'Deferred', 'Removed')) }
        $column.Width = switch ($name) { Task { 310 } Meeting { 240 } Origin { 240 } default { 125 } }
        if ($name -eq 'Origin') { $column.ReadOnly = $true }
        if ($name -eq 'Planned') { $column.HeaderText = 'Work date (yyyy-MM-dd)' }
        [void]$grid.Columns.Add($column)
    }
    foreach ($task in $Plan.Tasks) { Add-NextDayTaskRow -Grid $grid -Task $task }
    $intro = New-Object Windows.Forms.Label
    $intro.Dock = 'Top'; $intro.Height = 85
    $intro.Text = "All open tasks carry forward by default. Edit descriptions/projects; choose Completed or Removed explicitly. Deferred tasks need a future Work date and stay in the backlog. Source files are never modified.`r`n" +
    $(if ($Plan.Recovery) { 'ONE-TIME RECOVERY: older candidates may have changed wording or been completed elsewhere. Review their Origin carefully; only exact project/description matches can be deduplicated automatically.' }
        else { 'The consolidated backlog is taken from the latest saved day and merged with any existing next-day tasks.' })
    $new = New-Object Windows.Forms.FlowLayoutPanel
    $new.Dock = 'Bottom'; $new.Height = 100
    $prompt = New-Object Windows.Forms.Label
    $prompt.Text = 'What new tasks need to be added for the next day?'; $prompt.Width = 1080; $prompt.Height = 25
    $project = New-Object Windows.Forms.TextBox
    $project.Width = 180
    $description = New-Object Windows.Forms.TextBox
    $description.Width = 400
    $date = New-Object Windows.Forms.DateTimePicker
    $date.Format = 'Custom'; $date.CustomFormat = 'yyyy-MM-dd'; $date.Value = $Plan.Date; $date.Width = 145
    $add = New-Object Windows.Forms.Button
    $add.Text = 'Add task'; $add.Width = 130
    $hint = New-Object Windows.Forms.Label
    $hint.Text = 'Project (optional) | Task description | Work date. Leave all new-task fields empty if there are no additions.'
    $hint.Width = 1080; $hint.Height = 25
    $new.Controls.AddRange(@($prompt, $project, $description, $date, $add, $hint))
    $tasksPage.Controls.AddRange(@($grid, $intro, $new))
    $meetings = New-Object Windows.Forms.DataGridView
    $meetings.Dock = 'Fill'; $meetings.ReadOnly = $true; $meetings.AllowUserToAddRows = $false
    $meetings.AllowUserToDeleteRows = $false; $meetings.SelectionMode = 'FullRowSelect'; $meetings.MultiSelect = $false
    $meetings.AutoSizeColumnsMode = 'Fill'
    foreach ($name in @('Date', 'Time', 'Subject')) { [void]$meetings.Columns.Add($name, $name) }
    $calendarStatus = New-Object Windows.Forms.Label
    $calendarStatus.Dock = 'Top'; $calendarStatus.Height = 70
    $calendarButtons = New-Object Windows.Forms.FlowLayoutPanel
    $calendarButtons.Dock = 'Bottom'; $calendarButtons.Height = 80
    $reload = New-Object Windows.Forms.Button
    $reload.Text = 'Reload calendar'; $reload.Width = 160
    $create = New-Object Windows.Forms.Button
    $create.Text = 'Create meeting task'; $create.Width = 200
    $link = New-Object Windows.Forms.Button
    $link.Text = 'Link selected task'; $link.Width = 180
    $meetingHint = New-Object Windows.Forms.Label
    $dates = @(Get-WorkdayWorkingDates -Start $Plan.Date)
    $meetingHint.Text = "$($dates[0].ToString('yyyy-MM-dd')) through $($dates[-1].ToString('yyyy-MM-dd')): 10 weekdays (public holidays not excluded). To link: select a task on tab 1, then a meeting here. Edit the new task and work date on tab 1."
    $meetingHint.Width = 1050; $meetingHint.Height = 45
    $calendarButtons.Controls.AddRange(@($reload, $create, $link, $meetingHint))
    $meetingPage.Controls.AddRange(@($meetings, $calendarStatus, $calendarButtons))
    $preview = New-Object Windows.Forms.TextBox
    $preview.Dock = 'Fill'; $preview.Multiline = $true; $preview.ReadOnly = $true; $preview.ScrollBars = 'Both'
    $previewPage.Controls.Add($preview)
    $footer = New-Object Windows.Forms.FlowLayoutPanel
    $footer.Dock = 'Bottom'; $footer.Height = 95
    $reviewed = New-Object Windows.Forms.CheckBox
    $reviewed.Width = 1080; $reviewed.Height = 30
    $reviewed.Text = 'I reviewed the unfinished list and older recovery candidates, and added any new tasks I need.'
    $reviewed.Checked = -not $Plan.Recovery
    $build = New-Object Windows.Forms.Button
    $build.Text = 'Preview next day'; $build.Width = 180
    $save = New-Object Windows.Forms.Button
    $save.Text = 'Confirm and save'; $save.Width = 180; $save.Enabled = $false
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = 'Cancel'; $cancel.DialogResult = 'Cancel'
    $footer.Controls.AddRange(@($reviewed, $build, $save, $cancel))
    $form.Controls.AddRange(@($tabs, $footer))
    $form.CancelButton = $cancel
    $state = [pscustomobject]@{
        Form = $form; Plan = $Plan; Grid = $grid; Meetings = $meetings; CalendarStatus = $calendarStatus
        Read = $null; MeetingLines = @(); CalendarFailed = $false; Reload = $reload
        Content = $null; Save = $save; Preview = $preview; Tabs = $tabs; Reviewed = $reviewed
        NewProject = $project; NewDescription = $description; NewDate = $date; Add = $add
        Build = $build; CreateMeeting = $create; LinkMeeting = $link; SavedPath = $null
        Pulse = [Windows.Forms.Timer]::new()
    }
    $form.Tag = $state
    $grid.Add_CellValueChanged({ $state.Content = $null; $state.Save.Enabled = $false }.GetNewClosure())
    $grid.Add_CellBeginEdit({ $state.Content = $null; $state.Save.Enabled = $false }.GetNewClosure())
    $reviewed.Add_CheckedChanged({ $state.Content = $null; $state.Save.Enabled = $false }.GetNewClosure())
    $project.Add_TextChanged({ $state.Content = $null; $state.Save.Enabled = $false }.GetNewClosure())
    $description.Add_TextChanged({ $state.Content = $null; $state.Save.Enabled = $false }.GetNewClosure())
    $date.Add_ValueChanged({ $state.Content = $null; $state.Save.Enabled = $false }.GetNewClosure())
    $add.Add_Click({
            if ([string]::IsNullOrWhiteSpace($state.NewDescription.Text)) {
                [void][Windows.Forms.MessageBox]::Show($state.Form, 'Enter a task description first.', 'Task required')
                return
            }
            Add-NextDayTaskRow -Grid $state.Grid -Task ([pscustomobject]@{
                    Project = $state.NewProject.Text.Trim(); Text = $state.NewDescription.Text.Trim(); Status = 'Open'
                    Planned = $state.NewDate.Value.ToString('yyyy-MM-dd'); Meeting = ''; Origin = 'New task'; Indent = ''
                })
            $state.NewDescription.Clear()
        }.GetNewClosure())
    $create.Add_Click({
            if (-not $state.Meetings.CurrentRow) { return }
            Add-NextDayTaskRow -Grid $state.Grid -Task ([pscustomobject]@{
                    Project = $state.NewProject.Text.Trim(); Text = 'Prepare for meeting'; Status = 'Open'
                    Planned = $state.Plan.Date.ToString('yyyy-MM-dd'); Meeting = $state.Meetings.CurrentRow.Tag
                    Origin = 'Meeting task - edit description and work date'; Indent = ''
                })
            $state.Tabs.SelectedIndex = 0
            $state.Grid.CurrentCell = $state.Grid.Rows[$state.Grid.Rows.Count - 1].Cells['Task']
        }.GetNewClosure())
    $link.Add_Click({
            if (-not $state.Meetings.CurrentRow -or -not $state.Grid.CurrentRow) {
                [void][Windows.Forms.MessageBox]::Show($state.Form, 'Select an existing task on tab 1 and a meeting on tab 2 first.', 'Select task and meeting')
                return
            }
            $state.Grid.CurrentRow.Cells['Meeting'].Value = $state.Meetings.CurrentRow.Tag
            $state.Tabs.SelectedIndex = 0
        }.GetNewClosure())
    $reload.Add_Click({ Start-NextDayMeetings -State $state }.GetNewClosure())
    $build.Add_Click({
            try {
                if ($state.Read) { throw 'Wait for calendar collection to finish before previewing.' }
                if (-not $state.Reviewed.Checked) { throw 'Confirm that you reviewed the backlog and new tasks first.' }
                if (-not [string]::IsNullOrWhiteSpace($state.NewDescription.Text)) { throw 'Click Add task for your new task, or clear its description before previewing.' }
                $tasks = @(Get-NextDayGridTasks -Grid $state.Grid)
                $state.Content = ConvertTo-NextWorkdayDocument -Plan $state.Plan -Tasks $tasks -MeetingLines $state.MeetingLines
                $state.Preview.Text = $state.Content
                $state.Tabs.SelectedIndex = 2
                $state.Save.Enabled = $true
            } catch { [void][Windows.Forms.MessageBox]::Show($state.Form, $_.Exception.Message, 'Cannot preview', 'OK', 'Warning') }
        }.GetNewClosure())
    $save.Add_Click({
            try {
                if (-not $state.Content) { throw 'Generate and review the preview again before saving.' }
                $warning = if ($state.CalendarFailed) { 'Calendar data is unavailable. Save WITHOUT a verified meeting list?' }
                else { "Save the reviewed plan for $($state.Plan.Date.ToString('yyyy-MM-dd'))?" }
                if ([Windows.Forms.MessageBox]::Show($state.Form, $warning, 'Confirm next-day plan', 'YesNo', 'Question', 'Button2') -ne 'Yes') { return }
                $state.SavedPath = Save-NextWorkdayPlan -Plan $state.Plan -Content $state.Content
                $state.Form.DialogResult = 'OK'
                $state.Form.Close()
            } catch { [void][Windows.Forms.MessageBox]::Show($state.Form, $_.Exception.Message, 'Plan not saved', 'OK', 'Warning') }
        }.GetNewClosure())
    $state.Pulse.Interval = 250
    $state.Pulse.Add_Tick({ Update-NextDayMeetings -State $state }.GetNewClosure())
    $form.Add_Shown({ Start-NextDayMeetings -State $state; $state.Pulse.Start() }.GetNewClosure())
    $form.Add_FormClosed({
            $state.Pulse.Stop(); $state.Pulse.Dispose()
            Stop-CalendarRead -Read $state.Read
            $state.Read = $null
        }.GetNewClosure())
    return $form
}
