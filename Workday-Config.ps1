function Test-WorkdayConfigurationKeys {
    param([hashtable]$Configuration)
    $sections = @{
        Planning    = @('Root', 'OneDriveVariable', 'RelativeRoot', 'Template', 'CarryOver', 'IncludeMeetings', 'IncludeMeetingSubjects', 'CalendarTimeoutSeconds')
        Apps        = @('Assistant', 'Music', 'PlaylistUrl', 'PyCharmPaths', 'DockerTimeoutSeconds', 'OllamaTimeoutSeconds')
        Steps       = @('Mute', 'Outlook', 'Music', 'PyCharm', 'PlanningFolder', 'Tasks', 'Meetings', 'Docker', 'Ollama', 'Layout', 'Timer', 'Dashboard', 'Health', 'Maintenance', 'Assistant')
        Layout      = @('Monitor', 'WindowTimeoutSeconds', 'Slots')
        Startup     = @('MinimizeWindows', 'WatchMaintenance', 'CloseAfterSeconds', 'AutoStartSummary')
        AI          = @('Model', 'TimeoutSeconds', 'Synthetic', 'SyntheticRelativeRoot')
        Maintenance = @('CheckIntervalDays', 'WindowsIntervalDays', 'Docker', 'Ollama', 'Copilot', 'Windows', 'Defender', 'OpenSettings', 'SkipWhenOffline')
        Timer       = @('Minutes', 'LogCompletedSessions', 'FlashOnExpiry')
        Health      = @('MinimumFreeGB', 'UptimeWarningDays')
        EndOfDay    = @('ReviewTasks', 'CloseApps', 'PrepareNextWeekday', 'OfferDockerStop', 'OfferOllamaStop', 'OfferShutdown', 'QuitTrayApps', 'TrayApps', 'QuitCopilotApp', 'AutoStartSummary')
        Logging     = @('RootVariable', 'RelativeRoot', 'RetentionDays', 'Transcript')
    }
    foreach ($key in $Configuration.Keys) {
        if ($key -ne 'Name' -and -not $sections.ContainsKey($key)) { throw "Unknown configuration setting: $key" }
    }
    foreach ($section in $sections.Keys) {
        if ($Configuration[$section] -isnot [hashtable]) { throw "Missing or invalid configuration section: $section" }
        foreach ($key in $Configuration[$section].Keys) {
            if ($key -notin $sections[$section]) { throw "Unknown configuration setting: $section.$key" }
        }
        foreach ($key in $sections[$section]) {
            if (-not $Configuration[$section].ContainsKey($key)) { throw "Missing configuration setting: $section.$key" }
        }
    }
}

function Merge-WorkdayConfiguration {
    param([hashtable]$Base, [hashtable]$Override, [string]$Prefix = '')
    foreach ($key in $Override.Keys) {
        if (-not $Base.ContainsKey($key)) { throw "Unknown configuration setting: $Prefix$key" }
        if ($Base[$key] -is [hashtable]) {
            if ($Override[$key] -isnot [hashtable]) { throw "Expected a settings table at $Prefix$key." }
            Merge-WorkdayConfiguration -Base $Base[$key] -Override $Override[$key] -Prefix "$Prefix$key."
        } else { $Base[$key] = $Override[$key] }
    }
}

function Get-WorkdayLocalConfigurationPath {
    # Per-PC choices live outside the project folder. Tests point this elsewhere (or at nothing).
    if ($null -ne $env:EVERYDAY_BUTTON_LOCAL_SETTINGS) { return $env:EVERYDAY_BUTTON_LOCAL_SETTINGS }
    if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) { return '' }
    return (Join-Path $env:LOCALAPPDATA 'EverydayButton\local-settings.json')
}

