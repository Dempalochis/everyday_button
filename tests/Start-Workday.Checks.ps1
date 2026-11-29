$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Start-Workday.ps1"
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
    & {
        $date = [datetime]'2026-11-10'
        Assert ((Get-DailyTip $date) -eq (Get-DailyTip $date.AddHours(12))) 'Tip changed within one day.'
        Assert ((Get-DailyTip $date) -ne (Get-DailyTip $date.AddDays(1))) 'Tip did not rotate.'
    }

    $savedHost = $env:OLLAMA_HOST
    try {
        $env:OLLAMA_HOST = ''
        Assert ((Get-OllamaEndpoint).AbsoluteUri -eq 'http://127.0.0.1:11434/api/version') 'Default endpoint failed.'
        $env:OLLAMA_HOST = '0.0.0.0:12345'
        Assert ((Get-OllamaEndpoint).AbsoluteUri -eq 'http://127.0.0.1:12345/api/version') 'Wildcard endpoint failed.'
        $env:OLLAMA_HOST = 'https://example.test:12345/'
        Assert ((Get-OllamaEndpoint).AbsoluteUri -eq 'https://example.test:12345/api/version') 'Custom endpoint failed.'
    } finally { $env:OLLAMA_HOST = $savedHost }

    & {
        function Invoke-RestMethod { return @{ version = 'test' } }
        Assert (Test-OllamaReady -Endpoint 'http://localhost:11434/api/version') 'Healthy Ollama was not detected.'
        function Invoke-RestMethod { throw 'Connection refused' }
        Assert (-not (Test-OllamaReady -Endpoint 'http://localhost:11434/api/version')) 'Unreachable Ollama was treated as ready.'
    }

    & {
        function Test-AppRunning { return $true }
        function Get-Command { throw 'A running app must not be updated or launched.' }
        function Start-Process { throw 'A running app must not be launched again.' }
        Update-Copilot
        Update-WorkdayApp -PackageId 'Docker.DockerDesktop' -ProcessNames @('Docker Desktop')
        Update-WorkdayApp -PackageId 'Ollama.Ollama' -ProcessNames @('ollama')
        Start-WorkdayDocker
        Start-WorkdayOllama
        Start-WorkdayOutlook
        Start-WorkdayPyCharm
    }

    & {
        function Test-AppRunning { return $false }
        function Get-Command { return [pscustomobject]@{ Source = 'mock.exe' } }
        function Start-Process { return [pscustomobject]@{ ExitCode = 0 } }
        Update-Copilot
        function Start-Process { return [pscustomobject]@{ ExitCode = 7 } }
        Assert-Throws { Update-Copilot } '*exit code 7*'
        function Get-Command { return $null }
        Assert-Throws { Update-Copilot } '*not installed*'
    }

    & {
        function Test-AppRunning { return $false }
        function Get-OllamaEndpoint { return [uri]'http://127.0.0.1:11434/api/version' }
        function Test-OllamaReady { return $false }
        function Get-Command { return [pscustomobject]@{ Source = 'Invoke-TestWinget' } }
        function Invoke-TestWinget {
            $script:updateArguments = $args -join ' '
            $global:LASTEXITCODE = 0
        }
        Update-WorkdayApp -PackageId 'Docker.DockerDesktop' -ProcessNames @('Docker Desktop')
        Assert ($script:updateArguments -like 'upgrade --id Docker.DockerDesktop --exact --source winget --silent *') 'Wrong update target or flags.'
        Assert ($script:updateArguments -notmatch '--all|--force|--allow-reboot') 'Unsafe update flags were used.'
        Update-WorkdayApp -PackageId 'Ollama.Ollama' -ProcessNames @('ollama')
        Assert ($script:updateArguments -like '*--id Ollama.Ollama *') 'Ollama update targeted the wrong package.'
        function Invoke-TestWinget { $global:LASTEXITCODE = -1978335189 }
        Update-WorkdayApp -PackageId 'Docker.DockerDesktop' -ProcessNames @('Docker Desktop')
        function Invoke-TestWinget { $global:LASTEXITCODE = 8 }
        Assert-Throws { Update-WorkdayApp -PackageId 'Docker.DockerDesktop' -ProcessNames @('Docker Desktop') } '*exit code 8*'
        function Get-Command { return $null }
        Assert-Throws { Update-WorkdayApp -PackageId 'Docker.DockerDesktop' -ProcessNames @('Docker Desktop') } '*WinGet*'
        function Get-Command { throw 'A remote or responsive Ollama server must skip the local update.' }
        function Get-OllamaEndpoint { return [uri]'http://example.test:11434/api/version' }
        function Get-WorkdayNetworkState { return @{ State = 'Online'; Message = 'Test online state' } }
        Update-WorkdayApp -PackageId 'Ollama.Ollama' -ProcessNames @('ollama')
        function Get-OllamaEndpoint { return [uri]'http://127.0.0.1:11434/api/version' }
        function Test-OllamaReady { return $true }
        Update-WorkdayApp -PackageId 'Ollama.Ollama' -ProcessNames @('ollama')
    }

    & {
        function Test-AppRunning { return $false }
        function Get-Command { return [pscustomobject]@{ Source = 'Invoke-TestDocker' } }
        function Invoke-TestDocker {
            $script:dockerArguments = $args -join ' '
            $global:LASTEXITCODE = 0
        }
        Start-WorkdayDocker
        Assert ($script:dockerArguments -eq 'desktop start --timeout 120') 'Docker startup arguments were incorrect.'
        function Invoke-TestDocker { $global:LASTEXITCODE = 8 }
        Assert-Throws { Start-WorkdayDocker } '*exit code 8*'
    }

    & {
        function Test-AppRunning { return $false }
        function Get-OllamaEndpoint { return [uri]'http://127.0.0.1:11434/api/version' }
        function Test-OllamaReady { return $true }
        function Start-Process { throw 'A responsive Ollama server must not be launched again.' }
        Start-WorkdayOllama

        function Get-Command { return [pscustomobject]@{ Source = 'mock-ollama.exe' } }
        function Get-Process { return $null }
        function Start-Sleep {}
        function Start-Process {
            param($FilePath, $ArgumentList)
            $script:launchPath = $FilePath
            $script:launchArguments = $ArgumentList
        }
        function Test-Path { return $true }
        function Test-OllamaReady {
            $script:probes++
            return ($script:probes -ge 3)
        }
        $script:probes = 0
        Start-WorkdayOllama
        Assert ($script:launchPath -like '*\Programs\Ollama\ollama app.exe') 'Ollama app was not preferred.'
        Assert ($script:probes -eq 3) 'Ollama startup did not wait for readiness.'
        function Test-Path { return $false }
        $script:probes = 0
        Start-WorkdayOllama
        Assert ($script:launchPath -eq 'mock-ollama.exe') 'Ollama CLI fallback was not launched.'
        Assert ($script:launchArguments -eq 'serve') 'Ollama CLI fallback did not use serve.'
        function Get-OllamaEndpoint { return [uri]'http://example.test:11434/api/version' }
        function Test-OllamaReady { return $false }
        function Start-Process { throw 'A remote endpoint must not launch a local server.' }
        Assert-Throws { Start-WorkdayOllama } '*Start it on its host*'
    }

    & {
        function Get-AppExecutable { param($Name, $FallbackPaths); return "C:\Mock Apps\$Name" }
        function Test-AppRunning { return $false }
        function Get-AppWindow { return @{ Handle = 123 } }
        function Start-Process {
            param($FilePath, $ArgumentList, $WindowStyle, [switch]$PassThru)
            $script:launchPath = $FilePath
            $script:launchArguments = $ArgumentList
            $script:launchWindowStyle = $WindowStyle
            if ($PassThru) {
                $process = [pscustomobject]@{ HasExited = $false; ExitCode = 0 }
                $process | Add-Member ScriptMethod Dispose { $script:pycharmDisposed = $true }
                return $process
            }
        }
        Start-WorkdayOutlook
        Assert ($script:launchPath -eq 'C:\Mock Apps\OUTLOOK.EXE') 'Outlook was not launched.'
        Start-WorkdayPyCharm
        Assert ($script:launchPath -eq 'C:\Mock Apps\pycharm64.exe') 'PyCharm was not launched.'
        Assert ($script:launchArguments -eq 'dontReopenProjects') 'PyCharm was not instructed to show its welcome screen without opening a project.'
        Assert ($script:launchWindowStyle -eq 'Minimized') 'PyCharm was not launched minimized.'
        Start-WorkdayFirefox
        Assert ($script:launchPath -eq 'C:\Mock Apps\firefox.exe') 'Firefox was not launched.'
        Assert ($script:launchArguments -eq "-new-tab `"$((Get-WorkdayConfiguration).Apps.PlaylistUrl)`"") 'Playlist was not opened in a new tab.'
    }

    & {
        function Test-AppRunning { return $false }
        function Get-AppExecutable { return 'C:\Old PyCharm\pycharm64.exe' }
        function Get-AppWindow { return $null }
        $script:pycharmExitCode = 1
        $script:pycharmHasExited = $true
        $script:pycharmDisposed = $false
        function Start-Process {
            $process = [pscustomobject]@{ HasExited = $script:pycharmHasExited; ExitCode = $script:pycharmExitCode }
            $process | Add-Member ScriptMethod Dispose { $script:pycharmDisposed = $true }
            return $process
        }
        Assert-Throws { Start-WorkdayPyCharm } '*exited with code 1*Apps.PyCharmPaths*'
        Assert $script:pycharmDisposed 'Failed PyCharm launcher handle was left open.'
        $script:pycharmExitCode = 0
        Assert-Throws { Start-WorkdayPyCharm -TimeoutSeconds 0 } '*No PyCharm window appeared*'
        $script:pycharmHasExited = $false
        Assert-Throws { Start-WorkdayPyCharm -TimeoutSeconds 0 } '*No PyCharm window appeared*'
    }

    & {
        function Get-Command { return $null }
        function Test-Path {
            param($LiteralPath, $PathType)
            return ($LiteralPath -eq 'C:\Mock Apps\PyCharm\bin\pycharm64.exe' -and $PathType -eq 'Leaf')
        }
        $path = Get-AppExecutable -Name 'pycharm64.exe' -FallbackPaths @(
            'C:\Missing\pycharm64.exe', 'C:\Mock Apps\PyCharm\bin\pycharm64.exe'
        )
        Assert ($path -eq 'C:\Mock Apps\PyCharm\bin\pycharm64.exe') 'PyCharm installation-path fallback failed.'
        Assert-Throws { Get-AppExecutable -Name 'pycharm64.exe' -FallbackPaths @('C:\Missing\pycharm64.exe') } '*was not found*'
    }

    & {
        $testFolder = Get-PlanningFolder -Date ([datetime]'2026-11-10')
        $path = New-DailyTaskFile -Date ([datetime]'2026-11-10')
        Assert ([IO.Path]::GetFileName($path) -eq '20261110 - day tasks.txt') 'Wrong daily filename.'
        Assert ([IO.File]::Exists($path)) 'Daily file was not created.'
        [IO.File]::WriteAllText($path, 'Keep my tasks.')
        $again = New-DailyTaskFile -Date ([datetime]'2026-11-10')
        Assert ($again -eq $path) 'Existing task file was not reused.'
        Assert ([IO.File]::ReadAllText($path) -eq 'Keep my tasks.') 'Existing tasks were overwritten.'

        function Get-AppWindow { return [pscustomobject]@{ Handle = 123 } }
        function Test-PlanningFolderOpen { return $true }
        function Start-Process { throw 'An already open file or folder must not be opened again.' }
        Open-DailyTaskFile -Path $path
        Open-PlanningFolder -Date ([datetime]'2026-11-10')
        function Get-AppWindow { return $null }
        function Get-AppExecutable { return 'C:\Mock Apps\notepad++.exe' }
        function Test-PlanningFolderOpen { return $false }
        function Start-Process {
            param($FilePath, $ArgumentList)
            $script:launchPath = $FilePath
            $script:launchArguments = $ArgumentList
        }
        Open-DailyTaskFile -Path $path
        Assert ($script:launchPath -eq 'C:\Mock Apps\notepad++.exe') 'Task file was not opened in Notepad++.'
        Assert ($script:launchArguments -eq "`"$path`"") 'Task path was not quoted.'
        Open-PlanningFolder -Date ([datetime]'2026-11-10')
        Assert ($script:launchPath -eq 'explorer.exe') 'Planning folder was not opened in Explorer.'
        Assert ($script:launchArguments -eq "`"$testFolder`"") 'Planning folder path was not quoted.'
    }

    & {
        $area = [pscustomobject]@{ Left = -1601; Top = -100; Right = 0; Bottom = 900 }
        $columns = @(0..2 | ForEach-Object { Get-ColumnBounds -Area $area -Column $_ })
        Assert ($columns[0].X -eq -1601) 'Left edge on a secondary monitor was lost.'
        Assert (($columns[0].Width + $columns[1].Width + $columns[2].Width) -eq 1601) 'Thirds lost rounding pixels.'
        Assert (($columns[0].X + $columns[0].Width) -eq $columns[1].X) 'First two columns do not meet.'
        Assert (($columns[1].X + $columns[1].Width) -eq $columns[2].X) 'Last two columns do not meet.'
        Assert (($columns[2].X + $columns[2].Width) -eq 0) 'Right edge was lost.'
        Assert ($columns[0].Y -eq -100 -and $columns[0].Height -eq 1000) 'Work-area height or taskbar offset was lost.'
        Assert-Throws { Get-ColumnBounds -Area $null -Column 0 } '*launch monitor*'
    }

    & {
        $script:copilotWindow = $false
        $script:copilotLaunches = [Collections.Generic.List[object]]::new()
        $script:copilotLauncherDisposed = 0
        function Get-AppWindow {
            param($ProcessNames, $TitleContains)
            Assert ($ProcessNames -contains 'github' -and $TitleContains -eq 'Copilot') 'Copilot desktop window detection used the wrong process or title.'
            if ($script:copilotWindow) { return @{ Handle = 123 } }
        }
        function Get-Command { throw 'Opening the desktop app must not use the CLI, which creates a session.' }
        function Start-Sleep { throw 'Copilot desktop startup must not wait.' }
        function Start-Process {
            param($FilePath, $ArgumentList, [switch]$Wait, [switch]$NoNewWindow, [switch]$PassThru, $WindowStyle)
            Assert (-not $Wait -and -not $NoNewWindow -and $PassThru) 'Desktop startup waited for, or shared the console with, the launcher.'
            $script:copilotLaunches.Add([pscustomobject]@{ FilePath = $FilePath; ArgumentList = $ArgumentList; WindowStyle = $WindowStyle })
            $process = [pscustomobject]@{}
            $process | Add-Member -MemberType ScriptMethod -Name Dispose -Value { $script:copilotLauncherDisposed++ }
            return $process
        }
        $previous = $env:LOCALAPPDATA
        $env:LOCALAPPDATA = Join-Path $fixture.Root 'copilot-local'
        try {
            Assert-Throws { Open-WorkdayCopilotApp } '*Copilot desktop app was not found*'
            $app = Join-Path $env:LOCALAPPDATA 'Programs\GitHub Copilot\github.exe'
            [void][IO.Directory]::CreateDirectory((Split-Path $app))
            [IO.File]::WriteAllText($app, '')
            $result = Open-WorkdayCopilotApp
            $launch = $script:copilotLaunches[0]
            Assert ($launch.FilePath -eq $app -and -not $launch.ArgumentList -and -not $launch.WindowStyle) 'Startup did not open only the desktop app without session arguments.'
            Assert ($result.Status -eq 'Ready' -and $result.Message -like '*without creating a session*does not wait*') 'Copilot desktop launch did not return immediately.'
            Assert ($script:copilotLauncherDisposed -eq 1) 'The launcher handle was not released.'
            $script:copilotWindow = $true
            $result = Open-WorkdayCopilotApp
            Assert ($result.Status -eq 'Skipped' -and $script:copilotLaunches.Count -eq 1) 'An already-open Copilot desktop window was relaunched.'
        } finally { $env:LOCALAPPDATA = $previous }
    }

    & {
        Initialize-DesktopInterop
        function Get-Process {
            param($Name, $Id)
            if ($Name) {
                $script:keepNames = $Name -join ','
                return @(@{ Id = 100001 }, @{ Id = 100002 })
            }
            return @{ ProcessName = 'github' }
        }
        $script:WorkdayToolProcesses = @{
            Timer     = @{ Process = @{ Id = 100003; HasExited = $false } }
            Dashboard = @{ Process = @{ Id = 100004; HasExited = $false } }
        }
        $keep = @(Get-WorkdayKeepVisibleProcessIds)
        Assert ($script:keepNames -eq 'OUTLOOK,olk,firefox') 'Outlook (classic/new) and Firefox were not excluded from minimization.'
        Assert ($keep -contains 100001 -and $keep -contains 100002 -and $keep -contains 100004) 'Apps or the progress dashboard would be minimized.'
        Assert ($keep -notcontains 100003) 'The focus timer was incorrectly exempted from minimization.'
        $config = Get-WorkdayConfiguration
        try {
            $config.Apps.Music = 'SpotifyApp'
            $config.Apps.Assistant = 'Claude'
            $null = Get-WorkdayKeepVisibleProcessIds
            Assert ($script:keepNames -eq 'OUTLOOK,olk,Spotify') 'The Spotify app was not kept visible.'
        } finally { $config.Apps.Music = 'FirefoxWeb'; $config.Apps.Assistant = 'Copilot' }
        $script:WorkdayToolProcesses = @{}
    }

    & {
        (Get-WorkdayConfiguration).Steps.Layout = $true
        $script:calls = [Collections.Generic.List[string]]::new()
        function Get-LaunchWorkArea { return @{ Left = 0; Top = 0; Right = 3440; Bottom = 1392 } }
        function Set-WorkdayMute { $script:calls.Add('mute') }
        function Start-WorkdayTool { param($Mode); $script:calls.Add("tool:$Mode") }
        function Update-Copilot { throw 'Foreground startup must not update Copilot.' }
        function Update-WorkdayApp { throw 'Foreground startup must not install app updates.' }
        function Update-DailyMeetings { $script:calls.Add('meetings') }
        function Get-WorkdayHealth { $script:calls.Add('health') }
        function Start-WorkdayDocker { $script:calls.Add('docker') }
        function Start-WorkdayOllama { $script:calls.Add('ollama') }
        function Open-WorkdayAssistant { $script:calls.Add('copilot-app') }
        $script:classicOutlook = $true
        $script:outlookFails = $false
        function Test-ClassicOutlookInstalled { return $script:classicOutlook }
        function Start-WorkdayOutlook { $script:calls.Add('outlook'); if ($script:outlookFails) { throw 'Mock launch failure' } }
        function Start-WorkdayPyCharm { $script:calls.Add('pycharm') }
        function Open-WorkdayMusic { $script:calls.Add('firefox') }
        function Open-PlanningFolder { $script:calls.Add('explorer') }
        function New-DailyTaskFile { return 'C:\Mock\20261110 - day tasks.txt' }
        function Open-DailyTaskFile { $script:calls.Add('notepad') }
        function Start-CalendarRead { $script:calls.Add('calendar'); return 'pending-read' }
        function Update-DailyMeetings { param($Path, $Date, $Read); Assert ($Read -eq 'pending-read') 'Background calendar read was not reused.'; $script:calls.Add('meetings') }
        function Stop-CalendarRead { param($Read); Assert ($null -eq $Read) 'A consumed calendar read was stopped again.' }
        function Hide-WorkdayWindows { $script:calls.Add('minimize') }
        function Set-WorkdayWindow {
            param($ProcessNames, $TitleContains, $Area, $Column, $Columns, $Row, $Rows)
            Assert ($Columns -eq 3 -and $Rows -eq 1 -and $Row -eq 0 -and $Area.Right -eq 3440) 'Layout did not use three full-height columns on the captured monitor.'
            if ($Column -eq 0) { Assert ($ProcessNames -contains 'OUTLOOK') 'Outlook was not placed on the left.' }
            elseif ($Column -eq 1) { Assert ($ProcessNames -contains 'firefox') 'Firefox was not placed in the middle.' }
            elseif ($Column -eq 2) { Assert ($ProcessNames -contains 'github' -and $TitleContains -eq 'Copilot') 'Copilot was not placed on the right with its title filter.' }
            else { throw 'Unexpected layout column.' }
            $script:calls.Add("layout:$Column")
        }
        $expected = 'tool:Dashboard,outlook,calendar,firefox,explorer,pycharm,mute,tool:Timer,health,docker,ollama,copilot-app,tool:Updates,meetings,notepad,layout:0,layout:1,layout:2,minimize'
        Assert ((Invoke-Workday) -eq 0) 'Successful workflow returned failure.'
        Assert (($script:calls -join ',') -eq $expected) 'Workflow ran steps in the wrong order.'
        $script:calls.Clear()
        (Get-WorkdayConfiguration).Steps.Layout = $false
        Assert ((Invoke-Workday) -eq 0) 'Disabling layout failed startup.'
        Assert (($script:calls -join ',') -eq $expected.Replace(',layout:0,layout:1,layout:2', '')) 'Disabled layout still repositioned windows.'
        (Get-WorkdayConfiguration).Steps.Layout = $true
        $script:calls.Clear()
        $script:outlookFails = $true
        Assert ((Invoke-Workday) -eq 1) 'Failed workflow returned success.'
        Assert (($script:calls -join ',') -eq $expected) 'Workflow stopped after an error.'

        # Without classic Outlook, both meeting steps are skipped (no helper, header untouched) and startup succeeds.
        $script:outlookFails = $false
        $script:classicOutlook = $false
        $script:calls.Clear()
        Assert ((Invoke-Workday) -eq 0) 'A PC without classic Outlook failed startup.'
        Assert (($script:calls -join ',') -eq $expected.Replace('outlook,calendar,', 'outlook,').Replace(',meetings', '')) 'Meeting steps ran without classic Outlook.'
    }

    & {
        # Assistant choice: Claude (Store app), Copilot, or None.
        $config = Get-WorkdayConfiguration
        $script:launches = [Collections.Generic.List[string]]::new()
        function Start-Process {
            param($FilePath, $ArgumentList, [switch]$PassThru)
            $script:launches.Add("$FilePath $ArgumentList".Trim())
            if ($PassThru) { $p = [pscustomobject]@{}; $p | Add-Member ScriptMethod Dispose {}; return $p }
        }
        function Get-AppWindow { if ($script:window) { return @{ Handle = 1 } } }
        function Get-WorkdayStartAppId { return $script:startAppId }
        function Invoke-WorkdayStartApp { param($AppId); $script:launches.Add("shell:$AppId") }
        $previous = $env:LOCALAPPDATA
        $env:LOCALAPPDATA = Join-Path $fixture.Root 'assistant-local'
        try {
            $config.Apps.Assistant = 'Claude'
            Assert ((Get-WorkdayAppLabel -Role Assistant) -eq 'Claude desktop app') 'Claude label was wrong.'
            $script:startAppId = 'Claude_test!Claude'
            $result = Open-WorkdayAssistant
            Assert ($result.Status -eq 'Ready' -and $script:launches[-1] -eq 'shell:Claude_test!Claude') 'Store Claude was not started through the shell.'
            $app = Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe'
            [void][IO.Directory]::CreateDirectory((Split-Path $app))
            [IO.File]::WriteAllText($app, '')
            $null = Open-WorkdayAssistant
            Assert ($script:launches[-1] -eq $app) 'Installed Claude was not preferred.'
            [IO.File]::Delete($app)
            $script:window = $true
            $count = $script:launches.Count
            Assert ((Open-WorkdayAssistant).Status -eq 'Skipped' -and $script:launches.Count -eq $count) 'An open Claude window was relaunched.'
            $script:window = $false
            $script:startAppId = $null
            Assert-Throws { Open-WorkdayAssistant } '*Claude desktop app was not found*'
            $choice = Get-WorkdayAppChoice -Role Assistant
            Assert (($choice.ProcessNames -join ',') -eq 'claude' -and $choice.Title -eq 'Claude') 'Claude layout target was wrong.'
            $config.Apps.Assistant = 'None'
            Assert ((Open-WorkdayAssistant).Status -eq 'Skipped') 'Assistant None still launched an app.'
            Assert ($null -eq (Get-WorkdayAppChoice -Role Assistant)) 'Assistant None still had a layout target.'
            $config.Apps.Assistant = 'Copilot'
            Assert-Throws { Open-WorkdayAssistant } '*Copilot desktop app was not found*'
        } finally { $env:LOCALAPPDATA = $previous; $config.Apps.Assistant = 'Copilot' }

        # Music choice: Spotify desktop app opens the playlist through its spotify: link.
        Assert ((Get-SpotifyAppUri -Url 'https://open.spotify.com/playlist/0W4Y0neZ8rOss8fPzGr317?si=abc') -eq 'spotify:playlist:0W4Y0neZ8rOss8fPzGr317') 'Playlist link was not converted.'
        Assert ((Get-SpotifyAppUri -Url 'https://open.spotify.com/intl-de/album/1A2b3C') -eq 'spotify:album:1A2b3C') 'Localized link was not converted.'
        Assert-Throws { Get-SpotifyAppUri -Url 'https://example.test/playlist/abc' } '*open.spotify.com*'
        $script:spotifyInstalled = $true
        function Test-SpotifyAppInstalled { return $script:spotifyInstalled }
        function Get-AppExecutable { param($Name); return "C:\Mock Apps\$Name" }
        try {
            $config.Apps.Music = 'SpotifyApp'
            $result = Open-WorkdayMusic
            Assert ($result.Status -eq 'Ready' -and $script:launches[-1] -eq 'spotify:playlist:0W4Y0neZ8rOss8fPzGr317') 'Spotify app did not open the playlist.'
            Assert ((Get-WorkdayAppLabel -Role Music) -eq 'Spotify desktop app') 'Spotify label was wrong.'
            $script:spotifyInstalled = $false
            Assert-Throws { Open-WorkdayMusic } '*Spotify desktop app is not installed*'
            $config.Apps.Music = 'FirefoxWeb'
            $null = Open-WorkdayMusic
            Assert ($script:launches[-1] -like 'C:\Mock Apps\firefox.exe -new-tab "https://open.spotify.com/*') 'Firefox web player was not used.'
            $config.Apps.Music = 'None'
            Assert ((Open-WorkdayMusic).Status -eq 'Skipped') 'Music None still launched an app.'
        } finally { $config.Apps.Music = 'FirefoxWeb' }
    }

    & {
        # Outlook: classic is preferred; otherwise new Outlook is started; neither is an error.
        function Test-AppRunning { return $false }
        function Get-AppExecutable { throw 'OUTLOOK.EXE was not found' }
        function Get-WorkdayStartAppId { param($Pattern); if ($Pattern -like 'Microsoft.OutlookForWindows*') { return $script:olkId } }
        function Invoke-WorkdayStartApp { param($AppId); $script:outlookLaunch = $AppId }
        $script:olkId = 'Microsoft.OutlookForWindows_test!Microsoft.OutlookforWindows'
        $result = Start-WorkdayOutlook
        Assert ($script:outlookLaunch -eq $script:olkId) 'New Outlook was not started.'
        Assert ($result.Message -like '*New Outlook*meetings and mail selection are unavailable*') 'Missing classic Outlook was not explained.'
        $script:olkId = $null
        Assert-Throws { Start-WorkdayOutlook } '*Neither classic Outlook*nor new Outlook*'
    }

    & {
        # This PC's local-settings.json sits between the base config and a -ConfigPath profile.
        $local = $env:EVERYDAY_BUTTON_LOCAL_SETTINGS
        $profilePath = Join-Path $fixture.Root 'assistant-profile.psd1'
        try {
            Initialize-WorkdayConfiguration
            Assert ((Get-WorkdayConfiguration).Apps.Assistant -eq 'Copilot' -and -not (Get-WorkdayConfiguration).Runtime.LocalSettingsPath) 'Missing local settings changed the defaults.'
            [IO.File]::WriteAllText($local, '{ "Apps": { "Assistant": "Claude", "Music": "SpotifyApp", "DockerTimeoutSeconds": 90 } }')
            Initialize-WorkdayConfiguration
            $config = Get-WorkdayConfiguration
            Assert ($config.Apps.Assistant -eq 'Claude' -and $config.Apps.Music -eq 'SpotifyApp') 'Local settings were not applied.'
            Assert ($config.Apps.DockerTimeoutSeconds -is [int] -and $config.Apps.DockerTimeoutSeconds -eq 90) 'JSON numbers were not read as integers.'
            Assert ($config.Runtime.LocalSettingsPath -eq $local) 'The applied local settings file was not recorded.'
            [IO.File]::WriteAllText($profilePath, "@{ Name = 'assistant-test'; Apps = @{ Assistant = 'None' } }")
            Initialize-WorkdayConfiguration -Path $profilePath
            $config = Get-WorkdayConfiguration
            Assert ($config.Apps.Assistant -eq 'None' -and $config.Apps.Music -eq 'SpotifyApp') 'A profile did not win over local settings.'
            [IO.File]::WriteAllText($local, '{ "Apps": { "Assistant": "Claude", }')
            Assert-Throws { Initialize-WorkdayConfiguration } '*not valid JSON*'
            [IO.File]::WriteAllText($local, '{ "Apps": { "Asistant": "Claude" } }')
            Assert-Throws { Initialize-WorkdayConfiguration } '*Unknown configuration setting: Apps.Asistant*local-settings.json*'
            [IO.File]::WriteAllText($local, '{ "Apps": { "Music": "Spotify" } }')
            Assert-Throws { Initialize-WorkdayConfiguration } '*Apps.Music must be FirefoxWeb, SpotifyApp, or None*'
            [IO.File]::WriteAllText($local, '{ "Name": "other" }')
            Assert-Throws { Initialize-WorkdayConfiguration } '*must not set Name*'
            [IO.File]::WriteAllText($local, '[1, 2]')
            Assert-Throws { Initialize-WorkdayConfiguration } '*one JSON object*'
        } finally {
            if ([IO.File]::Exists($local)) { [IO.File]::Delete($local) }
            Initialize-WorkdayConfiguration
        }
    }
} finally { Remove-WorkdayTestFixture -Fixture $fixture }

Write-Host 'All isolated tests passed.' -ForegroundColor Green
