function Get-PlanningRoot {
    # The one place that decides where task files live. It never prompts and never creates the root:
    # entry points choose the folder first (Resolve-WorkdayTaskFolder), and child processes read the saved choice.
    $config = Get-WorkdayConfiguration
    $root = $config.Planning.Root
    if ($root) {
        if (-not [IO.Directory]::Exists($root)) {
            throw "The saved task folder does not exist: $root. It was not recreated (OneDrive or Dropbox may not have synced yet, or the drive is missing). Restore it, or run start-of-day or end-of-day with -ChooseTaskFolder."
        }
        return $root
    }
    if (-not $config.Runtime.PlanningFromProfile) {
        throw 'No task folder has been chosen on this PC yet. Run start-of-day or end-of-day to choose one (or pass -ChooseTaskFolder).'
    }
    return (Get-WorkdayVariablePlanningRoot)
}

function Get-WorkdayVariablePlanningRoot {
    $settings = (Get-WorkdayConfiguration).Planning
    $oneDrive = [Environment]::GetEnvironmentVariable($settings.OneDriveVariable)
    if ([string]::IsNullOrWhiteSpace($oneDrive)) { throw "Environment variable $($settings.OneDriveVariable) is not set. Configure your work OneDrive first." }
    if (-not (Test-Path -LiteralPath $oneDrive -PathType Container)) { throw "Configured OneDrive folder does not exist: $oneDrive" }
    return (Join-Path $oneDrive $settings.RelativeRoot)
}

function Get-PlanningFolder {
    param([datetime]$Date = (Get-Date))
    return (Join-Path (Get-PlanningRoot) $Date.ToString('yyyy', [Globalization.CultureInfo]::InvariantCulture))
}

function Get-DailyTaskPath {
    param([datetime]$Date = (Get-Date))
    $stamp = $Date.ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture)
    return (Join-Path (Get-PlanningFolder -Date $Date) "$stamp - day tasks.txt")
}

function Read-TaskText {
    param([string]$Path)
    return [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false, $true))
}

function Get-UnfinishedTasks {
    param([string]$Text)
    foreach ($task in @(Read-WorkdayTasks -Text $Text | Where-Object Status -EQ Open)) {
        "- [ ] $(Format-WorkdayTaskText -Task $task)"
    }
}

