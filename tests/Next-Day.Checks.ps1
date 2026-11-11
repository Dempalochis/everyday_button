$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\End-Session.ps1"
. "$PSScriptRoot\Test-Helpers.ps1"
function Assert {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}
function Assert-Throws {
    param([scriptblock]$Action, [string]$Pattern)
    try { & $Action } catch {
        Assert ($_.Exception.Message -like $Pattern) "Unexpected error: $($_.Exception.Message)"
        return
    }
    throw "Expected error: $Pattern"
}
function Write-TestDay {
    param([string]$Date, [string]$Text)
    $path = Get-DailyTaskPath -Date ([datetime]$Date)
    [void][IO.Directory]::CreateDirectory((Split-Path $path))
    [IO.File]::WriteAllText($path, $Text, [Text.UTF8Encoding]::new($false))
    return $path
}
$fixture = New-WorkdayTestFixture
Initialize-WorkdayForms
try {
    $text = "Project Alpha`r`n`t[] First`r`n`t[ ] Second`r`n`t[  ] Third`r`n`t[x] Done`r`nProject Beta`r`n`t[X] Done too`r`n`t[ ] `r`nNotes`r`nNotes are preserved."
    $tasks = @(Read-WorkdayTasks -Text $text)
    Assert ($tasks.Count -eq 5 -and @(Get-UnfinishedTasks -Text $text).Count -eq 3) 'Flexible empty checkboxes or completed task exclusion failed.'
    Assert ($tasks[0].Project -eq 'Project Alpha' -and $tasks[0].Indent -eq "`t") 'Project or indentation was lost.'
    $meetingsText = "[meetings:start]`r`n[] not a task`r`n[meetings:end]"
    Assert (@(Read-WorkdayTasks -Text $meetingsText).Count -eq 0) 'Calendar content was mistaken for a task.'
    $old = Write-TestDay '2026-12-30' "Alpha`r`n[] Forgotten`r`n[] Duplicate`r`n[] Finished later`r`n[] Wording A"
    $latest = Write-TestDay '2026-12-31' "Alpha`r`n[  ] Duplicate`r`n[x] Finished later`r`n[] Wording B"
    $target = Write-TestDay '2027-01-01' "Notes`r`nKeep my personal notes.`r`nAlpha`r`n[] Already planned`r`n[] Finished later"
    $plan = New-NextWorkdayPlan -Date ([datetime]'2027-01-01')
    Assert ($plan.Recovery -and $plan.Tasks.Count -eq 6) 'Historical recovery or existing-target merge omitted candidates.'
    Assert (@($plan.Tasks | Where-Object Text -EQ Duplicate).Count -eq 1) 'Historical duplicates were not collapsed.'
    Assert (($plan.Tasks | Where-Object Text -EQ 'Finished later').Status -eq 'Completed') 'An existing future task resurrected work marked completed in the latest day.'
    Assert (($plan.Tasks | Where-Object Text -EQ 'Forgotten').Origin -like '*Older task*') 'Old candidates were not flagged for manual review.'
    $future = [pscustomobject]@{
        Project = 'Beta'; Text = 'Prepare slides'; Status = 'Deferred'; Planned = '2027-01-08'
        Meeting = '2027-01-11 09:00-10:00 Demo'; Indent = "`t"
    }
    $all = @($plan.Tasks) + @($future)
    $content = ConvertTo-NextWorkdayDocument -Plan $plan -Tasks $all -MeetingLines @('2027-01-11 09:00-10:00 Demo')
    Assert ($content.Contains('Keep my personal notes.') -and $content.Contains('[backlog:reviewed]')) 'Preview lost notes or the recovery checkpoint.'
    $roundTrip = @(Read-WorkdayTasks -Text $content)
    Assert ($roundTrip.Count -eq 7) 'Preview duplicated or lost tasks.'
    $deferred = $roundTrip | Where-Object Text -EQ 'Prepare slides'
    Assert ($deferred.Planned -eq '2027-01-08' -and $deferred.Meeting -like '*Demo*' -and $deferred.Project -eq 'Beta') 'Deferred task or meeting association failed to round-trip.'
    $future.Planned = ''
    Assert-Throws { ConvertTo-NextWorkdayDocument -Plan $plan -Tasks @($future) } '*Deferred tasks need*'
    $future.Planned = '2027-01-08'
    Assert-Throws { ConvertTo-NextWorkdayDocument -Plan $plan -Tasks @($future, $future) } '*Duplicate task*'
    & {
        function Get-AppWindow { return @{ Handle = 1 } }
        Assert-Throws { Save-NextWorkdayPlan -Plan $plan -Content $content } '*Close*Notepad++*'
    }
    & {
        function Get-AppWindow { return $null }
        function Get-Process { return @() }
        $null = Save-NextWorkdayPlan -Plan $plan -Content $content
        Assert ((Read-TaskText -Path $target) -ceq $content) 'Saved preview differed from reviewed content.'
        Assert ((Read-TaskText -Path $latest).Contains('[x] Finished later')) 'Source files were modified.'
        $again = New-NextWorkdayPlan -Date ([datetime]'2027-01-04')
        Assert (-not $again.Recovery -and @($again.Tasks | Where-Object Text -EQ 'Forgotten').Count -eq 1) 'One-time recovery ran again or lost the consolidated backlog.'
        Assert (($again.Tasks | Where-Object Text -EQ 'Prepare slides').Status -eq 'Deferred') 'A future task lost its deferred status.'
        $sameDay = New-NextWorkdayPlan -Date ([datetime]'2027-01-01')
        [IO.File]::AppendAllText($target, "`r`nNotes changed during review.")
        Assert-Throws { Save-NextWorkdayPlan -Plan $sameDay -Content 'Do not write' } '*next-day file changed*'
        Assert ((Read-TaskText -Path $target).Contains('Notes changed during review.')) 'A stale merge overwrote newer destination notes.'
        Assert-Throws { Save-NextWorkdayPlan -Plan $again -Content 'Do not write' } '*source task file changed*'
        Assert (-not [IO.File]::Exists($again.Path)) 'A stale review still created a file.'
    }
    & {
        function Get-AppWindow { return $null }
        function Get-Process { return @{ Id = 123 } }
        Assert-Throws { Assert-NextWorkdayTargetClosed -Plan $plan } '*Inactive tabs*'
    }
    $morning = New-DailyTaskFile -Date ([datetime]'2027-01-04')
    $morningText = Read-TaskText -Path $morning
    Assert ($morningText -like '*Forgotten*' -and $morningText -like '*planned:2027-01-08*' -and
        $morningText.Contains('[backlog:reviewed]')) 'Morning fallback lost recovered or scheduled tasks.'
    Assert (-not $morningText.Contains('Finished later')) 'Completed tasks were carried forward.'
    Assert ((Get-WorkdayMorningTaskList -Date ([datetime]'2027-01-04')) -like '*6 unfinished tasks*Consolidated backlog*') 'Morning full-backlog display omitted tasks.'
    $dates = @(Get-WorkdayWorkingDates -Start ([datetime]'2027-01-01'))
    Assert ($dates.Count -eq 10 -and $dates[-1] -eq [datetime]'2027-01-14' -and
        -not @($dates | Where-Object DayOfWeek -In @('Saturday', 'Sunday')).Count) 'Ten-workday window did not skip weekends across the year boundary.'
    & {
        . "$PSScriptRoot\..\Workday-Calendar.ps1"
        function Read-OutlookCalendar {
            param($Day, $EndDate)
            Assert ($Day -eq [datetime]'2027-01-01' -and $EndDate -eq [datetime]'2027-01-15') 'Calendar query did not cover exactly ten weekdays.'
            @(
                @{ Start = '2027-01-02T09:00:00'; End = '2027-01-02T10:00:00'; Subject = 'Weekend only' }
                @{ Start = '2027-01-03T00:00:00'; End = '2027-01-05T00:00:00'; Subject = 'Spanning all-day event' }
                @{ Start = '2027-01-04T09:00:00'; End = '2027-01-04T10:00:00'; Subject = 'Recurring occurrence' }
                @{ Start = '2027-01-11T09:00:00'; End = '2027-01-11T10:00:00'; Subject = 'Recurring occurrence' }
                @{ Start = '2027-01-15T00:00:00'; End = '2027-01-15T01:00:00'; Subject = 'Outside range' }
            )
        }
        $meetings = @(Read-WorkdayCalendar -Day ([datetime]'2027-01-01') -WorkingDays 10)
        Assert ($meetings.Count -eq 3 -and @($meetings | Where-Object Subject -EQ 'Recurring occurrence').Count -eq 2) 'Weekday filtering lost occurrences/all-day overlaps or included weekend-only events.'
    }
    & {
        function Start-Process {
            param($ArgumentList)
            Assert ($ArgumentList -like '*-WorkingDays 10*ResultPath*') 'Calendar range was not passed to its isolated helper.'
            $process = [pscustomobject]@{ Handle = 1; Id = 987654; ExitCode = 0 }
            $process | Add-Member ScriptMethod WaitForExit { param($Milliseconds); if ($null -ne $Milliseconds) { return $false } }
            $process | Add-Member ScriptMethod Dispose {}
            return $process
        }
        function Stop-Process { param($Id); Assert ($Id -eq 987654) 'Calendar cleanup targeted Outlook instead of its helper.' }
        $read = Start-CalendarRead -Date ([datetime]'2027-01-01') -WorkingDays 10
        [IO.File]::WriteAllText($read.ResultPath, '[{"Start":"2027-01-04T09:00:00","Time":"09:00-10:00","Subject":"Review"}]')
        $meetings = @(Receive-CalendarRead -Read $read)
        Assert ($meetings.Count -eq 1 -and $meetings[0].Subject -eq 'Review' -and $read.Done) 'A completed calendar result waited for process teardown.'
        Assert (-not [IO.File]::Exists($read.ResultPath)) 'Calendar result remained on disk.'
        foreach ($json in @('[]', '[{"Subject":"One"},{"Subject":"Two"}]')) {
            $read = Start-CalendarRead -Date ([datetime]'2027-01-01') -WorkingDays 10
            [IO.File]::WriteAllText($read.ResultPath, $json)
            $meetings = @(Receive-CalendarRead -Read $read)
            $expected = if ($json -eq '[]') { 0 } else { 2 }
            Assert ($meetings.Count -eq $expected) "Calendar JSON collection was nested or an empty calendar became a meeting (expected $expected, got $($meetings.Count))."
        }
    }
    (Get-WorkdayConfiguration).AI.Synthetic = $true
    $uiPlan = New-NextWorkdayPlan -Date ([datetime]'2027-01-05')
    $form = New-NextWorkdayForm -Plan $uiPlan
    try {
        $form.Show()
        [Windows.Forms.Application]::DoEvents()
        $state = $form.Tag
        Assert ($state.CalendarStatus.Text -like '*synthetic mode*') 'Synthetic planning read real Outlook.'
        $before = $state.Grid.Rows.Count
        $state.NewProject.Text = 'New project'; $state.NewDescription.Text = 'Write test report'
        $state.Add.PerformClick()
        Assert ($state.Grid.Rows.Count -eq $before + 1 -and -not $state.NewDescription.Text) 'New-task entry was not added.'
        $index = $state.Meetings.Rows.Add(@('2027-01-11', '09:00-10:00', 'Demo'))
        $state.Meetings.Rows[$index].Tag = '2027-01-11 09:00-10:00 Demo'
        $state.Tabs.SelectedIndex = 1
        $state.CreateMeeting.PerformClick()
        Assert ($state.Grid.Rows[$state.Grid.Rows.Count - 1].Cells['Meeting'].Value -like '*Demo*') 'Meeting-task creation lost the link.'
        $state.Tabs.SelectedIndex = 1
        $state.Grid.CurrentCell = $state.Grid.Rows[0].Cells['Task']
        $state.LinkMeeting.PerformClick()
        Assert ($state.Grid.Rows[0].Cells['Meeting'].Value -like '*Demo*') 'An existing task could not be linked to a meeting.'
        $state.Reviewed.Checked = $true
        $state.Build.PerformClick()
        Assert ($state.Save.Enabled -and $state.Preview.Text -like '*Write test report*') 'Review did not create a saveable preview.'
        $state.NewDescription.Text = 'Another task after preview'
        Assert (-not $state.Save.Enabled -and -not $state.Content) 'A new-task draft left an obsolete preview saveable.'
        $state.NewDescription.Clear()
        $state.Build.PerformClick()
        $state.Grid.Rows[0].Cells['Task'].Value = 'Changed after preview'
        Assert (-not $state.Save.Enabled -and -not $state.Content) 'Editing tasks did not invalidate the reviewed preview.'
        $form.Close()
        Assert (-not [IO.File]::Exists($uiPlan.Path)) 'Closing/cancelling the dialog saved a plan.'
    }
    finally { $form.Dispose(); [Windows.Forms.Application]::ExitThread() }
}
finally { Remove-WorkdayTestFixture -Fixture $fixture }
Write-Host 'Flexible tasks, grouped recovery, safe merging, meetings and next-day UI checks passed.'