function ConvertTo-WorkdaySettingValue {
    param($Value)
    if ($Value -is [Management.Automation.PSCustomObject]) {
        $table = @{}
        foreach ($property in $Value.PSObject.Properties) { $table[$property.Name] = ConvertTo-WorkdaySettingValue $property.Value }
        return $table
    }
    if ($Value -is [Array]) { return , @(foreach ($item in $Value) { ConvertTo-WorkdaySettingValue $item }) }
    if ($Value -is [long] -and $Value -ge [int]::MinValue -and $Value -le [int]::MaxValue) { return [int]$Value }
    return $Value
}

function Read-WorkdayLocalConfiguration {
    param([string]$Path = (Get-WorkdayLocalConfigurationPath))
    if ([string]::IsNullOrWhiteSpace($Path) -or -not [IO.File]::Exists($Path)) { return $null }
    try {
        $text = [IO.File]::ReadAllText($Path)
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        $settings = ConvertTo-WorkdaySettingValue ($text | ConvertFrom-Json -ErrorAction Stop)
    } catch { throw "This PC's settings file $Path is not valid JSON: $($_.Exception.Message)" }
    if ($settings -isnot [hashtable]) { throw "This PC's settings file $Path must contain one JSON object, such as { `"Apps`": { `"Assistant`": `"Claude`" } }." }
    if ($settings.ContainsKey('Name')) { throw "This PC's settings file $Path must not set Name; pass a profile with -ConfigPath instead." }
    return $settings
}

function Save-WorkdayLocalSetting {
    # Sets one Section.Key in this PC's local-settings.json, keeping every other setting in the file.
    param([string]$Section, [string]$Key, $Value, [string]$Path = (Get-WorkdayLocalConfigurationPath))
    if ([string]::IsNullOrWhiteSpace($Path)) { throw "This PC's settings file has no location (LOCALAPPDATA is not set)." }
    $settings = Read-WorkdayLocalConfiguration -Path $Path
    if (-not $settings) { $settings = @{} }
    if ($settings[$Section] -isnot [hashtable]) { $settings[$Section] = @{} }
    $settings[$Section][$Key] = $Value
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    $temporary = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temporary, ($settings | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, [NullString]::Value) } else { [IO.File]::Move($temporary, $Path) }
    } finally { if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) } }
}

