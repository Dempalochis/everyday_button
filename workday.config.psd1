@{
    Name = 'default'
    Planning = @{
        # Task-file folder chosen on first run and saved in this PC's local-settings.json; '' = not chosen yet.
        # OneDriveVariable + RelativeRoot only pre-select the picker (a profile that sets them uses them directly).
        Root = ''
        OneDriveVariable = 'OneDriveCommercial'
        RelativeRoot = 'Documents\3. PLANNING'
        Template = 'templates\daily-tasks.txt'
        CarryOver = $true
        IncludeMeetings = $true
        IncludeMeetingSubjects = $true
        CalendarTimeoutSeconds = 60
    }
    Apps = @{
        # Per-PC choices usually go in %LOCALAPPDATA%\EverydayButton\local-settings.json (see README).
        Assistant = 'Copilot'      # Copilot | Claude | None
        Music = 'FirefoxWeb'       # FirefoxWeb (PlaylistUrl in Firefox) | SpotifyApp (desktop app) | None
        PlaylistUrl = 'https://open.spotify.com/playlist/0W4Y0neZ8rOss8fPzGr317'
        PyCharmPaths = @('JetBrains\PyCharm 2026.2.3\bin\pycharm64.exe', 'JetBrains\PyCharm\bin\pycharm64.exe')
        DockerTimeoutSeconds = 120
        OllamaTimeoutSeconds = 60
    }
    Steps = @{
        Mute = $true
        Outlook = $true
        Music = $true
        PyCharm = $true
        PlanningFolder = $true
        Tasks = $true
        Meetings = $true
        Docker = $true
        Ollama = $true
        Layout = $true
        Timer = $true
        Dashboard = $true
        Health = $true
        Maintenance = $true
        Assistant = $true
    }
    Layout = @{
        Monitor = 'Mouse'
        WindowTimeoutSeconds = 30
        Slots = @(
            @{ App = 'Outlook'; ProcessNames = @('OUTLOOK', 'olk'); Column = 0; Columns = 3; Row = 0; Rows = 1 }
            @{ App = 'Music'; Column = 1; Columns = 3; Row = 0; Rows = 1 }
            @{ App = 'Assistant'; Column = 2; Columns = 3; Row = 0; Rows = 1 }
        )
    }
    Startup = @{
        AutoStartSummary = $true
        MinimizeWindows = $true
        WatchMaintenance = $true
        CloseAfterSeconds = 30
    }
    AI = @{
        Model = 'qwen2.5:7b-instruct'
        TimeoutSeconds = 120
        Synthetic = $false
        SyntheticRelativeRoot = 'synthetic'
    }
    Maintenance = @{
        CheckIntervalDays = 7
        WindowsIntervalDays = 1
        Docker = $true
        Ollama = $true
        Copilot = $true
        Windows = $true
        Defender = $true
        OpenSettings = $false
        SkipWhenOffline = $true
    }
    Timer = @{
        Minutes = 60
        LogCompletedSessions = $true
        FlashOnExpiry = $true
    }
    Health = @{
        MinimumFreeGB = 20
        UptimeWarningDays = 7
    }
    EndOfDay = @{
        ReviewTasks = $true
        CloseApps = $true
        PrepareNextWeekday = $true
        OfferDockerStop = $true
        OfferOllamaStop = $true
        OfferShutdown = $true
        QuitTrayApps = $true
        TrayApps = @('ms-teams', 'Teams')
        # Step 6 also quits the GitHub Copilot desktop app (window and tray) without waiting for it to exit.
        QuitCopilotApp = $true
        # Start reading reflection-summary sources after today's tasks are reviewed, before Outlook closes.
        AutoStartSummary = $true
    }
    Logging = @{
        RootVariable = 'LOCALAPPDATA'
        RelativeRoot = 'EverydayButton'
        RetentionDays = 30
        Transcript = $true
    }
}