function Read-WorkdayTasks {
    param([string]$Text)
    $lines = $Text -split '\r?\n'
    $project = ''
    $inMeetings = $false
    for ($index = 0; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        if ($line -eq '[meetings:start]') { $inMeetings = $true; continue }
        if ($line -eq '[meetings:end]') { $inMeetings = $false; continue }
        if ($inMeetings) { continue }
        if ($line -match '^(?<indent>[ \t]*)(?:[-*][ \t]+)?\[(?<check>[ \t]*|[xX]|-)\][ \t]*(?<text>\S.*)$') {
            $indent = $Matches.indent
            $check = $Matches.check
            $taskText = $Matches.text.Trim()
            $planned = ''
            $meeting = ''
            if ($taskText -match '^(.*?)[ \t]+\[planned:(\d{4}-\d{2}-\d{2})\]$') {
                $taskText = $Matches[1]; $planned = $Matches[2]
                [void][datetime]::ParseExact($planned, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
            }
            if ($taskText -match '^(.*?)[ \t]+\[meeting:(.*)\]$') {
                $taskText = $Matches[1]; $meeting = $Matches[2]
            }
            [pscustomobject]@{
                Project = $project; Text = $taskText; Indent = $indent
                Status = if ($check -match '[xX]') { 'Completed' } elseif ($check -eq '-') { 'Removed' } else { 'Open' }
                Planned = $planned; Meeting = $meeting; Line = $index; Origin = ''
            }
        } elseif ($line -match '^\S' -and $line -notmatch '^\[|^Profile:') {
            $next = $index + 1
            while ($next -lt $lines.Count -and [string]::IsNullOrWhiteSpace($lines[$next])) { $next++ }
            if ($line.Trim() -in @('Tasks', 'Notes', 'Focus sessions', 'All unfinished tasks (future dates stay visible)',
                    'Completed / explicitly removed during review')) { $project = '' }
            elseif ($next -lt $lines.Count -and $lines[$next] -match '^[ \t]*(?:[-*][ \t]+)?\[(?:[ \t]*|[xX]|-)\]') {
                $project = $line.Trim()
            }
        }
    }
}

function Format-WorkdayTaskText {
    param($Task)
    $text = $Task.Text
    if ($Task.Meeting) { $text += " [meeting:$($Task.Meeting)]" }
    if ($Task.Planned) { $text += " [planned:$($Task.Planned)]" }
    return $text
}

function ConvertTo-WorkdayTaskLines {
    param([object[]]$Tasks)
    foreach ($group in @($Tasks | Group-Object Project)) {
        if ($group.Name) { $group.Name }
        foreach ($task in $group.Group) {
            $prefix = if ($group.Name) { $(if ($task.Indent) { $task.Indent } else { "`t" }) } else { '- ' }
            $check = if ($task.Status -eq 'Completed') { 'x' } elseif ($task.Status -eq 'Removed') { '-' } else { ' ' }
            "$prefix[$check] $(Format-WorkdayTaskText -Task $task)"
        }
    }
}

function Get-WorkdayTaskFiles {
    param([datetime]$Before)
    $root = Get-PlanningRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return $null }
    $files = foreach ($directory in (Get-ChildItem -LiteralPath $root -Directory | Where-Object Name -Match '^\d{4}$')) {
        foreach ($file in (Get-ChildItem -LiteralPath $directory.FullName -File -Filter '* - day tasks.txt')) {
            if ($file.Name -notmatch '^(\d{8}) - day tasks\.txt$') { continue }
            $date = [datetime]::MinValue
            if (-not [datetime]::TryParseExact($Matches[1], 'yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::None, [ref]$date)) {
                Write-Warning "Ignoring an invalid date in task filename: $($file.Name)"
                continue
            }
            if ($date -lt $Before.Date) { [pscustomobject]@{ Date = $date; Path = $file.FullName } }
        }
    }
    return ($files | Sort-Object Date -Descending)
}

function Get-PreviousTaskFile {
    param([datetime]$Before)
    return (Get-WorkdayTaskFiles -Before $Before | Select-Object -First 1)
}

function Get-WorkdayTaskKey {
    param($Task)
    return (($Task.Project.Trim() -replace '\s+', ' ').ToLowerInvariant() + [char]31 +
        ($Task.Text.Trim() -replace '\s+', ' ').ToLowerInvariant())
}

function New-NextWorkdayPlan {
    param([datetime]$Date = (Get-NextWorkday))
    $path = Get-DailyTaskPath -Date $Date
    $files = @(Get-WorkdayTaskFiles -Before $Date)
    $snapshots = @{}
    foreach ($file in $files) { $snapshots[$file.Path] = Read-TaskText -Path $file.Path }
    $existing = [IO.File]::Exists($path)
    $targetText = if ($existing) { Read-TaskText -Path $path } else { '' }
    $recovery = -not ($targetText.Contains('[backlog:reviewed]') -or
        @($snapshots.Values | Where-Object { $_.Contains('[backlog:reviewed]') }).Count)
    $sourceFiles = if ($recovery) { $files } else { @($files | Select-Object -First 1) }
    $seen = @{}
    $history = @{}
    foreach ($file in $sourceFiles) {
        foreach ($task in @(Read-WorkdayTasks -Text $snapshots[$file.Path])) {
            $key = Get-WorkdayTaskKey -Task $task
            if (-not $history.ContainsKey($key)) { $history[$key] = $task.Status }
        }
    }
    $tasks = [Collections.Generic.List[object]]::new()
    $sources = @()
    if ($existing) { $sources += @{ Path = $path; Text = $targetText; Origin = 'Already in next day' } }
    foreach ($file in $sourceFiles) {
        $origin = if ($files.Count -and $file.Path -eq $files[0].Path) { 'Latest saved day' } else { 'Older task - verify it is still needed' }
        $sources += @{ Path = $file.Path; Text = $snapshots[$file.Path]; Origin = "$origin ($($file.Date.ToString('yyyy-MM-dd')))" }
    }
    foreach ($source in $sources) {
        foreach ($task in @(Read-WorkdayTasks -Text $source.Text)) {
            $key = Get-WorkdayTaskKey -Task $task
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            if ($source.Path -ne $path -and $task.Status -ne 'Open') { continue }
            if ($source.Path -eq $path -and $task.Status -eq 'Open' -and
                $history.ContainsKey($key) -and $history[$key] -in @('Completed', 'Removed')) {
                $task.Status = $history[$key]
            }
            if ($task.Status -eq 'Open' -and $task.Planned -and [datetime]$task.Planned -gt $Date.Date) { $task.Status = 'Deferred' }
            $task.Origin = $source.Origin
            $tasks.Add($task)
        }
    }
    foreach ($group in @($tasks | Group-Object Text | Where-Object Count -GT 1)) {
        foreach ($task in $group.Group) { $task.Origin += '; same text in another project - review' }
    }
    return [pscustomobject]@{
        Date = $Date.Date; Path = $path; Tasks = $tasks; Recovery = [bool]$recovery
        Existing = $existing; TargetText = $targetText; Snapshots = $snapshots
    }
}

function Get-WorkdayWorkingDates {
    param([datetime]$Start, [int]$Count = 10)
    $date = $Start.Date
    $found = 0
    while ($found -lt $Count) {
        if ($date.DayOfWeek -notin @([DayOfWeek]::Saturday, [DayOfWeek]::Sunday)) {
            $date; $found++
        }
        $date = $date.AddDays(1)
    }
}

function Get-WorkdayMorningTaskList {
    param([datetime]$Date = (Get-Date))
    $path = Get-DailyTaskPath -Date $Date
    if (-not [IO.File]::Exists($path)) { return 'Daily task file not yet available.' }
    $text = Read-TaskText -Path $path
    $tasks = @(Read-WorkdayTasks -Text $text | Where-Object Status -EQ Open)
    $notice = if ($text.Contains('[backlog:reviewed]')) { 'Consolidated backlog' }
    else { 'Latest saved-day carry-over; use Prepare next day for the one-time older-task recovery.' }
    return "$($tasks.Count) unfinished tasks | $notice`r`nFuture planned dates remain visible; only [x] confirms completion.`r`n`r`n" +
    ((ConvertTo-WorkdayTaskLines -Tasks $tasks) -join "`r`n")
}

function ConvertTo-NextWorkdayDocument {
    param($Plan, [object[]]$Tasks, [string[]]$MeetingLines)
    foreach ($task in $Tasks) {
        if ([string]::IsNullOrWhiteSpace($task.Text)) { throw 'Every task needs a description.' }
        if ($task.Status -notin @('Open', 'Completed', 'Deferred', 'Removed')) { throw 'Unknown task status.' }
        if ($task.Project -match '[\r\n]' -or $task.Text -match '[\r\n]' -or $task.Meeting -match '[\r\n]') {
            throw 'Task fields must fit on one line.'
        }
        if ($task.Planned) {
            $planned = [datetime]::ParseExact($task.Planned, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
            if ($task.Status -eq 'Deferred' -and $planned.Date -le $Plan.Date) { throw 'Deferred tasks need a planned date after the next workday.' }
        } elseif ($task.Status -eq 'Deferred') { throw 'Deferred tasks need a planned date (yyyy-MM-dd).' }
    }
    $duplicates = @($Tasks | Group-Object { Get-WorkdayTaskKey -Task $_ } | Where-Object Count -GT 1)
    if ($duplicates.Count) { throw 'Duplicate task descriptions in the same project must be merged before saving.' }
    if ($Plan.Existing) {
        # Preserve non-task content verbatim, including notes, focus logs and the calendar header.
        $lines = $Plan.TargetText -split '\r?\n'
        $remove = [Collections.Generic.HashSet[int]]::new()
        foreach ($task in @(Read-WorkdayTasks -Text $Plan.TargetText)) { [void]$remove.Add($task.Line) }
        $kept = for ($index = 0; $index -lt $lines.Count; $index++) { if (-not $remove.Contains($index)) { $lines[$index] } }
        $base = ($kept -join "`r`n") -replace '(?s)\[next-day:start\].*?\[next-day:end\]', ''
    } else {
        $config = Get-WorkdayConfiguration
        $template = $config.Planning.Template
        if (-not [IO.Path]::IsPathRooted($template)) { $template = Join-Path $PSScriptRoot $template }
        $base = (Read-TaskText -Path $template).Replace('{{date}}', $Plan.Date.ToString('yyyy-MM-dd')).
        Replace('{{weekday}}', $Plan.Date.DayOfWeek.ToString()).Replace('{{profile}}', $config.Name).Replace('{{openTasks}}', '')
        # Remove the template's empty task placeholder only, never user's existing content.
        $base = $base -replace '(?m)^-[ \t]+\[[ \t]*\][ \t]*\r?\n', ''
    }
    $body = @('[next-day:start]', '[backlog:reviewed]', "Prepared for $($Plan.Date.ToString('yyyy-MM-dd'))", '',
        'All unfinished tasks (future dates stay visible)')
    $body += @(ConvertTo-WorkdayTaskLines -Tasks @($Tasks | Where-Object Status -In @('Open', 'Deferred')))
    $body += @('', 'Completed / explicitly removed during review')
    $body += @(ConvertTo-WorkdayTaskLines -Tasks @($Tasks | Where-Object Status -In @('Completed', 'Removed')))
    $body += @('', 'Upcoming meetings - next 10 weekdays (not public-holiday adjusted)')
    $body += $MeetingLines
    $body += '[next-day:end]'
    return $base.TrimEnd() + "`r`n`r`n" + ($body -join "`r`n") + "`r`n"
}

function Save-NextWorkdayPlan {
    param($Plan, [string]$Content)
    Assert-NextWorkdayTargetClosed -Plan $Plan
    [void][IO.Directory]::CreateDirectory((Split-Path $Plan.Path))
    $lockPath = "$($Plan.Path).prepare.lock"
    $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
    $temporary = "$($Plan.Path).$([guid]::NewGuid().ToString('N')).tmp"
    try {
        foreach ($path in $Plan.Snapshots.Keys) {
            if (-not [IO.File]::Exists($path) -or (Read-TaskText -Path $path) -cne $Plan.Snapshots[$path]) {
                throw 'A source task file changed during review. Cancel and reopen preparation to use the latest saved tasks.'
            }
        }
        if ([IO.File]::Exists($Plan.Path) -ne $Plan.Existing -or
            ($Plan.Existing -and (Read-TaskText -Path $Plan.Path) -cne $Plan.TargetText)) {
            throw 'The next-day file changed during review. Cancel and reopen preparation before merging.'
        }
        [IO.File]::WriteAllText($temporary, $Content, [Text.UTF8Encoding]::new($false))
        if ($Plan.Existing) { [IO.File]::Replace($temporary, $Plan.Path, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $Plan.Path) }
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
        $lock.Dispose()
    }
    return $Plan.Path
}

function Assert-NextWorkdayTargetClosed {
    param($Plan)
    if ((Get-AppWindow -ProcessNames @('notepad++') -TitleContains ([IO.Path]::GetFileName($Plan.Path))) -or
        ($Plan.Existing -and @(Get-Process -Name 'notepad++' -ErrorAction SilentlyContinue).Count)) {
        throw 'Close Notepad++ before merging into an existing next-day file. Inactive tabs may contain unsaved edits; no file was overwritten.'
    }
}

function New-DailyTaskFile {
    param([datetime]$Date = (Get-Date))
    $path = Get-DailyTaskPath -Date $Date
    if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    $config = Get-WorkdayConfiguration
    $templatePath = $config.Planning.Template
    if (-not [IO.Path]::IsPathRooted($templatePath)) { $templatePath = Join-Path $PSScriptRoot $templatePath }
    $content = Read-TaskText -Path $templatePath
    $tasks = @()
    if ($config.Planning.CarryOver) {
        $previous = Get-PreviousTaskFile -Before $Date
        if ($previous) {
            $previousText = Read-TaskText -Path $previous.Path
            $tasks = @(ConvertTo-WorkdayTaskLines -Tasks @(Read-WorkdayTasks -Text $previousText | Where-Object Status -EQ Open))
            if ($previousText.Contains('[backlog:reviewed]')) { $tasks = @('[backlog:reviewed]') + $tasks }
        }
    }
    $content = $content.Replace('{{date}}', $Date.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)).Replace('{{weekday}}', $Date.DayOfWeek.ToString()).
    Replace('{{profile}}', $config.Name).Replace('{{openTasks}}', ($tasks -join "`r`n"))
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    $temporary = "$path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temporary, $content, [Text.UTF8Encoding]::new($false))
        try { [IO.File]::Move($temporary, $path) }
        catch [IO.IOException] { if (-not [IO.File]::Exists($path)) { throw } }
    } finally { if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) } }
    return $path
}

