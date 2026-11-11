function Read-EndSessionWindows {
    Initialize-DesktopInterop
    [EverydayButton.Desktop]::GetWindows()
}

function Test-EndSessionShellWindow {
    param($Window)
    return [EverydayButton.Desktop]::IsShellWindow($Window.Handle)
}

function Get-EndSessionProtection {
    param([string]$ProcessName, [string]$Title)

    if ($ProcessName -in @('Docker Desktop', 'com.docker.backend', 'ollama', 'ollama app', 'ollama_llama_server')) {
        return 'Use the separate background-service stop controls.'
    }
    if ($ProcessName -in @('powershell', 'pwsh') -and $Title -in @(
            'Everyday Button - One-hour timer', 'Everyday Button - Focus timer', 'Everyday Button - Performance dashboard'
        )) { return $null }
    if ($ProcessName -in @(
            'WindowsTerminal', 'WindowsTerminalPreview', 'conhost', 'OpenConsole',
            'powershell', 'pwsh', 'cmd', 'wsl', 'bash', 'mintty'
        )) { return 'Review terminal jobs and sessions manually.' }
    if ($ProcessName -in @(
            'SystemSettings', 'SecHealthUI', 'SecurityHealthSystray', 'OneDrive', 'ApplicationFrameHost',
            'ShellExperienceHost', 'StartMenuExperienceHost', 'SearchHost', 'SearchApp',
            'TextInputHost', 'LockApp', 'sihost', 'dwm', 'winlogon', 'csrss',
            'lsass', 'services', 'smss', 'msiexec', 'setup', 'setup64', 'installer',
            'update', 'winget', 'TiWorker', 'TrustedInstaller'
        )) { return 'System, security, sync, or installer window: review manually.' }
    return $null
}

function Get-EndSessionWindows {
    $sessionId = (Get-Process -Id $PID -ErrorAction Stop).SessionId
    foreach ($window in @(Read-EndSessionWindows)) {
        if ($window.ProcessId -eq $PID -or (Test-EndSessionShellWindow -Window $window)) { continue }
        $process = Get-Process -Id $window.ProcessId -ErrorAction SilentlyContinue
        if (-not $process -or $process.SessionId -ne $sessionId) { continue }
        $protection = Get-EndSessionProtection -ProcessName $process.ProcessName -Title $window.Title
        [pscustomobject]@{
            Handle      = $window.Handle
            ProcessId   = $window.ProcessId
            Application = $process.ProcessName
            Title       = $window.Title
            Protection  = $protection
        }
    }
}

function Test-EndSessionWindowOpen {
    param($Target)
    return [EverydayButton.Desktop]::IsVisibleWindowForProcess($Target.Handle, $Target.ProcessId)
}

function Request-EndSessionWindowClose {
    param($Target)
    if ($Target.PSObject.Properties['TerminalApproved'] -and $Target.TerminalApproved) {
        Request-EndSessionTerminalClose -Target $Target
        return
    }
    if ($Target.Protection) { throw 'Protected windows must be reviewed manually.' }
    [EverydayButton.Desktop]::RequestWindowClose($Target.Handle, $Target.ProcessId)
}

function Get-EndSessionHostProtection {
    Initialize-DesktopInterop
    $ids = [Collections.Generic.HashSet[int]]::new()
    $next = $PID
    while ($next -gt 0 -and $ids.Add($next)) {
        $process = Get-CimInstance Win32_Process -Filter "ProcessId=$next" -ErrorAction Stop
        if (-not $process) { break }
        $next = [int]$process.ParentProcessId
    }
    return [pscustomobject]@{ ProcessIds = $ids; Handles = @([EverydayButton.Desktop]::GetConsoleWindows()) }
}

function Get-EndSessionTerminalTargets {
    $protection = Get-EndSessionHostProtection
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    foreach ($window in @(Get-EndSessionWindows)) {
        if ($window.Application -notin @('WindowsTerminal', 'WindowsTerminalPreview', 'conhost', 'OpenConsole', 'cmd', 'powershell', 'pwsh', 'wsl', 'bash', 'mintty')) { continue }
        if ($window.Protection -ne 'Review terminal jobs and sessions manually.') { continue }
        if ($protection.ProcessIds.Contains([int]$window.ProcessId) -or $window.Handle -in $protection.Handles) { continue }
        if ((Get-EndSessionProcessOwnerSid -Id $window.ProcessId) -ne $sid) { continue }
        [pscustomobject]@{
            Handle = $window.Handle; ProcessId = $window.ProcessId; Application = $window.Application
            Title = $window.Title; Protection = $null; TerminalApproved = $true
        }
    }
}

