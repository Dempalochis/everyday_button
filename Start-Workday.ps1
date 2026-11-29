param(
    [string]$ConfigPath = "$PSScriptRoot\workday.config.psd1",
    [switch]$Maintenance,
    [switch]$ChooseTaskFolder
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Workday-Desktop.ps1"
. "$PSScriptRoot\Workday-System.ps1"
. "$PSScriptRoot\Workday-TaskFolder.ps1"

function Test-AppRunning {
    param([string[]]$Names)
    return [bool](Get-Process -Name $Names -ErrorAction SilentlyContinue)
}

function Update-Copilot {
    if (Test-AppRunning -Names @('copilot')) {
        return (New-WorkdayActionResult -Status Skipped -Message 'Copilot is running; leaving it unchanged.')
    }
    if (-not (Get-Command copilot -ErrorAction SilentlyContinue)) {
        throw 'GitHub Copilot CLI is not installed or is not on PATH.'
    }

    $process = Start-Process -FilePath $env:ComSpec `
        -ArgumentList '/d /c copilot update' -NoNewWindow -Wait -PassThru
    if ($process.ExitCode -ne 0) {
        throw "Copilot update failed (exit code $($process.ExitCode)). See the output above."
    }
}

function Open-WorkdayCopilotApp {
    $names = @('github', 'copilotapp', 'copilotapphost')
    if (Get-AppWindow -ProcessNames $names -TitleContains 'Copilot') {
        return (New-WorkdayActionResult -Status Skipped -Message 'Copilot desktop window is already open.')
    }
    # The CLI's "app" command opens the current directory as a session; start only the desktop shell.
    $app = Join-Path $env:LOCALAPPDATA 'Programs\GitHub Copilot\github.exe'
    if (-not [IO.File]::Exists($app)) { throw "Copilot desktop app was not found at $app. Install it before running startup." }
    $process = Start-Process -FilePath $app -PassThru
    if ($process) { $process.Dispose() }
    return (New-WorkdayActionResult -Message 'Copilot desktop app launch requested without creating a session; startup does not wait for the window.')
}

function Update-WorkdayApp {
    param(
        [string]$PackageId,
        [string[]]$ProcessNames
    )

    if (Test-AppRunning -Names $ProcessNames) {
        return (New-WorkdayActionResult -Status Skipped -Message "$PackageId is running; skipping its update.")
    }
    if ($PackageId -eq 'Ollama.Ollama') {
        $endpoint = Get-OllamaEndpoint
        if (-not $endpoint.IsLoopback -or (Test-OllamaReady -Endpoint $endpoint)) {
            return (New-WorkdayActionResult -Status Skipped -Message 'Using an existing Ollama server; skipping the local update.')
        }
    }

    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        throw 'WinGet is not on PATH. Install or update Windows App Installer to enable app updates.'
    }
    & $winget.Source upgrade --id $PackageId --exact --source winget --silent `
        --accept-source-agreements --accept-package-agreements --disable-interactivity | Out-Host
    # WinGet reports "no applicable upgrade" with a nonzero HRESULT.
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne -1978335189) {
        throw "$PackageId update failed (exit code $LASTEXITCODE). See the WinGet output above."
    }
}

function Start-WorkdayDocker {
    if (Test-AppRunning -Names @('Docker Desktop', 'com.docker.backend', 'dockerd')) {
        return (New-WorkdayActionResult -Status Skipped -Message 'Docker Desktop is already running.')
    }
    $docker = Get-Command docker -ErrorAction SilentlyContinue
    if (-not $docker) {
        throw 'Docker Desktop is not installed or docker is not on PATH.'
    }

    & $docker.Source desktop start --timeout (Get-WorkdayConfiguration).Apps.DockerTimeoutSeconds | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "Docker Desktop startup failed (exit code $LASTEXITCODE). Check Docker Desktop and WSL."
    }
}

function Get-OllamaEndpoint {
    $address = 'http://127.0.0.1:11434'
    if ($env:OLLAMA_HOST) {
        $address = $env:OLLAMA_HOST
        if ($address -notmatch '^https?://') {
            $address = "http://$address"
        }
        # A server's wildcard bind address is not a client destination.
        $address = $address -replace '://0\.0\.0\.0(?=[:/]|$)', '://127.0.0.1'
        $address = $address -replace '://\[::\](?=[:/]|$)', '://[::1]'
    }
    return ([uri]($address.TrimEnd('/') + '/api/version'))
}

function Test-OllamaReady {
    param([uri]$Endpoint)

    try {
        $response = Invoke-RestMethod -Uri $Endpoint -TimeoutSec 2 -ErrorAction Stop
        return [bool]$response.version
    } catch {
        # Connection failures are expected while the server is starting.
        Write-Verbose "Ollama is not ready: $($_.Exception.Message)"
        return $false
    }
}