function Get-NextWorkday {
    param([datetime]$Date = (Get-Date))
    $next = $Date.Date.AddDays(1)
    while ($next.DayOfWeek -in @([DayOfWeek]::Saturday, [DayOfWeek]::Sunday)) { $next = $next.AddDays(1) }
    return $next
}

function Get-DailyTaskSummary {
    param([datetime]$Date = (Get-Date))
    $path = Get-DailyTaskPath -Date $Date
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Task file does not exist: $path" }
    $text = Read-TaskText -Path $path
    $sessionsPath = Join-Path (Get-WorkdayDataRoot) 'focus-sessions.csv'
    $sessions = @()
    if (Test-Path -LiteralPath $sessionsPath) {
        $sessions = @(Import-Csv -LiteralPath $sessionsPath | Where-Object TaskFile -EQ $path)
    }
    return [pscustomobject]@{
        Path         = $path
        Open         = @(Get-UnfinishedTasks -Text $text).Count
        Completed    = [regex]::Matches($text, '(?m)^\s*(?:[-*]\s+)?\[[xX]\]\s+\S').Count
        FocusBlocks  = $sessions.Count
        FocusMinutes = ($sessions | Measure-Object Minutes -Sum).Sum
    }
}

function Start-CalendarRead {
    param([datetime]$Date, [int]$WorkingDays = 0, [switch]$UseResultFile)
    $timeout = (Get-WorkdayConfiguration).Planning.CalendarTimeoutSeconds
    $root = Join-Path (Get-WorkdayDataRoot) 'calendar'
    [void][IO.Directory]::CreateDirectory($root)
    $id = [guid]::NewGuid().ToString('N')
    $read = [pscustomobject]@{
        Process = $null; Clock = [Diagnostics.Stopwatch]::StartNew(); TimeoutSeconds = $timeout
        OutputPath = Join-Path $root "$id.out"; ErrorPath = Join-Path $root "$id.err"; Done = $false
        ResultPath = if ($WorkingDays -gt 0 -or $UseResultFile) { Join-Path $root "$id.ready" } else { '' }
    }
    try {
        $waitSeconds = [math]::Max(1, $timeout - 2)
        $arguments = "-NoProfile -STA -File `"$PSScriptRoot\Workday-Calendar.ps1`" -Date $($Date.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)) -WaitSeconds $waitSeconds"
        if ($WorkingDays -gt 0) { $arguments += " -WorkingDays $WorkingDays" }
        if ($read.ResultPath) { $arguments += " -ResultPath `"$($read.ResultPath)`"" }
        $read.Process = Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
            -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput $read.OutputPath -RedirectStandardError $read.ErrorPath
        $null = $read.Process.Handle
    } catch { Stop-CalendarRead -Read $read; throw }
    return $read
}