function Request-EndSessionTerminalClose {
    param($Target)
    $current = @(Get-EndSessionTerminalTargets | Where-Object { $_.Handle -eq $Target.Handle -and $_.ProcessId -eq $Target.ProcessId })
    if (-not $current.Count) { throw 'Terminal changed, is not owned by you, or hosts this procedure. It was not closed.' }
    [EverydayButton.Desktop]::RequestWindowClose($Target.Handle, $Target.ProcessId)
}

function New-EndSessionCloseQueue {
    param([object[]]$Targets)
    $pending = [Collections.Generic.Queue[object]]::new()
    foreach ($target in $Targets) {
        if ($target.Protection) { throw 'Protected windows cannot be queued for closure.' }
        $pending.Enqueue($target)
    }
    return [pscustomobject]@{
        Pending = $pending
        Active  = $null
        Results = [Collections.Generic.List[object]]::new()
        Done    = $false
        Status  = 'Ready to send close requests.'
    }
}

function Step-EndSessionCloseQueue {
    param($Queue)
    if ($Queue.Done) { return }
    if ($Queue.Active) {
        if (Test-EndSessionWindowOpen -Target $Queue.Active) {
            $Queue.Status = "Waiting for $($Queue.Active.Application). Respond to its save prompts, or choose Keep open / next."
            return
        }
        $Queue.Results.Add([pscustomobject]@{ Target = $Queue.Active; Status = 'Window closed or hidden; background process may remain' })
        $Queue.Active = $null
    }
    if ($Queue.Pending.Count -eq 0) {
        $Queue.Done = $true
        $Queue.Status = 'Close queue finished. Refresh the list and review anything left open.'
        return
    }
    $target = $Queue.Pending.Dequeue()
    try {
        if (-not (Test-EndSessionWindowOpen -Target $target)) {
            $Queue.Results.Add([pscustomobject]@{ Target = $target; Status = 'Already closed' })
            return
        }
        Request-EndSessionWindowClose -Target $target
        $Queue.Active = $target
        $Queue.Status = "Close requested: $($target.Application). Complete any save prompts in that app."
    } catch {
        $Queue.Results.Add([pscustomobject]@{ Target = $target; Status = "ERROR: $($_.Exception.Message)" })
        $Queue.Status = "Could not request closure of $($target.Application). Review it manually."
    }
}

function Skip-EndSessionActiveWindow {
    param($Queue)
    if ($Queue.Active) {
        $Queue.Results.Add([pscustomobject]@{ Target = $Queue.Active; Status = 'Left open for manual review' })
        $Queue.Active = $null
    }
}

function Open-EndSessionTasks {
    $path = Get-DailyTaskPath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Today's task file does not exist: $path. No new file was created."
    }
    Open-DailyTaskFile -Path $path
}

function Get-EndSessionBackgroundProcesses {
    param([string[]]$Names)
    $sessionId = (Get-Process -Id $PID -ErrorAction Stop).SessionId
    Get-Process -Name $Names -ErrorAction SilentlyContinue |
        Where-Object { $_.SessionId -eq $sessionId }
}

function Stop-EndSessionDocker {
    param([bool]$Confirmed = $false, [int]$TimeoutSeconds = 120)
    if (-not $Confirmed) { throw 'Stopping Docker requires explicit confirmation.' }
    $docker = Get-Command docker -ErrorAction Stop
    & $docker.Source desktop stop --timeout $TimeoutSeconds | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "Docker Desktop stop failed (exit code $LASTEXITCODE). No forced stop was attempted."
    }
    return 'Docker Desktop stop command completed. Refresh the checklist to inspect remaining processes.'
}