function Read-WorkdayConfiguration {
    param([string]$Path = "$PSScriptRoot\workday.config.psd1")
    if (-not [IO.Path]::IsPathRooted($Path)) { $Path = Join-Path $PSScriptRoot $Path }
    $resolved = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).Path
    $configuration = Import-PowerShellDataFile -LiteralPath "$PSScriptRoot\workday.config.psd1"
    # Precedence: base config < this PC's local-settings.json < the profile passed with -ConfigPath.
    $localPath = Get-WorkdayLocalConfigurationPath
    $local = Read-WorkdayLocalConfiguration -Path $localPath
    if ($local) {
        try { Merge-WorkdayConfiguration -Base $configuration -Override $local }
        catch { throw "$($_.Exception.Message) (in this PC's settings file $localPath)" }
    } else { $localPath = '' }
    $planningFromProfile = $false
    if ($resolved -ne (Join-Path $PSScriptRoot 'workday.config.psd1')) {
        $profileSettings = Import-PowerShellDataFile -LiteralPath $resolved
        Merge-WorkdayConfiguration -Base $configuration -Override $profileSettings
        # A profile that sets its own planning location wins over this PC's saved task folder.
        $planning = $profileSettings.Planning
        if ($planning -is [hashtable] -and -not $planning.ContainsKey('Root') -and
            ($planning.ContainsKey('OneDriveVariable') -or $planning.ContainsKey('RelativeRoot'))) {
            $configuration.Planning.Root = ''
            $planningFromProfile = $true
        }
    }
    Test-WorkdayConfigurationKeys -Configuration $configuration
    if ($configuration.Name -isnot [string] -or $configuration.Name -notmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]*$') { throw 'Profile Name must be a simple filename-safe identifier.' }
    foreach ($group in @(
            @{ Section = 'Steps'; Keys = @($configuration.Steps.Keys) }
            @{ Section = 'Planning'; Keys = @('CarryOver', 'IncludeMeetings', 'IncludeMeetingSubjects') }
            @{ Section = 'Maintenance'; Keys = @('Docker', 'Ollama', 'Copilot', 'Windows', 'Defender', 'OpenSettings', 'SkipWhenOffline') }
            @{ Section = 'Timer'; Keys = @('LogCompletedSessions', 'FlashOnExpiry') }
            @{ Section = 'EndOfDay'; Keys = @($configuration.EndOfDay.Keys | Where-Object { $_ -ne 'TrayApps' }) }
            @{ Section = 'Startup'; Keys = @('MinimizeWindows', 'WatchMaintenance', 'AutoStartSummary') }
            @{ Section = 'Logging'; Keys = @('Transcript') }
            @{ Section = 'AI'; Keys = @('Synthetic') }
        )) {
        foreach ($key in $group.Keys) {
            if ($configuration[$group.Section][$key] -isnot [bool]) { throw "$($group.Section).$key must be true or false." }
        }
    }
    if ($configuration.Layout.Monitor -cnotin @('Mouse', 'Primary', 'Foreground')) {
        throw 'Layout.Monitor must be Mouse, Primary, or Foreground.'
    }
    foreach ($slot in $configuration.Layout.Slots) {
        if ($slot -isnot [hashtable]) { throw 'Layout slots must be settings tables.' }
        foreach ($key in $slot.Keys) {
            if ($key -notin @('App', 'ProcessNames', 'Column', 'Columns', 'Row', 'Rows')) { throw "Unknown layout slot setting: $key" }
        }
        if ($slot.App -notin @('Tasks', 'Music', 'Outlook', 'PyCharm', 'Assistant')) {
            throw 'Each layout slot needs App = Tasks, Music, Outlook, PyCharm, or Assistant.'
        }
        # Assistant and Music windows come from the chosen app (Apps.Assistant / Apps.Music).
        if ($slot.App -notin @('Music', 'Assistant') -and -not $slot.ProcessNames) {
            throw "Layout slot $($slot.App) needs ProcessNames."
        }
        foreach ($key in @('Columns', 'Rows', 'Column', 'Row')) {
            if ($slot[$key] -isnot [int]) { throw "Layout grid $key must be an integer." }
        }
        if ($slot.Columns -lt 1 -or $slot.Rows -lt 1 -or $slot.Column -lt 0 -or $slot.Column -ge $slot.Columns -or
            $slot.Row -lt 0 -or $slot.Row -ge $slot.Rows) { throw 'Invalid layout grid coordinates.' }
    }
    foreach ($value in @($configuration.Timer.Minutes, $configuration.Maintenance.CheckIntervalDays,
            $configuration.Maintenance.WindowsIntervalDays, $configuration.Logging.RetentionDays,
            $configuration.Layout.WindowTimeoutSeconds, $configuration.Planning.CalendarTimeoutSeconds,
            $configuration.Apps.DockerTimeoutSeconds, $configuration.Apps.OllamaTimeoutSeconds, $configuration.AI.TimeoutSeconds)) {
        if ($value -isnot [int] -or $value -lt 1) { throw 'Durations, timeouts, intervals, and retention must be positive integers.' }
    }
    if ($configuration.Timer.Minutes -gt 1440) { throw 'Timer.Minutes must not exceed 1440.' }
    if ($configuration.AI.TimeoutSeconds -gt 600) { throw 'AI.TimeoutSeconds must not exceed 600.' }
    if ($configuration.AI.Model -isnot [string] -or $configuration.AI.Model -notmatch '^[A-Za-z0-9][A-Za-z0-9._:/-]*$') {
        throw 'AI.Model must name an installed local Ollama model.'
    }
    $syntheticRoot = $configuration.AI.SyntheticRelativeRoot
    if ([string]::IsNullOrWhiteSpace($syntheticRoot) -or [IO.Path]::IsPathRooted($syntheticRoot) -or
        $syntheticRoot -match '(^|[\\/])\.\.([\\/]|$)') { throw 'AI.SyntheticRelativeRoot must stay inside the local data root.' }
    if ($configuration.Startup.CloseAfterSeconds -isnot [int] -or $configuration.Startup.CloseAfterSeconds -lt 0 -or
        $configuration.Startup.CloseAfterSeconds -gt 3600) { throw 'Startup.CloseAfterSeconds must be an integer from 0 to 3600.' }
    foreach ($name in @($configuration.EndOfDay.TrayApps)) {
        if ($name -isnot [string] -or $name -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._-]*$') {
            throw 'EndOfDay.TrayApps must contain process names without paths or extensions.'
        }
    }
    foreach ($section in @('Planning', 'Logging')) {
        $relative = $configuration[$section].RelativeRoot
        if ([string]::IsNullOrWhiteSpace($relative) -or [IO.Path]::IsPathRooted($relative) -or
            $relative -match '(^|[\\/])\.\.([\\/]|$)') {
            throw "$section.RelativeRoot must remain inside its configured environment-variable folder."
        }
    }
    foreach ($variable in @($configuration.Planning.OneDriveVariable, $configuration.Logging.RootVariable)) {
        if ($variable -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw 'Configured environment-variable names are invalid.' }
    }
    foreach ($value in @($configuration.Health.MinimumFreeGB, $configuration.Health.UptimeWarningDays)) {
        if ($value -isnot [int] -or $value -lt 1) { throw 'Health thresholds must be positive integers.' }
    }
    $playlist = $null
    if (-not [uri]::TryCreate($configuration.Apps.PlaylistUrl, [UriKind]::Absolute, [ref]$playlist) -or
        $playlist.Scheme -notin @('http', 'https') -or $configuration.Apps.PlaylistUrl.Contains('"')) {
        throw 'Apps.PlaylistUrl must be an absolute HTTP or HTTPS URL.'
    }
    if ($configuration.Apps.Assistant -cnotin @('Copilot', 'Claude', 'None')) { throw 'Apps.Assistant must be Copilot, Claude, or None.' }
    if ($configuration.Apps.Music -cnotin @('FirefoxWeb', 'SpotifyApp', 'None')) { throw 'Apps.Music must be FirefoxWeb, SpotifyApp, or None.' }
    $taskRoot = $configuration.Planning.Root
    if ($taskRoot -isnot [string] -or ($taskRoot -and (-not [IO.Path]::IsPathRooted($taskRoot) -or $taskRoot -match '(^|[\\/])\.\.([\\/]|$)'))) {
        throw 'Planning.Root must be empty (choose on first run) or a full folder path such as C:\Users\me\Dropbox\PLANNING.'
    }
    $configuration.Runtime = @{
        ConfigPath = $resolved; ProjectRoot = $PSScriptRoot; LocalSettingsPath = $localPath
        PlanningFromProfile = $planningFromProfile
    }
    return $configuration
}

function Initialize-WorkdayConfiguration {
    param([string]$Path = "$PSScriptRoot\workday.config.psd1")
    $script:WorkdayConfig = Read-WorkdayConfiguration -Path $Path
}

function Get-WorkdayConfiguration {
    if (-not $script:WorkdayConfig) { Initialize-WorkdayConfiguration }
    return $script:WorkdayConfig
}

function Get-WorkdayDataRoot {
    $config = Get-WorkdayConfiguration
    $root = [Environment]::GetEnvironmentVariable($config.Logging.RootVariable)
    if ([string]::IsNullOrWhiteSpace($root)) { throw "Environment variable $($config.Logging.RootVariable) is not set." }
    return (Join-Path $root $config.Logging.RelativeRoot)
}