function Stop-CalendarRead {
    param($Read)
    if (-not $Read -or $Read.Done) { return }
    $Read.Done = $true
    try {
        if ($Read.Process -and -not $Read.Process.WaitForExit(0)) {
            # Only the helper is stopped, never Outlook.
            Stop-Process -Id $Read.Process.Id -ErrorAction Stop
            $Read.Process.WaitForExit()
        }
    } finally {
        if ($Read.Process) { $Read.Process.Dispose() }
        foreach ($file in @($Read.OutputPath, $Read.ErrorPath, $Read.ResultPath, "$($Read.ResultPath).tmp")) {
            if ($file -and [IO.File]::Exists($file)) { [IO.File]::Delete($file) }
        }
    }
}

function Receive-CalendarRead {
    param($Read)
    if ($Read.Done) { throw 'The calendar read was already completed.' }
    try {
        if ($Read.ResultPath -and [IO.File]::Exists($Read.ResultPath)) {
            $meetings = (Read-TaskText -Path $Read.ResultPath) | ConvertFrom-Json -ErrorAction Stop
            return $meetings
        }
        $remaining = [math]::Max(1, [int]($Read.TimeoutSeconds * 1000 - $Read.Clock.Elapsed.TotalMilliseconds))
        if (-not $Read.Process.WaitForExit($remaining)) {
            throw 'Classic Outlook calendar access timed out. The Outlook app was not stopped.'
        }
        if ($Read.Process.ExitCode -ne 0) { throw "Classic Outlook calendar unavailable: $(([IO.File]::ReadAllText($Read.ErrorPath) -split "`r?`n")[0])" }
        $meetings = (Read-TaskText -Path $Read.OutputPath) | ConvertFrom-Json -ErrorAction Stop
        return $meetings
    } finally { Stop-CalendarRead -Read $Read }
}

