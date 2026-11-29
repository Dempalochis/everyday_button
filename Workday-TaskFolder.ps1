# Chooses, validates and saves this PC's task-file folder (Planning.Root in local-settings.json).
# Only entry points (start-of-day, end-of-day) call Resolve-WorkdayTaskFolder, before any child process
# starts. Child processes (timer, dashboard, summary helper) only read the saved choice via Get-PlanningRoot.
. "$PSScriptRoot\Workday-Planning.ps1"

function Get-WorkdayDropboxFolder {
    # Dropbox records its folder in info.json; business accounts take precedence over personal ones.
    foreach ($base in @($env:LOCALAPPDATA, $env:APPDATA)) {
        if ([string]::IsNullOrWhiteSpace($base)) { continue }
        $info = Join-Path $base 'Dropbox\info.json'
        if (-not [IO.File]::Exists($info)) { continue }
        try {
            $data = [IO.File]::ReadAllText($info) | ConvertFrom-Json -ErrorAction Stop
            foreach ($account in @('business', 'personal')) {
                $path = $data.$account.path
                if ($path -and [IO.Directory]::Exists($path)) { return $path }
            }
        } catch { Write-Verbose "Dropbox info.json could not be read: $($_.Exception.Message)" }
    }
    return $null
}

function Get-WorkdaySuggestedTaskFolder {
    # Only a suggestion for the picker: work OneDrive's planning folder, else Dropbox, else Documents.
    $settings = (Get-WorkdayConfiguration).Planning
    $oneDrive = [Environment]::GetEnvironmentVariable($settings.OneDriveVariable)
    if (-not [string]::IsNullOrWhiteSpace($oneDrive) -and [IO.Directory]::Exists($oneDrive)) {
        return (Join-Path $oneDrive $settings.RelativeRoot)
    }
    $dropbox = Get-WorkdayDropboxFolder
    if ($dropbox) { return (Join-Path $dropbox (Split-Path -Leaf $settings.RelativeRoot)) }
    return [Environment]::GetFolderPath('MyDocuments')
}

function Test-WorkdayTaskFolder {
    # Returns $null when the folder can hold task files, otherwise a reason. Creates nothing that stays.
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not [IO.Path]::IsPathRooted($Path)) { return 'Choose a full folder path.' }
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $project = [IO.Path]::GetFullPath((Get-WorkdayConfiguration).Runtime.ProjectRoot).TrimEnd('\')
    if ($full -ieq $project -or $full.StartsWith("$project\", [StringComparison]::OrdinalIgnoreCase)) {
        return "The task folder must not be inside the Everyday Button project folder ($project)."
    }
    $probeFolder = $full
    if (-not [IO.Directory]::Exists($full)) {
        $parent = [IO.Path]::GetDirectoryName($full)
        if (-not $parent -or -not [IO.Directory]::Exists($parent)) { return "The folder does not exist and cannot be created here: $full" }
        $probeFolder = $parent
    }
    $probe = Join-Path $probeFolder ".everyday-button-write-test-$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($probe, 'test')
    } catch { return "The folder is not writable: $probeFolder ($($_.Exception.Message))" }
    finally { if ([IO.File]::Exists($probe)) { [IO.File]::Delete($probe) } }
    return $null
}

function Show-WorkdayTopmostOwner {
    # An invisible topmost owner keeps dialogs in front of the console and other apps.
    Add-Type -AssemblyName System.Windows.Forms
    $owner = New-Object Windows.Forms.Form
    $owner.TopMost = $true
    $owner.ShowInTaskbar = $false
    $owner.FormBorderStyle = 'None'
    $owner.StartPosition = 'CenterScreen'
    $owner.Size = New-Object Drawing.Size(1, 1)
    $owner.Opacity = 0
    $owner.Show()
    $owner.Activate()
    return $owner
}

function Show-WorkdayTaskFolderDialog {
    # Returns the chosen folder, or $null when cancelled.
    param([string]$Suggested)
    $owner = Show-WorkdayTopmostOwner
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    try {
        $dialog.Description = "Everyday Button: choose the folder for your daily task files. A year subfolder (for example $((Get-Date).ToString('yyyy'))) is added inside it.`r`nSuggested: $Suggested"
        $dialog.ShowNewFolderButton = $true
        $start = $Suggested
        while ($start -and -not [IO.Directory]::Exists($start)) { $start = [IO.Path]::GetDirectoryName($start) }
        if ($start) { $dialog.SelectedPath = $start }
        if ($dialog.ShowDialog($owner) -eq [Windows.Forms.DialogResult]::OK) { return $dialog.SelectedPath }
        return $null
    } finally { $dialog.Dispose(); $owner.Dispose() }
}

