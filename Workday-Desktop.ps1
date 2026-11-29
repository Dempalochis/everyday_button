. "$PSScriptRoot\Workday-Core.ps1"
. "$PSScriptRoot\Workday-Planning.ps1"
. "$PSScriptRoot\Workday-Outlook.ps1"

function Initialize-DesktopInterop {
    if ('EverydayButton.Desktop' -as [type]) { return }
    Add-Type -Path "$PSScriptRoot\Workday-Desktop.cs"
}

function Get-LaunchWorkArea {
    Initialize-DesktopInterop
    return [EverydayButton.Desktop]::GetWorkArea((Get-WorkdayConfiguration).Layout.Monitor)
}

function Get-AppWindow {
    param(
        [string[]]$ProcessNames,
        [string]$TitleContains
    )

    Initialize-DesktopInterop
    $ids = @(Get-Process -Name $ProcessNames -ErrorAction SilentlyContinue |
            Select-Object -ExpandProperty Id)
    foreach ($window in [EverydayButton.Desktop]::GetWindows()) {
        if ($window.ProcessId -notin $ids) { continue }
        if ($TitleContains -and $window.Title.IndexOf($TitleContains, [StringComparison]::OrdinalIgnoreCase) -lt 0) {
            continue
        }
        return $window
    }
    return $null
}