function Get-CalendarMeetings {
    param([datetime]$Date, $Read)
    if (-not $Read) { $Read = Start-CalendarRead -Date $Date }
    return (Receive-CalendarRead -Read $Read)
}

function Update-DailyMeetings {
    param([string]$Path, [datetime]$Date = (Get-Date), $Read)
    $config = Get-WorkdayConfiguration
    if (-not $config.Planning.IncludeMeetings) { Stop-CalendarRead -Read $Read; return (New-WorkdayActionResult -Status Skipped -Message 'Calendar integration is disabled.') }
    if (Get-AppWindow -ProcessNames @('notepad++') -TitleContains ([IO.Path]::GetFileName($Path))) {
        Stop-CalendarRead -Read $Read
        return (New-WorkdayActionResult -Status Warning -Message 'Task file is already open; calendar refresh skipped to protect unsaved edits.')
    }
    $status = 'Ready'
    $message = 'Calendar header refreshed.'
    try {
        $calendarArguments = @{ Date = $Date }
        if ($Read) { $calendarArguments.Read = $Read }
        $meetings = @(Get-CalendarMeetings @calendarArguments)
        $lines = @(
            foreach ($meeting in $meetings) {
                $subject = if ($config.Planning.IncludeMeetingSubjects) { ' ' + ($meeting.Subject -replace '[\r\n]+', ' ') } else { '' }
                "$($meeting.Time)$subject"
            }
        )
        if ($lines.Count -eq 0) { $lines = @('No meetings found in the default classic Outlook calendar.') }
    } catch {
        $status = 'Warning'
        $message = $_.Exception.Message
        $lines = @('Calendar unavailable. See the run transcript; tasks have been preserved.')
    }
    $header = "[meetings:start]`r`n" + ($lines -join "`r`n") + "`r`n[meetings:end]"
    $text = Read-TaskText -Path $Path
    if ($text -match '(?s)\[meetings:start\].*?\[meetings:end\]') {
        $replacement = $header
        $expression = [regex]::new('(?s)\[meetings:start\].*?\[meetings:end\]')
        $evaluator = [Text.RegularExpressions.MatchEvaluator]({ param($match); return $replacement }.GetNewClosure())
        $text = $expression.Replace($text, $evaluator, 1)
    } else { $text = "$header`r`n`r`n$text" }
    $temporary = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temporary, $text, [Text.UTF8Encoding]::new($false))
        [IO.File]::Replace($temporary, $Path, [NullString]::Value)
    } finally { if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) } }
    return (New-WorkdayActionResult -Status $status -Message $message)
}