function Stop-EndSessionOllama {
    param([bool]$Confirmed = $false, [int]$TimeoutSeconds = 15)
    if (-not $Confirmed) { throw 'Stopping Ollama requires explicit confirmation.' }
    $names = @('ollama app', 'ollama', 'ollama_llama_server')
    $ownerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $attempted = [Collections.Generic.HashSet[int]]::new()
    $seen = $false
    $clock = [Diagnostics.Stopwatch]::StartNew()
    # Termination is asynchronous and the server can start a model runner after the first snapshot,
    # so keep stopping newly seen verified processes until all have exited or the timeout passes.
    while ($true) {
        $processes = @(Get-EndSessionBackgroundProcesses -Names $names | Sort-Object @{
                Expression = { if ($_.ProcessName -eq 'ollama app') { 0 } else { 1 } }
            })
        if ($processes.Count -eq 0) { break }
        $seen = $true
        if ($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            throw "Ollama processes are still running or restarted after $TimeoutSeconds seconds. Refresh and review them."
        }
        foreach ($process in $processes) {
            if ($attempted.Contains([int]$process.Id)) { continue }
            $current = Get-Process -Id $process.Id -ErrorAction SilentlyContinue
            if (-not $current) { continue }
            if ($current.ProcessName -ne $process.ProcessName -or $current.SessionId -ne $process.SessionId) {
                throw 'An Ollama process changed while preparing to stop it. Refresh and retry.'
            }
            $processOwnerSid = Get-EndSessionProcessOwnerSid -Id $current.Id
            if ($null -eq $processOwnerSid) { continue }
            if ($processOwnerSid -ne $ownerSid) {
                throw 'An Ollama process belongs to another account. It was not stopped.'
            }
            [void]$attempted.Add([int]$current.Id)
            try { Stop-Process -Id $current.Id -ErrorAction Stop }
            catch { if (Get-Process -Id $current.Id -ErrorAction SilentlyContinue) { throw } }
        }
        Start-Sleep -Milliseconds 250
    }
    if ($attempted.Count -eq 0) {
        if ($seen) { return 'Ollama processes had already exited; none needed to be stopped.' }
        return 'No local Ollama processes were found in this Windows session.'
    }
    return 'Local Ollama processes were stopped; loaded models and active requests were interrupted.'
}

function Stop-EndSessionTrayApps {
    param([bool]$Confirmed = $false, [string[]]$Names, [int]$TimeoutSeconds = 10)
    if (-not $Confirmed) { throw 'Quitting tray applications requires explicit confirmation.' }
    $processes = @(Get-EndSessionBackgroundProcesses -Names $Names)
    if ($processes.Count -eq 0) { return "No tray applications ($($Names -join ', ')) are running in this Windows session." }
    $ownerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $stopped = [Collections.Generic.List[string]]::new()
    foreach ($process in $processes) {
        $current = Get-Process -Id $process.Id -ErrorAction SilentlyContinue
        if (-not $current) { continue }
        if ($current.ProcessName -ne $process.ProcessName -or $current.SessionId -ne $process.SessionId) {
            throw 'A tray application changed while preparing to quit it. Refresh and retry.'
        }
        $processOwnerSid = Get-EndSessionProcessOwnerSid -Id $current.Id
        if ($null -eq $processOwnerSid) { continue }
        if ($processOwnerSid -ne $ownerSid) {
            throw "$($current.ProcessName) belongs to another account. It was not stopped."
        }
        # Tray apps such as Teams only hide their window on close; ending the process is their Quit equivalent.
        Stop-Process -Id $current.Id -ErrorAction Stop
        $stopped.Add($current.ProcessName)
    }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (@(Get-EndSessionBackgroundProcesses -Names $Names).Count -gt 0 -and $clock.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        Start-Sleep -Milliseconds 250
    }
    if (@(Get-EndSessionBackgroundProcesses -Names $Names).Count -gt 0) {
        throw 'Some tray application processes are still running or restarted. Quit them from the notification area.'
    }
    if ($stopped.Count -eq 0) { return 'Tray applications have already exited; no processes needed to be stopped.' }
    return "Quit tray applications: $(($stopped | Sort-Object -Unique) -join ', ')."
}

function Get-EndSessionCopilotAppProcesses {
    $root = Join-Path $env:LOCALAPPDATA 'Programs\GitHub Copilot\'
    $sessionId = (Get-Process -Id $PID -ErrorAction Stop).SessionId
    $all = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='github.exe' OR Name='copilot-runtime.exe'" `
            -OperationTimeoutSec 5 -ErrorAction Stop | Where-Object { $_.SessionId -eq $sessionId })
    # 'github' is a generic process name, so only the installed desktop app path is trusted.
    $apps = @($all | Where-Object {
            $_.Name -eq 'github.exe' -and $_.ExecutablePath -and $_.ExecutablePath.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)
        })
    $ids = @($apps | ForEach-Object { [int]$_.ProcessId })
    $runtimes = @($all | Where-Object { $_.Name -eq 'copilot-runtime.exe' -and [int]$_.ParentProcessId -in $ids })
    return @($apps) + @($runtimes)
}