function Start-WorkdayOllama {
    if (Test-AppRunning -Names @('ollama', 'ollama app')) {
        return (New-WorkdayActionResult -Status Skipped -Message 'Ollama is already running.')
    }
    $endpoint = Get-OllamaEndpoint
    if (-not $endpoint.IsLoopback -and (Get-WorkdayConfiguration).Maintenance.SkipWhenOffline) {
        $network = Get-WorkdayNetworkState
        if ($network.State -in @('Offline', 'Limited')) {
            return (New-WorkdayActionResult -Status Skipped -Message "Remote Ollama skipped. $($network.Message)")
        }
        if ($network.State -eq 'Unknown') { Write-Warning $network.Message }
    }
    if (Test-OllamaReady -Endpoint $endpoint) {
        return (New-WorkdayActionResult -Status Skipped -Message 'The configured Ollama server is already responding.')
    }
    if (-not $endpoint.IsLoopback) {
        throw "Configured Ollama server $endpoint is unavailable. Start it on its host."
    }

    $ollama = Get-Command ollama -ErrorAction SilentlyContinue
    if (-not $ollama) {
        throw 'Ollama is not installed or is not on PATH.'
    }

    $app = Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama app.exe'
    $existing = Get-Process -Name 'ollama', 'ollama app' -ErrorAction SilentlyContinue
    if (-not $existing) {
        if (Test-Path -LiteralPath $app) {
            Start-Process -FilePath $app | Out-Null
        } else {
            Start-Process -FilePath $ollama.Source -ArgumentList 'serve' | Out-Null
        }
    }

    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $timeout = (Get-WorkdayConfiguration).Apps.OllamaTimeoutSeconds
    while ($timer.Elapsed.TotalSeconds -lt $timeout) {
        if (Test-OllamaReady -Endpoint $endpoint) {
            return
        }
        Start-Sleep -Seconds 2
    }
    throw "Ollama did not become ready at $endpoint within $timeout seconds. Check Ollama and OLLAMA_HOST."
}

function Get-DailyTip {
    param([datetime]$Date = (Get-Date))

    $tips = @(
        'Windows: Press Win+V to open clipboard history. Enable it when prompted, then reuse copied snippets.'
        'Windows: Press Win+Shift+S to capture a selected part of your screen to the clipboard.'
        'Windows: Press Win+Left or Win+Right to snap a window and arrange your workspace.'
        'Windows: Press Win+Ctrl+D to create a virtual desktop; switch with Win+Ctrl+Left or Right.'
        'Excel: Press Ctrl+T inside a data range to turn it into a filterable table.'
        'Excel: Press Alt+= below a column of numbers to insert an AutoSum formula.'
        'Excel: Press Ctrl+; to insert today''s date as a fixed value.'
        'Word: Press Ctrl+Enter to start a new page instead of adding empty paragraphs.'
        'PowerPoint: Press F5 to present from the beginning, or Shift+F5 from the current slide.'
        'Git: Run git diff --staged before committing to review exactly what your next commit will contain.'
        'Git: Run git switch - to return to the branch you were working on previously.'
        'Git: Run git log --oneline --graph --decorate -10 for a compact view of recent history.'
    )
    $day = [int][math]::Floor(($Date.Date - [datetime]'2026-01-01').TotalDays)
    $index = (($day % $tips.Count) + $tips.Count) % $tips.Count
    return $tips[$index]
}