function Save-FocusSession {
    param([string]$TaskPath, [string]$SessionId, [datetime]$Started, [datetime]$Completed, [double]$Minutes)
    $mutex = [Threading.Mutex]::new($false, 'Local\EverydayButton.FocusLog')
    $owned = $false
    try {
        try { $owned = $mutex.WaitOne(5000) } catch [Threading.AbandonedMutexException] { $owned = $true }
        if (-not $owned) { throw 'Focus-session logging is busy. Retry logging from the timer.' }
        $root = Get-WorkdayDataRoot
        [void][IO.Directory]::CreateDirectory($root)
        $csv = Join-Path $root 'focus-sessions.csv'
        $existing = @()
        if (Test-Path -LiteralPath $csv) { $existing = @(Import-Csv -LiteralPath $csv | Where-Object SessionId -EQ $SessionId) }
        if ($existing.Count -eq 0) {
            [pscustomobject]@{
                SessionId = $SessionId; Profile = (Get-WorkdayConfiguration).Name
                Started = $Started.ToString('o'); Completed = $Completed.ToString('o')
                Minutes = $Minutes; TaskFile = $TaskPath
            } | Export-Csv -LiteralPath $csv -Append -NoTypeInformation -Encoding UTF8
        }
        if ([string]::IsNullOrWhiteSpace($TaskPath)) { return }
        if (-not (Test-Path -LiteralPath $TaskPath -PathType Leaf)) { throw "CSV recorded, but focus task file is missing: $TaskPath" }
        $marker = "[focus:$SessionId]"
        if (-not (Read-TaskText -Path $TaskPath).Contains($marker)) {
            $line = "`r`n- Focus $($Started.ToString('HH:mm'))-$($Completed.ToString('HH:mm')) ($Minutes min) $marker"
            [IO.File]::AppendAllText($TaskPath, $line, [Text.UTF8Encoding]::new($false))
        }
    } finally { if ($owned) { $mutex.ReleaseMutex() }; $mutex.Dispose() }
}