function Stop-EndSessionCopilotApp {
    param([bool]$Confirmed = $false)
    if (-not $Confirmed) { throw 'Quitting the Copilot desktop app requires explicit confirmation.' }
    $processes = @(Get-EndSessionCopilotAppProcesses)
    if ($processes.Count -eq 0) { return 'Copilot desktop app is not running in this Windows session.' }
    $ancestors = [Collections.Generic.HashSet[int]]::new()
    $next = $PID
    while ($next -gt 0 -and $ancestors.Add($next)) {
        $parent = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId=$next" -OperationTimeoutSec 5 -ErrorAction Stop
        if (-not $parent) { break }
        $next = [int]$parent.ParentProcessId
    }
    if (@($processes | Where-Object { $ancestors.Contains([int]$_.ProcessId) }).Count) {
        throw 'The Copilot desktop app hosts this procedure, so it was not quit. Quit it from its tray icon after this window closes.'
    }
    $ownerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $requested = 0
    foreach ($process in $processes) {
        $processOwnerSid = Get-EndSessionProcessOwnerSid -Id $process.ProcessId
        if ($null -eq $processOwnerSid) { continue }
        if ($processOwnerSid -ne $ownerSid) { throw 'A Copilot desktop process belongs to another account. It was not stopped.' }
        # Closing the window only hides the app in the notification area; ending it is the tray Quit equivalent.
        try { Stop-Process -Id $process.ProcessId -ErrorAction Stop; $requested++ }
        catch { if (Get-Process -Id $process.ProcessId -ErrorAction SilentlyContinue) { throw } }
    }
    if ($requested -eq 0) { return 'Copilot desktop app had already exited.' }
    return 'Copilot desktop app quit requested (window and tray); not waiting for it to exit.'
}

function Invoke-EndSessionTrayQuit {
    param([bool]$Confirmed = $false, [string[]]$Names, [bool]$QuitCopilot = $false)
    if (-not $Confirmed) { throw 'Quitting tray applications requires explicit confirmation.' }
    $messages = [Collections.Generic.List[string]]::new()
    $errors = [Collections.Generic.List[string]]::new()
    # Copilot is not waited for, so request it first; one failure must not prevent the other quit.
    if ($QuitCopilot) {
        try { $messages.Add((Stop-EndSessionCopilotApp -Confirmed $true)) } catch { $errors.Add("Copilot: $($_.Exception.Message)") }
    }
    if (@($Names).Count) {
        try { $messages.Add((Stop-EndSessionTrayApps -Confirmed $true -Names $Names)) } catch { $errors.Add($_.Exception.Message) }
    }
    if ($errors.Count) { throw ((@($messages) + @($errors)) -join ' ') }
    return ($messages -join ' ')
}

function Get-EndSessionProcessOwnerSid {
    param([int]$Id)
    $process = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId=$Id" -OperationTimeoutSec 5 -ErrorAction Stop
    if (-not $process) { return $null }
    try {
        $owner = Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid -OperationTimeoutSec 5 -ErrorAction Stop
    } catch [Microsoft.Management.Infrastructure.CimException] {
        # Quitting an app can also exit other processes in the original snapshot.
        if ($_.Exception.NativeErrorCode -eq [Microsoft.Management.Infrastructure.NativeErrorCode]::NotFound -and
            -not (Get-CimInstance -ClassName Win32_Process -Filter "ProcessId=$Id" -OperationTimeoutSec 5 -ErrorAction Stop)) {
            return $null
        }
        throw
    }
    if ($owner.ReturnValue -ne 0) { throw 'Could not verify process ownership; no administrator approval will be requested.' }
    return $owner.Sid
}

function Invoke-EndSessionShutdown {
    param([bool]$Reviewed = $false, [bool]$Confirmed = $false)
    if (-not $Reviewed -or -not $Confirmed) {
        throw 'Shutdown requires both a completed manual review and explicit confirmation.'
    }
    $remaining = @(Get-EndSessionWindows | Where-Object { -not $_.Protection })
    if ($remaining.Count -gt 0) {
        throw "$($remaining.Count) application window(s) remain open. Close or review them before shutdown."
    }
    # A nonzero /t implies forced application closure on Windows; use zero and never /f.
    $process = Start-Process -FilePath "$env:SystemRoot\System32\shutdown.exe" `
        -ArgumentList '/s /t 0' -NoNewWindow -Wait -PassThru
    if ($process.ExitCode -ne 0) {
        throw "Windows rejected the shutdown request (exit code $($process.ExitCode))."
    }
}