function Invoke-Workday {
    $config = Get-WorkdayConfiguration
    Enable-WorkdaySpinner
    $run = New-WorkdayRun -Kind startup
    $script:WorkdayDate = Get-Date
    $script:WorkdayArea = $null
    $script:TaskFile = $null
    $script:CalendarRead = $null
    $script:WorkdayToolProcesses = @{}
    try {
        $steps = @(
            @{ Key = 'Layout'; Name = 'Capture monitor'; Action = { $script:WorkdayArea = Get-LaunchWorkArea } }
            @{ Key = 'Dashboard'; Name = 'Open performance dashboard'; Action = { Start-WorkdayTool -Mode Dashboard } }
            @{ Key = 'Outlook'; Name = 'Open Outlook'; Action = { Start-WorkdayOutlook } }
            @{ Key = 'Meetings'; Name = 'Start background calendar read'; Action = {
                    $settings = Get-WorkdayConfiguration
                    if (-not $settings.Steps.Tasks -or -not $settings.Planning.IncludeMeetings) {
                        return (New-WorkdayActionResult -Status Skipped -Message 'Calendar integration or task files are disabled.')
                    }
                    if (-not (Test-ClassicOutlookInstalled)) {
                        return (New-WorkdayActionResult -Status Skipped -Message 'Meetings unavailable: classic Outlook is not installed, and new Outlook has no COM access.')
                    }
                    $script:CalendarRead = Start-CalendarRead -Date $script:WorkdayDate
                    New-WorkdayActionResult -Message 'Reading the classic Outlook calendar while other apps start.'
                } 
            }
            @{ Key = 'Music'; Name = "Open $(Get-WorkdayAppLabel -Role Music)"; Action = { Open-WorkdayMusic } }
            @{ Key = 'Tasks'; Name = 'Prepare daily tasks'; Action = { $script:TaskFile = New-DailyTaskFile -Date $script:WorkdayDate } }
            @{ Key = 'PlanningFolder'; Name = 'Open planning folder'; Action = { Open-PlanningFolder -Date $script:WorkdayDate } }
            @{ Key = 'PyCharm'; Name = 'Open PyCharm welcome screen'; Action = { Start-WorkdayPyCharm } }
            @{ Key = 'Mute'; Name = 'Mute playback'; Action = { Set-WorkdayMute } }
            @{ Key = 'Timer'; Name = 'Open paused focus timer'; Action = { Start-WorkdayTool -Mode Timer -TaskPath $script:TaskFile } }
            @{ Key = 'Health'; Name = 'Read-only system health'; Action = { Get-WorkdayHealth } }
            @{ Key = 'Docker'; Name = 'Start Docker Desktop'; Action = { Start-WorkdayDocker } }
            @{ Key = 'Ollama'; Name = 'Start Ollama'; Action = { Start-WorkdayOllama } }
            @{ Key = 'Assistant'; Name = "Open $(Get-WorkdayAppLabel -Role Assistant)"; Action = { Open-WorkdayAssistant } }
            @{ Key = 'Maintenance'; Name = 'Launch background maintenance'; Action = { Start-WorkdayTool -Mode Updates } }
            @{ Key = 'Meetings'; Name = 'Refresh meeting header'; Action = {
                    if (-not $script:TaskFile) { return (New-WorkdayActionResult -Status Skipped -Message 'No task file was prepared.') }
                    if (-not $script:CalendarRead -and -not (Test-ClassicOutlookInstalled)) {
                        return (New-WorkdayActionResult -Status Skipped -Message 'Meeting header left unchanged: classic Outlook is not installed.')
                    }
                    Update-DailyMeetings -Path $script:TaskFile -Date $script:WorkdayDate -Read $script:CalendarRead
                    $script:CalendarRead = $null
                } 
            }
            @{ Key = 'Tasks'; Name = 'Open daily tasks'; Action = {
                    if (-not $script:TaskFile) { throw 'The task file could not be prepared.' }
                    Open-DailyTaskFile -Path $script:TaskFile
                } 
            }
        )
        foreach ($step in $steps) {
            $null = Invoke-WorkdayStep -Run $run -Name $step.Name -Enabled $config.Steps[$step.Key] -Action $step.Action
        }
        foreach ($slot in $config.Layout.Slots) {
            $action = {
                $processNames = $slot.ProcessNames
                $title = $null
                if ($slot.App -in @('Assistant', 'Music')) {
                    $app = Get-WorkdayAppChoice -Role $slot.App
                    if (-not $app) { return (New-WorkdayActionResult -Status Skipped -Message "No app is chosen (Apps.$($slot.App) = None).") }
                    $processNames = $app.ProcessNames
                    $title = $app.Title
                } elseif ($slot.App -eq 'Tasks') {
                    if (-not $script:TaskFile) { throw 'No daily task file is available for layout.' }
                    $title = [IO.Path]::GetFileName($script:TaskFile)
                }
                Set-WorkdayWindow -ProcessNames $processNames -TitleContains $title -Area $script:WorkdayArea `
                    -Column $slot.Column -Columns $slot.Columns -Row $slot.Row -Rows $slot.Rows
            }
            $null = Invoke-WorkdayStep -Run $run -Name "Layout/$($slot.App)" `
                -Enabled ($config.Steps.Layout -and $config.Steps[$slot.App]) -Action $action
        }
        $null = Invoke-WorkdayStep -Run $run -Name 'Minimize windows' -Enabled $config.Startup.MinimizeWindows -Action { Hide-WorkdayWindows }
        $machine = if ($config.Runtime.LocalSettingsPath) { "; this PC's settings: $($config.Runtime.LocalSettingsPath)" } else { '' }
        Write-Host "`nWelcome to your workday! Profile: $($config.Name)$machine" -ForegroundColor Cyan
        foreach ($result in $run.Results) { Write-Host "[$($result.Status)] $($result.Name): $($result.Message)" }
        Write-Host "`nToday's trick: $(Get-DailyTip)"
        if (@($run.Results | Where-Object Status -EQ 'Failed').Count) { return 1 }
        return 0
    } finally {
        Stop-CalendarRead -Read $script:CalendarRead
        Complete-WorkdayRun -Run $run
    }
}

function Get-MaintenanceRunResults {
    param([datetime]$Since)
    $root = Join-Path (Get-WorkdayDataRoot) 'logs'
    $file = Get-ChildItem -LiteralPath $root -Filter '*-maintenance.steps.csv' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $Since } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $file) { return @() }
    try { return @(Import-Csv -LiteralPath $file.FullName) }
    catch [IO.IOException] { return @() }
}

