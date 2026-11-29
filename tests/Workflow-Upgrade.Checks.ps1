$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Start-Workday.ps1"
. "$PSScriptRoot\..\End-Session.ps1"
. "$PSScriptRoot\Test-Helpers.ps1"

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
    $config = Get-WorkdayConfiguration
    $focus = Read-WorkdayConfiguration -Path 'profiles\focus.psd1'
    Assert (-not $focus.Steps.Outlook -and $focus.Steps.Tasks -and $focus.Layout.Slots.Count -eq 2) 'Profile deep overrides failed.'
    $invalidBase = Import-PowerShellDataFile -LiteralPath "$PSScriptRoot\..\workday.config.psd1"
    $invalidBase.Steps.Typo = $true
    Assert-Throws { Test-WorkdayConfigurationKeys -Configuration $invalidBase } '*Unknown configuration setting: Steps.Typo*'
    $invalidBase.Steps.Remove('Typo')
    $invalidBase.Steps.Remove('Tasks')
    Assert-Throws { Test-WorkdayConfigurationKeys -Configuration $invalidBase } '*Missing configuration setting: Steps.Tasks*'
    $invalidPath = Join-Path $fixture.Root 'invalid.psd1'
    foreach ($invalid in @(
            "@{ Steps = @{ Tasks = 'false' } }",
            "@{ Timer = @{ LogCompletedSessions = 'false' } }",
            "@{ Logging = @{ RelativeRoot = '..\outside' } }",
            "@{ Planning = @{ RelativeRoot = '..\outside' } }",
            "@{ Unexpected = 1 }",
            "@{ Layout = @{ Monitor = 'Nowhere' } }",
            "@{ Layout = @{ Monitor = 'mouse' } }",
            "@{ Timer = @{ Minutes = 0 } }"
        )) {
        [IO.File]::WriteAllText($invalidPath, $invalid)
        Assert-Throws { Read-WorkdayConfiguration -Path $invalidPath } '*'
    }

    $prior = Get-DailyTaskPath -Date ([datetime]'2026-12-24')
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $prior))
    [IO.File]::WriteAllText($prior, "- [ ] Older unfinished task`r`n- [x] Already done`r`n- [ ] ")
    $recent = Get-DailyTaskPath -Date ([datetime]'2026-12-31')
    [IO.File]::WriteAllText($recent, "- [ ] Year-end task`r`n[X] Done this year`r`n- [ ] ")
    $january = New-DailyTaskFile -Date ([datetime]'2027-01-04')
    Assert ($january -like '*\2027\20270104 - day tasks.txt') 'Year rollover did not create the next year folder.'
    $text = Read-TaskText -Path $january
    Assert ($text.Contains('- [ ] Year-end task') -and -not $text.Contains('Already done') -and -not $text.Contains('Older unfinished')) 'Carry-over did not select only the most recent unfinished tasks.'
    [IO.File]::WriteAllText($january, 'Keep existing user content.')
    $null = New-DailyTaskFile -Date ([datetime]'2027-01-04')
    Assert ((Read-TaskText -Path $january) -eq 'Keep existing user content.') 'Existing task file was changed.'
    $gap = New-DailyTaskFile -Date ([datetime]'2026-12-30')
    Assert ((Read-TaskText -Path $gap).Contains('Older unfinished task')) 'Weekend/holiday gap or future-file filtering failed.'
    Assert ((Get-NextWorkday -Date ([datetime]'2027-01-01')) -eq [datetime]'2027-01-04') 'Next weekday did not skip the weekend.'
    $savedDrive = $env:EVERYDAY_BUTTON_TEST_ONEDRIVE
    try {
        $env:EVERYDAY_BUTTON_TEST_ONEDRIVE = ''
        Assert-Throws { Get-PlanningFolder } '*is not set*'
    } finally { $env:EVERYDAY_BUTTON_TEST_ONEDRIVE = $savedDrive }

    & {
        function Get-AppWindow { return $null }
        function Get-CalendarMeetings { return @(@{ Time = '09:00-10:00'; Subject = 'Budget $5' }) }
        $result = Update-DailyMeetings -Path $january
        Assert ($result.Status -eq 'Ready') 'Calendar refresh failed.'
        $text = Read-TaskText -Path $january
        Assert ($text.Contains('09:00-10:00 Budget $5') -and $text.Contains('Keep existing user content.')) 'Calendar header damaged subjects or tasks.'
        $null = Update-DailyMeetings -Path $january
        Assert ([regex]::Matches((Read-TaskText -Path $january), '\[meetings:start\]').Count -eq 1) 'Calendar refresh duplicated its header.'
        function Get-AppWindow { return @{ Handle = 123 } }
        function Get-CalendarMeetings { throw 'An open task file must not be changed.' }
        $before = Read-TaskText -Path $january
        Assert ((Update-DailyMeetings -Path $january).Status -eq 'Warning') 'Open-editor calendar refresh was not skipped.'
        Assert ((Read-TaskText -Path $january) -eq $before) 'Open-editor task file was changed.'
        function Get-AppWindow { return $null }
        function Get-CalendarMeetings { throw 'Calendar unavailable in test' }
        Assert ((Update-DailyMeetings -Path $january).Message -like '*Calendar unavailable in test*') 'Calendar access failure was hidden.'
        Assert ((Read-TaskText -Path $january).Contains('Keep existing user content.')) 'Calendar failure damaged task content.'
    }

    & {
        function Start-Process {
            param($RedirectStandardOutput)
            [IO.File]::WriteAllText($RedirectStandardOutput,
                ('[{"Time":"09:00","Subject":"caf' + [char]0xE9 + '"}]'), [Text.UTF8Encoding]::new($false))
            $process = [pscustomobject]@{ Handle = 1; ExitCode = 0 }
            $process | Add-Member ScriptMethod WaitForExit { return $true }
            $process | Add-Member ScriptMethod Dispose {}
            return $process
        }
        $meetings = @(Get-CalendarMeetings -Date ([datetime]'2027-01-04'))
        Assert ($meetings[0].Subject -eq ('caf' + [char]0xE9)) 'Calendar helper lost UTF-8 subject characters.'
    }
    & {
        function Start-Process {
            $process = [pscustomobject]@{ Handle = 1; Id = 123456 }
            $process | Add-Member ScriptMethod WaitForExit { param($Milliseconds); if ($Milliseconds) { return $false } }
            $process | Add-Member ScriptMethod Dispose {}
            return $process
        }
        function Stop-Process { param($Id); $script:helperStopped = $Id }
        Assert-Throws { Get-CalendarMeetings -Date ([datetime]'2027-01-04') } '*timed out*'
        Assert ($script:helperStopped -eq 123456) 'Calendar timeout did not target only its own helper process.'
    }
    & {
        function Start-Process {
            param($RedirectStandardOutput)
            [IO.File]::WriteAllText($RedirectStandardOutput, '[{"Time":"08:30-09:00","Subject":"Stand-up"}]', [Text.UTF8Encoding]::new($false))
            $process = [pscustomobject]@{ Handle = 1; Id = 222; ExitCode = 0 }
            $process | Add-Member ScriptMethod WaitForExit { return $true }
            $process | Add-Member ScriptMethod Dispose {}
            return $process
        }
        function Stop-Process { throw 'A finished calendar helper must not be stopped.' }
        $read = Start-CalendarRead -Date ([datetime]'2027-01-04')
        Assert ([IO.File]::Exists($read.OutputPath)) 'Background calendar output was not captured.'
        $meetings = @(Get-CalendarMeetings -Date ([datetime]'2027-01-04') -Read $read)
        Assert ($meetings[0].Subject -eq 'Stand-up') 'Background calendar read was not reused.'
        Assert (-not [IO.File]::Exists($read.OutputPath)) 'Calendar output file was left behind.'
        Assert-Throws { Receive-CalendarRead -Read $read } '*already completed*'
        function Get-AppWindow { return @{ Handle = 123 } }
        $pending = Start-CalendarRead -Date ([datetime]'2027-01-04')
        $null = Update-DailyMeetings -Path $january -Read $pending
        Assert ($pending.Done -and -not [IO.File]::Exists($pending.OutputPath)) 'Skipped calendar refresh left its helper output behind.'
    }

    & {
        . "$PSScriptRoot\..\Workday-Calendar.ps1"
        $script:outlookAttachAttempts = 0
        function Get-ActiveOutlookApplication {
            $script:outlookAttachAttempts++
            if ($script:outlookAttachAttempts -eq 1) {
                throw [Runtime.InteropServices.COMException]::new('Outlook is starting', -2147221021)
            }
            return @{ Ready = $true }
        }
        function Get-Process { return @{ Id = 123 } }
        function Start-Sleep {}
        Assert ((Wait-ClassicOutlookApplication).Ready -and $script:outlookAttachAttempts -eq 2) 'Cold Outlook startup was not retried.'
        function Get-ActiveOutlookApplication {
            throw [Runtime.InteropServices.COMException]::new('Access denied', -2147024891)
        }
        Assert-Throws { Wait-ClassicOutlookApplication } '*Access denied*'
        function Get-ActiveOutlookApplication {
            throw [Runtime.InteropServices.COMException]::new('Not running', -2147221021)
        }
        function Get-Process { return $null }
        function Test-ClassicOutlookInstalled { return $true }
        Assert-Throws { Wait-ClassicOutlookApplication } '*Classic Outlook is not running*'
        function Test-ClassicOutlookInstalled { return $false }
        Assert-Throws { Wait-ClassicOutlookApplication } '*Classic Outlook is not installed*'
    }

    $config.Logging.Transcript = $true
    $run = New-WorkdayRun
    try {
        Assert ((Invoke-WorkdayStep -Run $run -Name 'Disabled' -Enabled $false -Action { throw 'Must not run' }).Status -eq 'Skipped') 'Disabled step ran.'
        Assert ((Invoke-WorkdayStep -Run $run -Name 'Warning' -Action { New-WorkdayActionResult -Status Warning -Message 'Test warning' }).Status -eq 'Warning') 'Warning status was lost.'
        Assert ((Invoke-WorkdayStep -Run $run -Name 'Failure' -Action { throw 'Test failure' }).Status -eq 'Failed') 'Failure was not captured.'
    } finally { Complete-WorkdayRun -Run $run; $config.Logging.Transcript = $false }
    $rows = @(Import-Csv -LiteralPath $run.CsvPath)
    Assert ($rows.Count -eq 4 -and $rows[-1].Name -eq 'Total' -and [double]$rows[-1].DurationMs -gt 0) 'Timing CSV lacks step results or total duration.'
    Assert ((Read-TaskText -Path $run.TranscriptPath).Contains('Test failure')) 'Transcript did not preserve the failure.'

    $now = [datetime]::UtcNow
    Assert (Test-WorkdayDue -Key Docker -Days 7 -Now $now) 'First maintenance check was not due.'
    Set-WorkdayLastChecked -Key Docker -Now $now
    Assert (-not (Test-WorkdayDue -Key Docker -Days 7 -Now $now.AddDays(6))) 'Weekly check ran too early.'
    Assert (Test-WorkdayDue -Key Docker -Days 7 -Now $now.AddDays(7)) 'Weekly boundary was skipped.'
    Assert-Throws { Invoke-WorkdayMaintenanceCheck -Key Failing -Days 7 -Action { throw 'Check failed' } } '*Check failed*'
    Assert (Test-WorkdayDue -Key Failing -Days 7) 'Failed check stamped success.'
    $null = Invoke-WorkdayMaintenanceCheck -Key Warning -Days 7 -Action { New-WorkdayActionResult -Status Warning }
    Assert (Test-WorkdayDue -Key Warning -Days 7) 'Warning stamped a successful check.'
    & {
        function Get-Command { return @{ Source = 'Invoke-TestWingetList' } }
        function Invoke-TestWingetList { $script:wingetArguments = $args -join ' '; $global:LASTEXITCODE = 0 }
        $null = Test-WorkdayPackageUpdate -PackageId 'Docker.DockerDesktop'
        Assert ($script:wingetArguments -like 'list --id Docker.DockerDesktop *' -and $script:wingetArguments -notmatch '\bupgrade\b') 'Background check could install an update.'
    }
    & {
        $script:checked = [Collections.Generic.List[string]]::new()
        function Get-WorkdayNetworkState { return @{ State = 'Online'; Message = 'Test online state' } }
        function Test-WorkdayPackageUpdate { param($PackageId); $script:checked.Add($PackageId) }
        function Update-Copilot { $script:checked.Add('Copilot') }
        function Update-DefenderDefinitions { $script:checked.Add('Defender') }
        function Get-PendingWindowsUpdates { $script:checked.Add('Windows'); return @() }
        function Update-WorkdayApp { throw 'Check-only maintenance must never install app updates.' }
        Assert ((Invoke-WorkdayMaintenance) -eq 0) 'Background maintenance failed.'
        Assert (($script:checked -join ',') -eq 'Docker.DockerDesktop,Ollama.Ollama,Copilot,Defender,Windows') 'Maintenance actions or closure bindings were incorrect.'
        $script:checked.Clear()
        Assert ((Invoke-WorkdayMaintenance) -eq 0 -and $script:checked.Count -eq 0) 'Throttled checks ran a second time.'
    }
    & {
        $script:installed = [Collections.Generic.List[string]]::new()
        function Get-WorkdayNetworkState { return @{ State = 'Online'; Message = 'Test online state' } }
        function Update-WorkdayApp { param($PackageId); $script:installed.Add($PackageId) }
        function Update-Copilot {}
        function Update-DefenderDefinitions { throw 'Recent daily check should be throttled.' }
        function Get-PendingWindowsUpdates { throw 'Recent daily check should be throttled.' }
        Assert ((Invoke-WorkdayMaintenance -InstallUpdates) -eq 0) 'Explicit maintenance did not run.'
        Assert (($script:installed -join ',') -eq 'Docker.DockerDesktop,Ollama.Ollama') 'Explicit updates targeted incorrect packages.'
    }

    $area = @{ Left = -1601; Right = 0; Top = -101; Bottom = 900 }
    $top = Get-ColumnBounds -Area $area -Column 0 -Columns 2 -Row 0 -Rows 2
    $bottom = Get-ColumnBounds -Area $area -Column 0 -Columns 2 -Row 1 -Rows 2
    Assert (($top.Y + $top.Height) -eq $bottom.Y -and ($top.Height + $bottom.Height) -eq 1001) 'Multi-row layout lost pixels.'
    Add-Type -Path "$PSScriptRoot\..\Workday-Audio.cs"
    # Hosted CI runners have no audio endpoint: Core Audio returns E_NOTFOUND (0x80070490).
    # Only that case is skipped; any other COM error still fails the check.
    $volume = $null
    try { $volume = [EverydayButton.Audio]::GetDefaultPlaybackVolume(0) }
    catch {
        $com = $_.Exception.InnerException -as [Runtime.InteropServices.COMException]
        if (-not $com) { $com = $_.Exception -as [Runtime.InteropServices.COMException] }
        if (-not $com -or $com.ErrorCode -ne [int]0x80070490) { throw }
        Write-Host 'Skipped Core Audio check: no default playback device is present.'
    }
    if ($null -ne $volume) { Assert ($volume -ge 0 -and $volume -le 1) 'Core Audio read-only interop failed.' }

    & {
        function Get-CimInstance { return @{ LastBootUpTime = (Get-Date).AddDays(-10) } }
        function Test-Path { return $true }
        function Get-ItemProperty { return @{} }
        $health = Get-WorkdayHealth
        Assert ($health.Status -eq 'Warning' -and $health.Message -like '*Uptime: 10*Reboot: pending*') 'Health line lost uptime/reboot warnings.'
    }
    & {
        function Confirm-EndSessionAction { return $false }
        function New-DailyTaskFile { throw 'Cancelled preparation must not create files.' }
        Assert ((Prepare-EndSessionNextWorkday -State @{}).Status -eq 'Skipped') 'Next-day preparation bypassed confirmation.'
    }
    & {
        function Confirm-EndSessionAction { return $true }
        function Get-NextWorkday { return [datetime]'2027-01-05' }
        function Write-EndSessionMessage {}
        function New-NextWorkdayForm {
            param($Plan)
            $content = ConvertTo-NextWorkdayDocument -Plan $Plan -Tasks @($Plan.Tasks) -MeetingLines @('Calendar not read in this test.')
            function Get-AppWindow { return $null }
            $path = Save-NextWorkdayPlan -Plan $Plan -Content $content
            $dialog = [pscustomobject]@{ Tag = @{ SavedPath = $path } }
            $dialog | Add-Member ScriptMethod ShowDialog { return 'OK' }
            $dialog | Add-Member ScriptMethod Dispose {}
            return $dialog
        }
        $state = @{ Form = $null; Reviewed = @{ Checked = $true } }
        Prepare-EndSessionNextWorkday -State $state
        Assert (Test-Path -LiteralPath (Get-DailyTaskPath -Date ([datetime]'2027-01-05'))) 'Confirmed next-workday file was not prepared.'
        Assert (-not $state.Reviewed.Checked) 'Carry-over preparation did not invalidate the final checklist.'
    }

    $profilePath = Join-Path $fixture.Root 'isolated.psd1'
    $relative = (Split-Path -Leaf $fixture.Root) + '\Headless'
    Write-IsolatedWorkdayProfile -Path $profilePath -DataRootRelative $relative
    $hostPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    & $hostPath -NoProfile -File "$PSScriptRoot\..\Start-Workday.ps1" -ConfigPath $profilePath
    Assert ($LASTEXITCODE -eq 0) 'All-disabled startup profile did not exit successfully.'
    & "$PSScriptRoot\..\start-of-day.bat" -ConfigPath $profilePath
    Assert ($LASTEXITCODE -eq 0) 'Successful batch startup did not exit without a keypress.'
    & $hostPath -NoProfile -File "$PSScriptRoot\..\Workday-Maintenance.ps1" -ConfigPath $profilePath
    Assert ($LASTEXITCODE -eq 0) 'Standalone maintenance lost its profile or failed.'
    $headlessLogs = Join-Path $env:TEMP "$relative\logs"
    $headlessRows = @(Get-ChildItem -LiteralPath $headlessLogs -Filter '*.steps.csv' | ForEach-Object { Import-Csv -LiteralPath $_.FullName })
    $expectedProfile = (Import-PowerShellDataFile -LiteralPath $profilePath).Name
    Assert (@($headlessRows | Where-Object Profile -NE $expectedProfile).Count -eq 0) 'Child processes did not preserve the requested profile.'
    Assert (@($headlessRows | Where-Object { $_.Name -ne 'Total' -and $_.Status -ne 'Skipped' }).Count -eq 0) 'Disabled startup or maintenance ran a real action.'

    Initialize-WorkdayForms
    Initialize-DesktopInterop
    (Get-WorkdayConfiguration).AI.Synthetic = $true
    $timer = New-FocusTimerForm -Minutes 25 -TaskPath $january -EnableLogging $true -FlashOnExpiry $true
    try {
        $timer.Show()
        [Windows.Forms.Application]::DoEvents()
        $state = $timer.Tag
        Assert ($state.Countdown.Text -eq '00:25:00' -and -not $state.Clock.IsRunning) 'Configured timer did not start paused.'
        $state.Toggle.PerformClick()
        $state.Remaining = 0
        Update-FocusTimer -State $state
        Update-FocusTimer -State $state
        $sessionsPath = Join-Path (Get-WorkdayDataRoot) 'focus-sessions.csv'
        Assert (@(Import-Csv -LiteralPath $sessionsPath).Count -eq 1 -and $state.Logged) 'Expiry logged more than once or failed.'
        Assert ([regex]::Matches((Read-TaskText -Path $january), '\[focus:').Count -eq 1) 'Focus block was not appended exactly once.'
        $summary = Get-DailyTaskSummary -Date ([datetime]'2027-01-04')
        Assert ($summary.FocusBlocks -eq 1 -and $summary.FocusMinutes -eq 25) 'End-of-day focus summary was wrong.'
        $state.Reset.PerformClick()
        Assert ($state.Remaining -eq 1500 -and -not $state.Clock.IsRunning) 'Reset lost the configured paused duration.'
        $missing = Join-Path $fixture.Root 'missing-task.txt'
        $state.TaskPath = $missing
        $state.Toggle.PerformClick()
        $state.Remaining = 0
        Update-FocusTimer -State $state
        Assert (-not $state.Logged -and $state.Status.Text -like '*Logging needs attention*') 'Logging failure was hidden.'
        Assert (@(Import-Csv -LiteralPath $sessionsPath).Count -eq 2) 'Task-write failure lost the durable CSV record.'
        [IO.File]::WriteAllText($missing, 'Recovered file')
        Save-TimerCompletion -State $state
        Save-TimerCompletion -State $state
        Assert ($state.Logged -and @(Import-Csv -LiteralPath $sessionsPath).Count -eq 2) 'Retry duplicated the CSV record.'
        Assert ([regex]::Matches((Read-TaskText -Path $missing), '\[focus:').Count -eq 1) 'Retry duplicated the task-file record.'
        $state.Reset.PerformClick()
        $state.TaskPath = $null
        $state.Duration.Value = 10
        $state.ApplyDuration.PerformClick()
        $state.Toggle.PerformClick()
        $state.Remaining = 0
        Update-FocusTimer -State $state
        Assert ($state.Logged -and $state.Status.Text -like '*daily tasks disabled*') 'Tasks-disabled focus logging was not explicitly CSV-only.'
        Assert (@(Import-Csv -LiteralPath $sessionsPath).Count -eq 3) 'CSV-only completion was not recorded.'
        Assert ((Import-Csv -LiteralPath $sessionsPath | Select-Object -Last 1).Minutes -eq 10) 'An adjusted focus block logged its old duration.'
    } finally { $timer.Tag.LogEnabled = $false; $timer.Close(); $timer.Dispose(); [Windows.Forms.Application]::ExitThread() }

    Write-Host 'Configuration, planning, meetings, timing, maintenance, health, carry-over, and focus logging checks passed.' -ForegroundColor Green
} finally { Remove-WorkdayTestFixture -Fixture $fixture }
exit 0