function Show-WorkdayTaskFolderMessage {
    # Returns Yes, No, Cancel or OK.
    param([string]$Text, [ValidateSet('OK', 'YesNo', 'YesNoCancel')][string]$Buttons = 'OK', [string]$Icon = 'Question')
    $owner = Show-WorkdayTopmostOwner
    try { return [string][Windows.Forms.MessageBox]::Show($owner, $Text, 'Everyday Button - task folder', $Buttons, $Icon) }
    finally { $owner.Dispose() }
}

function Resolve-WorkdayTaskFolder {
    # Makes sure a task folder is known before any task file is touched. -Interactive allows dialogs;
    # without it (children, tests, scheduled runs) a missing choice is an error, never a prompt.
    param([switch]$Interactive, [switch]$Choose)
    $config = Get-WorkdayConfiguration
    if ($config.Runtime.PlanningFromProfile) {
        if ($Choose) { throw 'This profile sets its own planning folder (Planning.OneDriveVariable / RelativeRoot), so -ChooseTaskFolder does not apply. Remove those settings from the profile to use a chosen folder.' }
        return (Get-PlanningRoot)
    }
    $saved = $config.Planning.Root
    if ($saved -and -not $Choose) {
        if ([IO.Directory]::Exists($saved)) { return $saved }
        if (-not $Interactive) { return (Get-PlanningRoot) }
        $answer = Show-WorkdayTaskFolderMessage -Icon Warning -Buttons YesNo -Text ("The saved task folder is missing:`r`n$saved`r`n`r`n" +
            "OneDrive or Dropbox may not have synced yet, or the drive is not connected. It will not be recreated.`r`n`r`n" +
            'Yes: choose another folder. No: stop now.')
        if ($answer -ne 'Yes') { throw "Stopped: the saved task folder $saved is missing and was not recreated. Restore it, or run again with -ChooseTaskFolder." }
    } elseif (-not $saved -and -not $Interactive) {
        return (Get-PlanningRoot)
    }
    if (-not $Interactive) { throw 'Choosing a task folder needs an interactive desktop session.' }

    $suggested = if ($saved) { $saved } else { Get-WorkdaySuggestedTaskFolder }
    while ($true) {
        $picked = Show-WorkdayTaskFolderDialog -Suggested $suggested
        if (-not $picked) { throw 'No task folder was chosen. Nothing was created or saved; run the button again to choose one.' }
        $problem = Test-WorkdayTaskFolder -Path $picked
        if ($problem) {
            $null = Show-WorkdayTaskFolderMessage -Icon Warning -Text "$problem`r`n`r`nChoose another folder."
            $suggested = $picked
            continue
        }
        $picked = [IO.Path]::GetFullPath($picked).TrimEnd('\')
        $year = Join-Path $picked (Get-Date).ToString('yyyy', [Globalization.CultureInfo]::InvariantCulture)
        $answer = Show-WorkdayTaskFolderMessage -Buttons YesNoCancel -Text ("Today's task files will be saved in:`r`n$year`r`n`r`n" +
            "Earlier years stay in their own subfolders, and unfinished tasks carry over across years.`r`n`r`n" +
            'Yes: save this choice for this PC. No: choose another folder. Cancel: stop.')
        if ($answer -eq 'Yes') { break }
        if ($answer -ne 'No') { throw 'No task folder was saved. Nothing was created; run the button again to choose one.' }
        $suggested = $picked
    }
    Save-WorkdayLocalSetting -Section Planning -Key Root -Value $picked
    $config.Planning.Root = $picked
    return $picked
}

function Test-WorkdayTaskFolderNeeded {
    # Entry points only ask for a folder when an enabled step reads or writes task files.
    param([ValidateSet('Start', 'End')][string]$Entry)
    $config = Get-WorkdayConfiguration
    if ($Entry -eq 'Start') { return [bool]($config.Steps.Tasks -or $config.Steps.PlanningFolder) }
    return [bool]($config.EndOfDay.ReviewTasks -or $config.EndOfDay.PrepareNextWeekday)
}
