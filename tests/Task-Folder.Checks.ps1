$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Workday-Config.ps1"
. "$PSScriptRoot\..\Workday-Core.ps1"
. "$PSScriptRoot\..\Workday-TaskFolder.ps1"
. "$PSScriptRoot\Test-Helpers.ps1"

function Assert {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-Failure {
    param([scriptblock]$Action, [string]$Pattern)
    try { & $Action } catch {
        Assert ($_.Exception.Message -like $Pattern) "Unexpected error: $($_.Exception.Message)"
        return
    }
    throw "Expected error: $Pattern"
}

# Dialog mocks: every dialog is counted, answers are scripted, and nothing real is shown.
$script:dialogs = 0
$script:picks = [Collections.Generic.Queue[object]]::new()
$script:messages = [Collections.Generic.List[string]]::new()
$script:answers = [Collections.Generic.Queue[string]]::new()
function Show-WorkdayTaskFolderDialog {
    param([string]$Suggested)
    $script:dialogs++
    $script:lastSuggested = $Suggested
    if ($script:picks.Count -eq 0) { throw 'Unexpected folder prompt.' }
    return $script:picks.Dequeue()
}
function Show-WorkdayTaskFolderMessage {
    param([string]$Text, [string]$Buttons = 'OK', [string]$Icon)
    $script:messages.Add("[$Icon] $Text")
    if ($Buttons -eq 'OK') { return 'OK' }
    if ($script:answers.Count -eq 0) { throw "Unexpected question: $Text" }
    return $script:answers.Dequeue()
}
function Clear-TaskFolderMock {
    $script:dialogs = 0
    $script:picks.Clear(); $script:answers.Clear(); $script:messages.Clear()
}
function Use-ChosenTaskFolderMode {
    # Like the base config on a real PC: no profile planning location, so the saved choice decides.
    Initialize-WorkdayConfiguration
    $config = Get-WorkdayConfiguration
    $config.Logging.RootVariable = 'EVERYDAY_BUTTON_TEST_DATA'
    $config.Logging.RelativeRoot = 'Runtime'
    $config.Planning.OneDriveVariable = 'EVERYDAY_BUTTON_TEST_ONEDRIVE'
    return $config
}

$fixture = New-WorkdayTestFixture
$local = $env:EVERYDAY_BUTTON_LOCAL_SETTINGS
$year = (Get-Date).ToString('yyyy', [Globalization.CultureInfo]::InvariantCulture)
try {
    $chosen = Join-Path $fixture.Root 'Chosen tasks'
    $other = Join-Path $fixture.Root 'Other tasks'
    [void][IO.Directory]::CreateDirectory($chosen)
    [void][IO.Directory]::CreateDirectory($other)

    # Child processes and non-interactive runs never prompt: no saved choice is an error.
    $config = Use-ChosenTaskFolderMode
    Assert (-not $config.Runtime.PlanningFromProfile -and $config.Planning.Root -eq '') 'Base config did not start without a task folder.'
    Assert-Failure { Get-PlanningRoot } '*No task folder has been chosen*'
    Assert-Failure { Resolve-WorkdayTaskFolder } '*No task folder has been chosen*'
    Assert-Failure { Get-DailyTaskPath } '*No task folder has been chosen*'
    Assert ($script:dialogs -eq 0 -and $script:messages.Count -eq 0) 'A non-interactive resolve showed a dialog.'
    foreach ($child in @('Workday-Tools.ps1', 'Workday-SummaryWorker.ps1', 'Workday-Calendar.ps1', 'Workday-Maintenance.ps1')) {
        $text = [IO.File]::ReadAllText((Join-Path "$PSScriptRoot\.." $child))
        Assert (-not $text.Contains('Resolve-WorkdayTaskFolder') -and -not $text.Contains('Show-WorkdayTaskFolder')) "$child can prompt for a task folder."
    }

    # No saved choice: exactly one prompt, the year folder is shown, and the choice is saved for this PC.
    Clear-TaskFolderMock
    $script:picks.Enqueue($chosen); $script:answers.Enqueue('Yes')
    $result = Resolve-WorkdayTaskFolder -Interactive
    Assert ($result -eq $chosen -and $script:dialogs -eq 1) 'First run did not prompt exactly once.'
    Assert ($script:messages[-1].Contains((Join-Path $chosen $year))) 'The resolved year folder was not shown before saving.'
    Assert ((Get-PlanningFolder) -eq (Join-Path $chosen $year)) 'The chosen folder was not used for this run.'
    $saved = [IO.File]::ReadAllText($local) | ConvertFrom-Json
    Assert ($saved.Planning.Root -eq $chosen) 'The choice was not saved in local-settings.json.'
    Assert (-not [IO.Directory]::Exists((Join-Path $chosen $year))) 'Choosing created a year folder before any task file was written.'

    # Saved choice: no prompt, also after a fresh configuration load (as a child process would do).
    Clear-TaskFolderMock
    $config = Use-ChosenTaskFolderMode
    Assert ($config.Planning.Root -eq $chosen) 'The saved choice was not loaded.'
    Assert ((Resolve-WorkdayTaskFolder -Interactive) -eq $chosen -and $script:dialogs -eq 0) 'A saved choice prompted again.'
    Assert ((Get-PlanningRoot) -eq $chosen) 'Get-PlanningRoot ignored the saved choice.'

    # Other settings in local-settings.json survive saving.
    [IO.File]::WriteAllText($local, '{ "Apps": { "Assistant": "Claude" }, "Planning": { "Root": "' + ($chosen -replace '\\', '\\') + '" } }')
    Save-WorkdayLocalSetting -Section Planning -Key Root -Value $other
    $saved = [IO.File]::ReadAllText($local) | ConvertFrom-Json
    Assert ($saved.Apps.Assistant -eq 'Claude' -and $saved.Planning.Root -eq $other) 'Saving dropped other local settings.'

    # -ChooseTaskFolder prompts even with a saved choice; "No" means choose again.
    Clear-TaskFolderMock
    $config = Use-ChosenTaskFolderMode
    $script:picks.Enqueue($chosen); $script:answers.Enqueue('No')
    $script:picks.Enqueue($chosen); $script:answers.Enqueue('Yes')
    Assert ((Resolve-WorkdayTaskFolder -Interactive -Choose) -eq $chosen -and $script:dialogs -eq 2) 'Choosing again did not re-prompt.'
    Assert ($script:lastSuggested -eq $chosen) 'Choosing again did not start from the previous pick.'

    # Cancel: clear error, nothing saved or created.
    Clear-TaskFolderMock
    $config = Use-ChosenTaskFolderMode
    $before = [IO.File]::ReadAllText($local)
    $script:picks.Enqueue($null)
    Assert-Failure { Resolve-WorkdayTaskFolder -Interactive -Choose } '*No task folder was chosen*Nothing was created*'
    Assert ([IO.File]::ReadAllText($local) -eq $before) 'Cancelling changed the saved choice.'
    Clear-TaskFolderMock
    $script:picks.Enqueue($other); $script:answers.Enqueue('Cancel')
    Assert-Failure { Resolve-WorkdayTaskFolder -Interactive -Choose } '*No task folder was saved*'
    Assert ([IO.File]::ReadAllText($local) -eq $before) 'Cancelling the confirmation saved the choice.'

    # Validation: project folder, missing parent, and an unwritable folder are rejected, then the user picks again.
    Assert ((Test-WorkdayTaskFolder -Path (Join-Path "$PSScriptRoot\.." 'templates')) -like '*inside the Everyday Button project folder*') 'A folder inside the project was accepted.'
    Assert ((Test-WorkdayTaskFolder -Path 'relative\tasks') -like '*full folder path*') 'A relative path was accepted.'
    Assert ((Test-WorkdayTaskFolder -Path (Join-Path $fixture.Root 'missing\deeper')) -like '*cannot be created*') 'A folder without a parent was accepted.'
    Assert ($null -eq (Test-WorkdayTaskFolder -Path (Join-Path $fixture.Root 'not yet created'))) 'A creatable folder was rejected.'
    Assert (-not [IO.Directory]::Exists((Join-Path $fixture.Root 'not yet created'))) 'Validation created the folder.'
    Assert (@(Get-ChildItem -LiteralPath $chosen -Force).Count -eq 0) 'The write test left a file behind.'
    $locked = Join-Path $fixture.Root 'Locked tasks'
    [void][IO.Directory]::CreateDirectory($locked)
    $acl = Get-Acl -LiteralPath $locked
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $deny = New-Object Security.AccessControl.FileSystemAccessRule($identity, 'CreateFiles, AppendData', 'Deny')
    $acl.AddAccessRule($deny)
    Set-Acl -LiteralPath $locked -AclObject $acl
    try {
        Assert ((Test-WorkdayTaskFolder -Path $locked) -like '*not writable*') 'An unwritable folder was accepted.'
        Clear-TaskFolderMock
        $script:picks.Enqueue($locked); $script:picks.Enqueue($chosen); $script:answers.Enqueue('Yes')
        Assert ((Resolve-WorkdayTaskFolder -Interactive -Choose) -eq $chosen -and $script:dialogs -eq 2) 'An unwritable pick was not rejected and re-prompted.'
        Assert ($script:messages[0] -like '*not writable*') 'The unwritable folder was not explained.'
    } finally {
        $acl = Get-Acl -LiteralPath $locked
        [void]$acl.RemoveAccessRule($deny)
        Set-Acl -LiteralPath $locked -AclObject $acl
    }

    # Saved folder missing: never recreated; interactive offers choose again or abort.
    $gone = Join-Path $fixture.Root 'Synced later'
    Save-WorkdayLocalSetting -Section Planning -Key Root -Value $gone
    Clear-TaskFolderMock
    $config = Use-ChosenTaskFolderMode
    Assert-Failure { Get-PlanningRoot } '*does not exist*not recreated*'
    Assert-Failure { Resolve-WorkdayTaskFolder } '*does not exist*not recreated*'
    $script:answers.Enqueue('No')
    Assert-Failure { Resolve-WorkdayTaskFolder -Interactive } '*Stopped*missing*not recreated*'
    Assert ($script:dialogs -eq 0 -and -not [IO.Directory]::Exists($gone)) 'Aborting a missing folder prompted or recreated it.'
    $script:answers.Enqueue('Yes'); $script:picks.Enqueue($chosen); $script:answers.Enqueue('Yes')
    Assert ((Resolve-WorkdayTaskFolder -Interactive) -eq $chosen -and $script:dialogs -eq 1) 'Choosing again after a missing folder failed.'
    Assert (-not [IO.Directory]::Exists($gone)) 'The missing folder was recreated.'

    # Profile precedence: a profile with its own planning location wins over the saved choice and never prompts.
    $profilePath = Join-Path $fixture.Root 'own-planning.psd1'
    [IO.File]::WriteAllText($profilePath, "@{ Name = 'own-planning'; Planning = @{ OneDriveVariable = 'EVERYDAY_BUTTON_TEST_ONEDRIVE'; RelativeRoot = 'Profile planning' } }")
    Initialize-WorkdayConfiguration -Path $profilePath
    $config = Get-WorkdayConfiguration
    Assert ($config.Runtime.PlanningFromProfile -and $config.Planning.Root -eq '') 'The profile did not override the saved folder.'
    Clear-TaskFolderMock
    Assert ((Resolve-WorkdayTaskFolder -Interactive) -eq (Join-Path $fixture.OneDrive 'Profile planning') -and $script:dialogs -eq 0) 'A profile planning location prompted or was ignored.'
    Assert-Failure { Resolve-WorkdayTaskFolder -Interactive -Choose } '*profile sets its own planning folder*'
    [IO.File]::WriteAllText($profilePath, "@{ Name = 'own-root'; Planning = @{ Root = '$other' } }")
    Initialize-WorkdayConfiguration -Path $profilePath
    Assert ((Get-PlanningRoot) -eq $other) 'A profile Planning.Root did not win.'
    [IO.File]::WriteAllText($profilePath, "@{ Name = 'bad-root'; Planning = @{ Root = 'relative\tasks' } }")
    Assert-Failure { Initialize-WorkdayConfiguration -Path $profilePath } '*Planning.Root must be empty*'

    # Suggestions: work OneDrive first, then Dropbox, then Documents.
    $config = Use-ChosenTaskFolderMode
    Assert ((Get-WorkdaySuggestedTaskFolder) -eq (Join-Path $fixture.OneDrive $config.Planning.RelativeRoot)) 'OneDrive was not suggested.'
    $savedDrive = $env:EVERYDAY_BUTTON_TEST_ONEDRIVE
    $savedLocal = $env:LOCALAPPDATA
    $savedRoaming = $env:APPDATA
    try {
        $env:EVERYDAY_BUTTON_TEST_ONEDRIVE = ''
        $env:LOCALAPPDATA = Join-Path $fixture.Root 'AppData'
        $env:APPDATA = Join-Path $fixture.Root 'Roaming'
        $dropbox = Join-Path $fixture.Root 'Dropbox'
        [void][IO.Directory]::CreateDirectory($dropbox)
        [void][IO.Directory]::CreateDirectory((Join-Path $env:LOCALAPPDATA 'Dropbox'))
        [IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'Dropbox\info.json'), (@{ personal = @{ path = $dropbox } } | ConvertTo-Json))
        Assert ((Get-WorkdaySuggestedTaskFolder) -eq (Join-Path $dropbox '3. PLANNING')) 'Dropbox was not suggested without work OneDrive.'
        [IO.File]::Delete((Join-Path $env:LOCALAPPDATA 'Dropbox\info.json'))
        Assert ((Get-WorkdaySuggestedTaskFolder) -eq [Environment]::GetFolderPath('MyDocuments')) 'Documents was not the last suggestion.'
    } finally { $env:EVERYDAY_BUTTON_TEST_ONEDRIVE = $savedDrive; $env:LOCALAPPDATA = $savedLocal; $env:APPDATA = $savedRoaming }

    # Entry points only ask when an enabled step uses task files.
    $config = Use-ChosenTaskFolderMode
    Assert (Test-WorkdayTaskFolderNeeded -Entry Start) 'Default start-of-day did not need a task folder.'
    foreach ($key in @($config.Steps.Keys)) { $config.Steps[$key] = $false }
    $config.EndOfDay.ReviewTasks = $false
    $config.EndOfDay.PrepareNextWeekday = $false
    Assert (-not (Test-WorkdayTaskFolderNeeded -Entry Start) -and -not (Test-WorkdayTaskFolderNeeded -Entry End)) 'Task-free runs asked for a folder.'
} finally {
    Remove-WorkdayTestFixture -Fixture $fixture
}

Write-Output 'Task folder checks passed.'