function Watch-WorkdayMaintenance {
    $config = Get-WorkdayConfiguration
    $tool = if ($script:WorkdayToolProcesses) { $script:WorkdayToolProcesses['Updates'] }
    if (-not $config.Startup.WatchMaintenance -or -not $tool) { return 0 }
    $interactive = ($Host.Name -eq 'ConsoleHost') -and -not [Console]::IsInputRedirected
    Write-Host "`nBackground maintenance is running in its own minimized window."
    if ($interactive) { Write-Host 'Press Esc to stop watching; maintenance continues on its own.' }
    $spinner = Start-WorkdaySpinner -Label 'Background maintenance in progress...' -DelayMilliseconds 0
    $results = @()
    $stoppedWatching = $false
    try {
        while ($true) {
            $results = @(Get-MaintenanceRunResults -Since $tool.Started)
            if (@($results | Where-Object Name -EQ 'Total').Count -or $tool.Process.HasExited) { break }
            if ($interactive -and [Console]::KeyAvailable -and [Console]::ReadKey($true).Key -eq 'Escape') {
                $stoppedWatching = $true
                break
            }
            Start-Sleep -Milliseconds 500
        }
    } finally { if ($spinner) { $spinner.Dispose() } }
    if ($stoppedWatching) {
        Write-Host 'Stopped watching. Maintenance results will be in its own transcript and timing CSV.'
        return 0
    }
    $results = @(Get-MaintenanceRunResults -Since $tool.Started)
    if ($results.Count -eq 0) {
        if ($tool.Process.ExitCode -eq 0) {
            Write-Host 'Maintenance was already running or had nothing to record.'
            return 0
        }
        Write-Host "Maintenance ended without results (exit code $($tool.Process.ExitCode)). Check its transcript." -ForegroundColor Red
        return 1
    }
    Write-Host "`nBackground maintenance results:" -ForegroundColor Cyan
    foreach ($result in $results) {
        $color = if ($result.Status -eq 'Failed') { 'Red' } elseif ($result.Status -eq 'Warning') { 'Yellow' } else { 'Gray' }
        Write-Host "[$($result.Status)] $($result.Name): $($result.Message)" -ForegroundColor $color
    }
    if (@($results | Where-Object Status -EQ 'Failed').Count) { return 1 }
    return 0
}

function Wait-WorkdayWelcome {
    $seconds = (Get-WorkdayConfiguration).Startup.CloseAfterSeconds
    if ($seconds -le 0 -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected) { return }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt $seconds) {
        $left = [math]::Ceiling($seconds - $clock.Elapsed.TotalSeconds)
        Write-Host -NoNewline "`rEverything is ready. Closing in $left s; press any key to keep this window open. "
        if ([Console]::KeyAvailable) {
            $null = [Console]::ReadKey($true)
            Write-Host ''
            $null = Read-Host 'Window kept open. Press Enter to close'
            return
        }
        Start-Sleep -Milliseconds 200
    }
    Write-Host ''
}

if ($MyInvocation.InvocationName -ne '.') {
    $created = $false
    $mutex = [Threading.Mutex]::new($false, 'Local\EverydayButton.StartOfDay', [ref]$created)
    if (-not $created) { $mutex.Dispose(); Write-Host 'Start of day is already running.'; exit 0 }
    try {
        Initialize-WorkdayConfiguration -Path $ConfigPath
        if ($Maintenance) { exit (Invoke-WorkdayMaintenance -InstallUpdates) }
        # Choose the task folder before the dashboard, timer or any other child process starts.
        if ($ChooseTaskFolder -or (Test-WorkdayTaskFolderNeeded -Entry Start)) {
            $null = Resolve-WorkdayTaskFolder -Interactive:([Environment]::UserInteractive) -Choose:$ChooseTaskFolder
        }
        $exitCode = Invoke-Workday
        if ((Watch-WorkdayMaintenance) -ne 0) { $exitCode = 1 }
        if ($exitCode -eq 0) { Wait-WorkdayWelcome }
        exit $exitCode
    } catch { Write-Error $_ -ErrorAction Continue; exit 1 }
    finally { $mutex.Dispose() }
}