function Get-AppExecutable {
    param([string]$Name, [string[]]$FallbackPaths = @())

    $command = Get-Command $Name -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    foreach ($root in @('HKCU:\Software', 'HKLM:\Software', 'HKLM:\Software\WOW6432Node')) {
        $key = "$root\Microsoft\Windows\CurrentVersion\App Paths\$Name"
        if (Test-Path -LiteralPath $key) {
            $path = (Get-Item -LiteralPath $key).GetValue('')
            if ($path -and (Test-Path -LiteralPath $path -PathType Leaf)) { return $path }
        }
    }
    foreach ($path in $FallbackPaths) {
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    throw "$Name was not found on PATH, in Windows App Paths, or at an expected installation location. Install it before running the button."
}

function Get-WorkdayStartAppId {
    # Finds a Microsoft Store (packaged) app's AppUserModelID, e.g. Claude_pzs8sxrjxfjjc!Claude.
    param([string]$Pattern)
    $app = Get-StartApps -ErrorAction SilentlyContinue | Where-Object { $_.AppID -like $Pattern } | Select-Object -First 1
    if ($app) { return $app.AppID }
    return $null
}

function Invoke-WorkdayStartApp {
    param([string]$AppId)
    # Packaged apps are started through the shell, the same way the Start menu starts them.
    Start-Process -FilePath 'explorer.exe' -ArgumentList "shell:AppsFolder\$AppId" | Out-Null
}

function Start-WorkdayOutlook {
    if (Test-AppRunning -Names @('OUTLOOK', 'olk')) {
        return (New-WorkdayActionResult -Status Skipped -Message 'Outlook is already running.')
    }
    # Classic Outlook first: only it offers the COM access that meetings and mail selection need.
    $outlook = $null
    try { $outlook = Get-AppExecutable -Name 'OUTLOOK.EXE' } catch { Write-Verbose $_.Exception.Message }
    if ($outlook) {
        Start-Process -FilePath $outlook | Out-Null
        return
    }
    $newOutlook = Get-WorkdayStartAppId -Pattern 'Microsoft.OutlookForWindows_*!*'
    if (-not $newOutlook) { throw 'Neither classic Outlook (OUTLOOK.EXE) nor new Outlook is installed. Install one, or set Steps.Outlook = $false.' }
    Invoke-WorkdayStartApp -AppId $newOutlook
    return (New-WorkdayActionResult -Message 'New Outlook launch requested. Classic Outlook is not installed, so meetings and mail selection are unavailable.')
}

function Get-WorkdayAppChoice {
    # The process names and window title of the app chosen for a role in Apps.Assistant or Apps.Music.
    param([ValidateSet('Assistant', 'Music')][string]$Role)
    $choice = (Get-WorkdayConfiguration).Apps[$Role]
    $catalog = @{
        Copilot    = @{ Label = 'GitHub Copilot desktop app'; ProcessNames = @('github', 'copilotapp', 'copilotapphost'); Title = 'Copilot' }
        Claude     = @{ Label = 'Claude desktop app'; ProcessNames = @('claude'); Title = 'Claude' }
        FirefoxWeb = @{ Label = 'Spotify in Firefox'; ProcessNames = @('firefox'); Title = $null }
        SpotifyApp = @{ Label = 'Spotify desktop app'; ProcessNames = @('Spotify'); Title = $null }
    }
    if ($choice -eq 'None') { return $null }
    $app = $catalog[$choice]
    return [pscustomobject]@{ Name = $choice; Label = $app.Label; ProcessNames = $app.ProcessNames; Title = $app.Title }
}

function Get-WorkdayAppLabel {
    param([ValidateSet('Assistant', 'Music')][string]$Role)
    $app = Get-WorkdayAppChoice -Role $Role
    if ($app) { return $app.Label }
    return "$($Role.ToLowerInvariant()) app (none chosen)"
}

function Open-WorkdayAssistant {
    $choice = Get-WorkdayAppChoice -Role Assistant
    if (-not $choice) { return (New-WorkdayActionResult -Status Skipped -Message 'No assistant app is chosen (Apps.Assistant = None).') }
    if ($choice.Name -eq 'Claude') { return (Open-WorkdayClaudeApp) }
    return (Open-WorkdayCopilotApp)
}

function Open-WorkdayClaudeApp {
    if (Get-AppWindow -ProcessNames @('claude') -TitleContains 'Claude') {
        return (New-WorkdayActionResult -Status Skipped -Message 'Claude desktop window is already open.')
    }
    # The standalone installer puts Claude under %LOCALAPPDATA%\AnthropicClaude; the Store version is packaged.
    $app = Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe'
    if ([IO.File]::Exists($app)) {
        $process = Start-Process -FilePath $app -PassThru
        if ($process) { $process.Dispose() }
    } else {
        $appId = Get-WorkdayStartAppId -Pattern 'Claude_*!Claude'
        if (-not $appId) { throw "Claude desktop app was not found ($app or the Microsoft Store app). Install it, or set Apps.Assistant to Copilot or None." }
        Invoke-WorkdayStartApp -AppId $appId
    }
    return (New-WorkdayActionResult -Message 'Claude desktop app launch requested; startup does not wait for the window.')
}

function Open-WorkdayMusic {
    $choice = Get-WorkdayAppChoice -Role Music
    if (-not $choice) { return (New-WorkdayActionResult -Status Skipped -Message 'No music app is chosen (Apps.Music = None).') }
    if ($choice.Name -eq 'SpotifyApp') { return (Open-WorkdaySpotifyApp) }
    return (Start-WorkdayFirefox)
}

function Get-SpotifyAppUri {
    # https://open.spotify.com/playlist/<id>?si=... -> spotify:playlist:<id>
    param([string]$Url)
    $uri = [uri]$Url
    $parts = @($uri.AbsolutePath.Trim('/').Split('/') | Where-Object { $_ })
    if ($uri.Host -ne 'open.spotify.com' -or $parts.Count -lt 2 -or $parts[-1] -notmatch '^[A-Za-z0-9]+$') {
        throw 'Apps.PlaylistUrl must be an open.spotify.com link (for example https://open.spotify.com/playlist/<id>) to open it in the Spotify app.'
    }
    return "spotify:$($parts[-2]):$($parts[-1])"
}

function Test-SpotifyAppInstalled {
    # The standalone app registers spotify:\shell\open\command; the Store app registers only the spotify: key.
    return [bool](Test-Path -LiteralPath 'Registry::HKEY_CLASSES_ROOT\spotify')
}

function Open-WorkdaySpotifyApp {
    $target = Get-SpotifyAppUri -Url (Get-WorkdayConfiguration).Apps.PlaylistUrl
    if (-not (Test-SpotifyAppInstalled)) {
        throw 'The Spotify desktop app is not installed (no spotify: link handler). Install it, or set Apps.Music to FirefoxWeb or None.'
    }
    # The spotify: link opens the playlist in the app, starting it if needed; a running app is reused.
    Start-Process -FilePath $target | Out-Null
    return (New-WorkdayActionResult -Message 'Playlist opened in the Spotify desktop app.')
}

function Start-WorkdayPyCharm {
    param([int]$TimeoutSeconds = 60)
    if (Test-AppRunning -Names @('pycharm64', 'pycharm')) {
        return (New-WorkdayActionResult -Status Skipped -Message 'PyCharm is running; existing projects were left unchanged.')
    }
    $paths = @((Get-WorkdayConfiguration).Apps.PyCharmPaths | ForEach-Object { Join-Path $env:ProgramFiles $_ })
    $paths += "$env:LOCALAPPDATA\Programs\PyCharm\bin\pycharm64.exe"
    $pycharm = Get-AppExecutable -Name 'pycharm64.exe' -FallbackPaths $paths
    $process = Start-Process -FilePath $pycharm -ArgumentList 'dontReopenProjects' -WindowStyle Minimized -PassThru
    try {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        do {
            if ($process.HasExited -and $process.ExitCode -ne 0) {
                throw "PyCharm launcher exited with code $($process.ExitCode): $pycharm. Check Apps.PyCharmPaths for a complete, current installation."
            }
            if (Get-AppWindow -ProcessNames @('pycharm64', 'pycharm')) {
                return (New-WorkdayActionResult -Message "PyCharm window is available; launch requested minimized from $pycharm.")
            }
            if ($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) { break }
            Start-Sleep -Milliseconds 250
        } while ($true)
        throw "No PyCharm window appeared within $TimeoutSeconds seconds after launching $pycharm. Check its startup logs and Apps.PyCharmPaths."
    } finally { $process.Dispose() }
}

function Start-WorkdayFirefox {
    $firefox = Get-AppExecutable -Name 'firefox.exe'
    $url = (Get-WorkdayConfiguration).Apps.PlaylistUrl
    Start-Process -FilePath $firefox -ArgumentList "-new-tab `"$url`"" | Out-Null
}

function Test-PlanningFolderOpen {
    param([string]$Folder = (Get-PlanningFolder))
    $shell = New-Object -ComObject Shell.Application
    try {
        foreach ($window in $shell.Windows()) {
            try {
                if ([IO.Path]::GetFileName($window.FullName) -ine 'explorer.exe') { continue }
                $path = $window.Document.Folder.Self.Path
                if ($path -and $path.TrimEnd('\') -ieq $Folder.TrimEnd('\')) {
                    return $true
                }
            } catch {
                Write-Verbose "Could not inspect a changing Explorer window: $($_.Exception.Message)"
            }
        }
        return $false
    } finally {
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
}

function Open-PlanningFolder {
    param([datetime]$Date = (Get-Date))
    $folder = Get-PlanningFolder -Date $Date
    [void][IO.Directory]::CreateDirectory($folder)
    if (Test-PlanningFolderOpen -Folder $folder) {
        return (New-WorkdayActionResult -Status Skipped -Message 'The planning folder is already open.')
    }
    Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$folder`"" | Out-Null
}

function Open-DailyTaskFile {
    param([string]$Path)

    $name = [IO.Path]::GetFileName($Path)
    if (Get-AppWindow -ProcessNames @('notepad++') -TitleContains $name) {
        return (New-WorkdayActionResult -Status Skipped -Message "Today's task file is already open in Notepad++.")
    }
    $editor = Get-AppExecutable -Name 'notepad++.exe'
    Start-Process -FilePath $editor -ArgumentList "`"$Path`"" | Out-Null
}

function Get-ColumnBounds {
    param(
        $Area,
        [int]$Column,
        [int]$Columns = 3,
        [int]$Row = 0,
        [int]$Rows = 1
    )

    if (-not $Area) { throw 'The launch monitor could not be captured.' }
    if ($Columns -lt 1 -or $Rows -lt 1 -or $Column -lt 0 -or $Column -ge $Columns -or $Row -lt 0 -or $Row -ge $Rows) {
        throw 'Invalid window grid coordinates.'
    }
    $width = $Area.Right - $Area.Left
    $left = $Area.Left + [int][math]::Floor($width * $Column / $Columns)
    $right = $Area.Left + [int][math]::Floor($width * ($Column + 1) / $Columns)
    $height = $Area.Bottom - $Area.Top
    $top = $Area.Top + [int][math]::Floor($height * $Row / $Rows)
    $bottom = $Area.Top + [int][math]::Floor($height * ($Row + 1) / $Rows)
    return [pscustomobject]@{
        X      = $left
        Y      = $top
        Width  = $right - $left
        Height = $bottom - $top
    }
}

function Set-WorkdayWindow {
    param(
        [string[]]$ProcessNames,
        [string]$TitleContains,
        $Area,
        [int]$Column,
        [int]$Columns = 3,
        [int]$Row = 0,
        [int]$Rows = 1
    )

    $bounds = Get-ColumnBounds -Area $Area -Column $Column -Columns $Columns -Row $Row -Rows $Rows
    $timeout = (Get-WorkdayConfiguration).Layout.WindowTimeoutSeconds
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $attempt = 0
    $lastError = $null
    do {
        $window = Get-AppWindow -ProcessNames $ProcessNames -TitleContains $TitleContains
        if ($window) {
            $attempt++
            try {
                [EverydayButton.Desktop]::PlaceWindow(
                    $window.Handle, $bounds.X, $bounds.Y, $bounds.Width, $bounds.Height)
                return
            } catch {
                $inner = $_.Exception
                while ($inner.InnerException) { $inner = $inner.InnerException }
                # Starting apps may restore their saved geometry after the first placement.
                if ($inner -isnot [InvalidOperationException] -or $attempt -ge 3) { throw }
                $lastError = $_
                Start-Sleep -Milliseconds 700
                continue
            }
        }
        Start-Sleep -Milliseconds 500
    } while ($timer.Elapsed.TotalSeconds -lt $timeout)
    if ($lastError) { throw $lastError }
    throw "No visible window found for $($ProcessNames -join '/') within $timeout seconds."
}

function Get-WorkdayKeepVisibleProcessIds {
    $ids = [Collections.Generic.List[int]]::new()
    $ids.Add($PID)
    $names = @('OUTLOOK', 'olk')
    $music = Get-WorkdayAppChoice -Role Music
    if ($music) { $names += $music.ProcessNames }
    foreach ($process in @(Get-Process -Name $names -ErrorAction SilentlyContinue)) {
        $ids.Add($process.Id)
    }
    if ($script:WorkdayToolProcesses) {
        foreach ($mode in @('Dashboard')) {
            $tool = $script:WorkdayToolProcesses[$mode]
            if ($tool -and -not $tool.Process.HasExited) { $ids.Add($tool.Process.Id) }
        }
    }
    # Dashboards already open from an earlier run are identified by their window titles; the assistant
    # desktop app is opened by startup without waiting, so its window must not be minimized either.
    $assistant = Get-WorkdayAppChoice -Role Assistant
    foreach ($window in [EverydayButton.Desktop]::GetWindows()) {
        if ($window.Title -eq 'Everyday Button - Performance dashboard') { $ids.Add($window.ProcessId) }
        elseif ($assistant -and $window.Title -like "*$($assistant.Title)*") {
            $process = Get-Process -Id $window.ProcessId -ErrorAction SilentlyContinue
            if ($process -and $process.ProcessName -in $assistant.ProcessNames) { $ids.Add($window.ProcessId) }
        }
    }
    return $ids.ToArray()
}

function Hide-WorkdayWindows {
    Initialize-DesktopInterop
    $count = [EverydayButton.Desktop]::MinimizeWindows((Get-WorkdayKeepVisibleProcessIds),
        [EverydayButton.Desktop]::GetConsoleWindows())
    $kept = @('Outlook') + @(foreach ($role in @('Music', 'Assistant')) { $app = Get-WorkdayAppChoice -Role $role; if ($app) { $app.Label } })
    return (New-WorkdayActionResult -Message "$count window(s) minimized; $($kept -join ', ') left unminimized; progress console and dashboard stay visible.")
}
