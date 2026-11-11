$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\End-Session.ps1"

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

Assert ([bool](Get-EndSessionProtection -ProcessName WindowsTerminal -Title 'Terminal')) 'Terminal was not protected.'
Assert ([bool](Get-EndSessionProtection -ProcessName setup -Title 'Installer')) 'Installer was not protected.'
Assert ([bool](Get-EndSessionProtection -ProcessName 'Docker Desktop' -Title 'Docker')) 'Docker did not require a separate stop action.'
Assert (-not (Get-EndSessionProtection -ProcessName powershell -Title 'Everyday Button - One-hour timer')) 'Project timer was excluded from normal closure.'
Assert (-not (Get-EndSessionProtection -ProcessName 'notepad++' -Title 'Tasks')) 'Editor was incorrectly protected.'

& {
    function Read-EndSessionWindows {
        @(
            @{ Handle = 1; ProcessId = 100; Title = 'Tasks' }
            @{ Handle = 2; ProcessId = 101; Title = 'Terminal' }
            @{ Handle = 3; ProcessId = 102; Title = 'Another session' }
            @{ Handle = 4; ProcessId = 103; Title = 'Program Manager' }
            @{ Handle = 5; ProcessId = $PID; Title = 'End session' }
        )
    }
    function Test-EndSessionShellWindow { param($Window); return ($Window.Handle -eq 4) }
    function Get-Process {
        param($Id)
        if ($Id -eq $PID) { return @{ SessionId = 1 } }
        switch ($Id) {
            100 { return @{ ProcessName = 'notepad++'; SessionId = 1 } }
            101 { return @{ ProcessName = 'WindowsTerminal'; SessionId = 1 } }
            102 { return @{ ProcessName = 'notepad++'; SessionId = 2 } }
        }
    }
    $windows = @(Get-EndSessionWindows)
    Assert ($windows.Count -eq 2) 'Own window, shell, or another user session was included.'
    Assert (-not $windows[0].Protection -and [bool]$windows[1].Protection) 'Normal and protected windows were not distinguished.'
}

& {
    $script:closeCalls = [Collections.Generic.List[int]]::new()
    $script:open = @{ 1 = $true; 2 = $true }
    $targets = @(
        [pscustomobject]@{ Handle = 1; ProcessId = 100; Application = 'editor'; Protection = $null }
        [pscustomobject]@{ Handle = 2; ProcessId = 101; Application = 'browser'; Protection = $null }
    )
    function Test-EndSessionWindowOpen { param($Target); return $script:open[[int]$Target.Handle] }
    function Request-EndSessionWindowClose { param($Target); $script:closeCalls.Add($Target.Handle) }
    $queue = New-EndSessionCloseQueue -Targets $targets
    Assert ($script:closeCalls.Count -eq 0) 'Creating a queue closed apps before confirmation.'
    Step-EndSessionCloseQueue -Queue $queue
    Step-EndSessionCloseQueue -Queue $queue
    Assert (($script:closeCalls -join ',') -eq '1') 'Close queue did not wait for the first app save prompt.'
    Skip-EndSessionActiveWindow -Queue $queue
    Step-EndSessionCloseQueue -Queue $queue
    Assert (($script:closeCalls -join ',') -eq '1,2') 'Keep-open did not advance to the next app.'
    $script:open[2] = $false
    Step-EndSessionCloseQueue -Queue $queue
    Assert $queue.Done 'Queue did not finish after the final window closed.'
    Assert ($queue.Results[0].Status -like 'Left open*') 'Skipping an app was incorrectly reported as closed.'
    Assert-Throws { New-EndSessionCloseQueue -Targets @(@{ Protection = 'Protected' }) } '*Protected*'
}

& {
    function Get-DailyTaskPath { return 'C:\Missing\20261110 - day tasks.txt' }
    function Test-Path { return $false }
    function Open-DailyTaskFile { throw 'Missing task files must not be opened or created.' }
    Assert-Throws { Open-EndSessionTasks } '*No new file was created*'
    function Test-Path { return $true }
    function Open-DailyTaskFile { param($Path); $script:reviewPath = $Path }
    Open-EndSessionTasks
    Assert ($script:reviewPath -eq 'C:\Missing\20261110 - day tasks.txt') 'Task review did not use the daily task path.'
}

& {
    function Get-Command { throw 'No background command may run without confirmation.' }
    function Get-EndSessionBackgroundProcesses { throw 'No background process may stop without confirmation.' }
    Assert-Throws { Stop-EndSessionDocker } '*explicit confirmation*'
    Assert-Throws { Stop-EndSessionOllama } '*explicit confirmation*'
}

& {
    function Get-Command { return @{ Source = 'Invoke-TestDockerStop' } }
    function Invoke-TestDockerStop {
        $script:dockerArguments = $args -join ' '
        $global:LASTEXITCODE = 0
    }
    $null = Stop-EndSessionDocker -Confirmed $true
    Assert ($script:dockerArguments -eq 'desktop stop --timeout 120') 'Docker stop was forced or targeted the wrong command.'
    function Invoke-TestDockerStop { $global:LASTEXITCODE = 7 }
    Assert-Throws { Stop-EndSessionDocker -Confirmed $true } '*exit code 7*'
}

& {
    $child = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -ArgumentList '-NoProfile -Command Start-Sleep -Seconds 3' -WindowStyle Hidden -PassThru
    try {
        $instance = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId=$($child.Id)" -ErrorAction Stop
        Assert ($null -ne $instance) 'The ownership race fixture exited before its CIM snapshot.'
        Assert ($child.WaitForExit(30000)) 'The ownership race fixture did not exit.'
        $script:ownerNotFound = $null
        try { $null = Invoke-CimMethod -InputObject $instance -MethodName GetOwnerSid -ErrorAction Stop }
        catch [Microsoft.Management.Infrastructure.CimException] { $script:ownerNotFound = $_.Exception }
        Assert ($null -ne $script:ownerNotFound) 'The exited process did not reproduce the CIM ownership error.'
        Assert ($script:ownerNotFound.NativeErrorCode -eq [Microsoft.Management.Infrastructure.NativeErrorCode]::NotFound) 'Unexpected CIM ownership error.'
    }
    finally { $child.Dispose() }

    $script:cimQueries = 0
    function Get-CimInstance {
        $script:cimQueries++
        if ($script:cimQueries -eq 1) { return $instance }
    }
    function Invoke-CimMethod { throw $script:ownerNotFound }
    Assert ($null -eq (Get-EndSessionProcessOwnerSid -Id $instance.ProcessId)) 'A process exiting during ownership verification was not treated as already closed.'
    Assert ($script:cimQueries -eq 2) 'CIM NotFound was ignored without verifying that the process exited.'

    function Get-CimInstance { return $null }
    function Invoke-CimMethod { throw 'Ownership must not be queried for an absent process.' }
    Assert ($null -eq (Get-EndSessionProcessOwnerSid -Id $instance.ProcessId)) 'A process exiting before its CIM lookup was not treated as already closed.'

    function Get-CimInstance { return $instance }
    function Invoke-CimMethod { throw $script:ownerNotFound }
    $caught = $false
    try { $null = Get-EndSessionProcessOwnerSid -Id $instance.ProcessId }
    catch [Microsoft.Management.Infrastructure.CimException] {
        $caught = $true
        Assert ($_.Exception.NativeErrorCode -eq [Microsoft.Management.Infrastructure.NativeErrorCode]::NotFound) 'The original CIM error was not preserved.'
    }
    Assert $caught 'CIM NotFound was hidden while the process was still present.'

    function Invoke-CimMethod { throw 'Simulated access denied' }
    Assert-Throws { Get-EndSessionProcessOwnerSid -Id $instance.ProcessId } '*Simulated access denied*'
    function Invoke-CimMethod { return @{ ReturnValue = 2; Sid = $null } }
    Assert-Throws { Get-EndSessionProcessOwnerSid -Id $instance.ProcessId } '*Could not verify process ownership*'
    function Invoke-CimMethod { return @{ ReturnValue = 0; Sid = 'verified-owner' } }
    Assert ((Get-EndSessionProcessOwnerSid -Id $instance.ProcessId) -eq 'verified-owner') 'Verified process ownership was not returned.'
}

& {
    $script:stopped = [Collections.Generic.List[int]]::new()
    $script:liveProcesses = @{
        123 = @{ Id = 123; ProcessName = 'ollama'; SessionId = 1 }
        122 = @{ Id = 122; ProcessName = 'ollama app'; SessionId = 1 }
    }
    function Get-EndSessionBackgroundProcesses {
        return @($script:liveProcesses.Values)
    }
    function Get-Process { param($Id); return $script:liveProcesses[$Id] }
    function Get-EndSessionProcessOwnerSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    function Stop-Process { param($Id); $script:stopped.Add($Id); $script:liveProcesses.Remove($Id) }
    $null = Stop-EndSessionOllama -Confirmed $true
    Assert (($script:stopped -join ',') -eq '122,123') 'Ollama controller was not stopped before its server, using verified process IDs.'
    $script:liveProcesses[124] = @{ Id = 124; ProcessName = 'ollama'; SessionId = 1 }
    function Get-EndSessionProcessOwnerSid { param($Id); $script:liveProcesses.Remove($Id); return $null }
    $null = Stop-EndSessionOllama -Confirmed $true
    Assert ($script:stopped.Count -eq 2) 'An Ollama process exiting during ownership verification was stopped.'
    $script:liveProcesses[123] = @{ Id = 123; ProcessName = 'ollama'; SessionId = 1 }
    function Get-EndSessionProcessOwnerSid { return 'another-user' }
    Assert-Throws { Stop-EndSessionOllama -Confirmed $true } '*another account*'
    Assert ($script:stopped.Count -eq 2) 'Another account process was stopped.'
    function Get-EndSessionProcessOwnerSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    function Start-Sleep {}
    $script:exitAfterPolls = 0
    $script:pending = [Collections.Generic.List[int]]::new()
    function Get-EndSessionBackgroundProcesses {
        # Stopped processes stay visible for a few polls, as TerminateProcess is asynchronous.
        if ($script:pending.Count -and --$script:exitAfterPolls -le 0) {
            foreach ($id in $script:pending) { $script:liveProcesses.Remove($id) }
            $script:pending.Clear()
        }
        return @($script:liveProcesses.Values)
    }
    function Stop-Process {
        param($Id)
        $script:stopped.Add($Id); $script:pending.Add($Id)
        # The server starts a model runner after the first stop snapshot.
        if ($Id -eq 123 -and -not $script:runnerStarted) {
            $script:runnerStarted = $true
            $script:liveProcesses[125] = @{ Id = 125; ProcessName = 'ollama_llama_server'; SessionId = 1 }
        }
    }
    $script:liveProcesses[123] = @{ Id = 123; ProcessName = 'ollama'; SessionId = 1 }
    $script:stopped.Clear(); $script:exitAfterPolls = 3; $script:runnerStarted = $false
    Assert ((Stop-EndSessionOllama -Confirmed $true) -like '*were stopped*') 'Slowly exiting Ollama processes were reported as still running.'
    Assert (($script:stopped -join ',') -eq '123,125' -and -not $script:liveProcesses.Count) 'A runner started during the stop was not stopped exactly once.'
    function Stop-Process {}
    $script:liveProcesses[123] = @{ Id = 123; ProcessName = 'ollama'; SessionId = 1 }
    Assert-Throws { Stop-EndSessionOllama -Confirmed $true -TimeoutSeconds 0 } '*still running or restarted*'
}

& {
    Assert-Throws { Stop-EndSessionTrayApps -Names @('ms-teams') } '*explicit confirmation*'
    $script:stopped = [Collections.Generic.List[int]]::new()
    $script:liveProcesses = @{ 300 = @{ Id = 300; ProcessName = 'ms-teams'; SessionId = 1 } }
    function Get-EndSessionBackgroundProcesses { param($Names); Assert ($Names -contains 'ms-teams') 'Configured tray names were not used.'; return @($script:liveProcesses.Values) }
    function Get-Process { param($Id); return $script:liveProcesses[$Id] }
    function Get-EndSessionProcessOwnerSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    function Stop-Process { param($Id); $script:stopped.Add($Id); $script:liveProcesses.Remove($Id) }
    Assert ((Stop-EndSessionTrayApps -Confirmed $true -Names @('ms-teams')) -like '*ms-teams*') 'Teams was not reported as quit.'
    Assert (($script:stopped -join ',') -eq '300') 'The verified Teams process was not stopped.'
    Assert ((Stop-EndSessionTrayApps -Confirmed $true -Names @('ms-teams')) -like 'No tray applications*') 'Missing tray apps were not reported.'
    $script:liveProcesses[302] = @{ Id = 302; ProcessName = 'ms-teams'; SessionId = 1 }
    function Get-EndSessionProcessOwnerSid { param($Id); $script:liveProcesses.Remove($Id); return $null }
    Assert ((Stop-EndSessionTrayApps -Confirmed $true -Names @('ms-teams')) -like '*already exited*') 'A tray process exiting during ownership verification was not reported as already closed.'
    Assert ($script:stopped.Count -eq 1) 'A tray process was stopped without verified ownership.'
    $script:liveProcesses[303] = @{ Id = 303; ProcessName = 'ms-teams'; SessionId = 1 }
    function Get-EndSessionProcessOwnerSid { return $null }
    Assert-Throws { Stop-EndSessionTrayApps -Confirmed $true -Names @('ms-teams') -TimeoutSeconds 0 } '*still running*'
    $script:liveProcesses.Remove(303)
    $script:liveProcesses[301] = @{ Id = 301; ProcessName = 'ms-teams'; SessionId = 1 }
    function Get-EndSessionProcessOwnerSid { return 'another-user' }
    Assert-Throws { Stop-EndSessionTrayApps -Confirmed $true -Names @('ms-teams') } '*another account*'
    Assert ($script:stopped.Count -eq 1) 'Another account tray process was stopped.'
    function Get-EndSessionProcessOwnerSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    function Stop-Process {}
    Assert-Throws { Stop-EndSessionTrayApps -Confirmed $true -Names @('ms-teams') -TimeoutSeconds 1 } '*still running*'
}

& {
    # Only mocked processes are used: the real Copilot desktop app may host the session running these checks.
    $sessionId = (Get-Process -Id $PID).SessionId
    $root = Join-Path $env:LOCALAPPDATA 'Programs\GitHub Copilot'
    function Get-CimInstance {
        param($ClassName, $Filter)
        if ($Filter -like 'ProcessId=*') { return [pscustomobject]@{ ProcessId = 1; ParentProcessId = 0 } }
        @(
            [pscustomobject]@{ ProcessId = 500; ParentProcessId = 1; Name = 'github.exe'; SessionId = $sessionId; ExecutablePath = "$root\github.exe" }
            [pscustomobject]@{ ProcessId = 501; ParentProcessId = 500; Name = 'copilot-runtime.exe'; SessionId = $sessionId; ExecutablePath = 'C:\sdk\copilot-runtime.exe' }
            [pscustomobject]@{ ProcessId = 502; ParentProcessId = 1; Name = 'github.exe'; SessionId = $sessionId; ExecutablePath = 'C:\Tools\github.exe' }
            [pscustomobject]@{ ProcessId = 503; ParentProcessId = 502; Name = 'copilot-runtime.exe'; SessionId = $sessionId; ExecutablePath = 'C:\sdk\copilot-runtime.exe' }
            [pscustomobject]@{ ProcessId = 504; ParentProcessId = 1; Name = 'github.exe'; SessionId = $sessionId + 1; ExecutablePath = "$root\github.exe" }
        )
    }
    Assert ((@(Get-EndSessionCopilotAppProcesses).ProcessId -join ',') -eq '500,501') 'Copilot app detection was not limited to the installed app, its runtimes and this session.'

    Assert-Throws { Stop-EndSessionCopilotApp } '*explicit confirmation*'
    $script:stopped = [Collections.Generic.List[int]]::new()
    function Get-EndSessionCopilotAppProcesses { @([pscustomobject]@{ ProcessId = 500 }, [pscustomobject]@{ ProcessId = 501 }) }
    function Get-EndSessionProcessOwnerSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    function Stop-Process { param($Id); $script:stopped.Add($Id) }
    function Start-Sleep { throw 'Quitting Copilot must not wait for it to exit.' }
    Assert ((Stop-EndSessionCopilotApp -Confirmed $true) -like '*not waiting*') 'Copilot quit was not reported as requested.'
    Assert (($script:stopped -join ',') -eq '500,501') 'The verified Copilot app and its runtimes were not stopped.'

    function Get-EndSessionProcessOwnerSid { return 'another-user' }
    Assert-Throws { Stop-EndSessionCopilotApp -Confirmed $true } '*another account*'
    function Get-EndSessionProcessOwnerSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    function Get-CimInstance { param($ClassName, $Filter); return [pscustomobject]@{ ProcessId = 500; ParentProcessId = 500 } }
    $script:stopped.Clear()
    Assert-Throws { Stop-EndSessionCopilotApp -Confirmed $true } '*hosts this procedure*'
    Assert ($script:stopped.Count -eq 0) 'A Copilot app hosting this procedure was stopped.'
    function Get-EndSessionCopilotAppProcesses { @() }
    Assert ((Stop-EndSessionCopilotApp -Confirmed $true) -like '*not running*') 'A missing Copilot app was not reported.'

    Assert-Throws { Invoke-EndSessionTrayQuit -Names @('ms-teams') } '*explicit confirmation*'
    $script:order = [Collections.Generic.List[string]]::new()
    function Stop-EndSessionCopilotApp { $script:order.Add('copilot'); throw 'Simulated Copilot failure' }
    function Stop-EndSessionTrayApps { param($Confirmed, $Names); $script:order.Add('tray'); "Quit tray applications: $($Names -join ',')." }
    Assert-Throws { Invoke-EndSessionTrayQuit -Confirmed $true -Names @('ms-teams') -QuitCopilot $true } '*ms-teams*Simulated Copilot failure*'
    Assert (($script:order -join ',') -eq 'copilot,tray') 'A Copilot failure prevented the configured tray apps from quitting.'
    $script:order.Clear()
    $result = Invoke-EndSessionTrayQuit -Confirmed $true -Names @('ms-teams') -QuitCopilot $false
    Assert (($script:order -join ',') -eq 'tray' -and $result -like '*ms-teams*') 'Copilot was quit while disabled.'
}

& {
    function Get-EndSessionWindows { return @(@{ Protection = $null }) }
    function Start-Process { throw 'Shutdown must not run while unconfirmed or app windows remain.' }
    Assert-Throws { Invoke-EndSessionShutdown } '*manual review*'
    Assert-Throws { Invoke-EndSessionShutdown -Reviewed $true } '*explicit confirmation*'
    Assert-Throws { Invoke-EndSessionShutdown -Reviewed $true -Confirmed $true } '*remain open*'
    function Get-EndSessionWindows { return @(@{ Protection = 'Terminal requires manual review' }) }
    function Start-Process {
        param($FilePath, $ArgumentList, [switch]$NoNewWindow, [switch]$Wait, [switch]$PassThru)
        $script:shutdownArguments = $ArgumentList
        $script:shutdownPath = $FilePath
        return @{ ExitCode = 0 }
    }
    Invoke-EndSessionShutdown -Reviewed $true -Confirmed $true
    Assert ($script:shutdownArguments -eq '/s /t 0') 'Shutdown used a forced-close flag or an implicitly forcing timeout.'
    Assert ($script:shutdownPath -eq "$env:SystemRoot\System32\shutdown.exe") 'Shutdown did not use the Windows system executable.'
    function Start-Process { return @{ ExitCode = 8 } }
    Assert-Throws { Invoke-EndSessionShutdown -Reviewed $true -Confirmed $true } '*exit code 8*'
}

Initialize-WorkdayForms
& {
    function Get-EndSessionWindows {
        return @([pscustomobject]@{ Handle = 123; ProcessId = 456; Application = 'test editor'; Title = 'Test tasks'; Protection = $null })
    }
    function Get-EndSessionBackgroundProcesses { return @() }
    function Confirm-EndSessionAction { return $false }
    function Request-EndSessionWindowClose { throw 'Cancelled UI actions must not request app closure.' }
    function Invoke-EndSessionShutdown { throw 'Cancelled UI actions must not shut down Windows.' }
    $form = New-EndSessionForm
    $fixturePath = Join-Path ([IO.Path]::GetTempPath()) ('EverydayButton-stop-test-' + [guid]::NewGuid().ToString('N') + '.ps1')
    try {
        $form.Show()
        [Windows.Forms.Application]::DoEvents()
        $state = $form.Tag
        Assert (-not $state.Shutdown.Enabled) 'Shutdown was enabled before manual review.'
        Assert ($state.Grid.Rows.Count -eq 1) 'Visible app list was not shown.'
        $state.CloseApps.PerformClick()
        Assert ($null -eq $state.Queue) 'Cancelling the close confirmation started the queue.'
        $state.StopDocker.PerformClick()
        $state.StopOllama.PerformClick()
        $state.QuitTray.PerformClick()
        Assert ($null -eq $state.Worker) 'Cancelling a background stop still started a worker.'
        Assert (($state.StepButtons | ForEach-Object { $_.Button.Text.Split('.')[0] }) -join ',' -eq '1,2,3,4,5,6,7,8,10') 'Steps are not numbered top to bottom.'
        Assert ($state.ReviewTasks.Top -lt $state.QuitTray.Top -and $state.QuitTray.Top -lt $state.Shutdown.Top) 'Step buttons are not stacked vertically.'
        $state.Reviewed.Checked = $true
        Assert $state.Shutdown.Enabled 'Manual review did not enable the separate shutdown action.'
        function Get-EndSessionWindows { return @() }
        Request-EndSessionShutdown -State $state
        Assert ($state.Grid.Rows.Count -eq 1) 'Unexpected UI action occurred during cancelled shutdown.'

        $state.Queue = New-EndSessionCloseQueue -Targets @()
        $state.Queue.Results.Add([pscustomobject]@{ Target = $state.Grid.Rows[0].Tag; Status = 'Left open for manual review' })
        $state.QueueKey = 'Close'
        Update-EndSessionProgress -State $state
        Assert ($state.Completed.Contains('Close') -and $state.Grid.Rows.Count -eq 0) 'The app list was not refreshed after the close step finished.'
        Assert ($state.Log.Text -like '*test editor: Left open*' -and $state.Log.Text -like '*refreshed automatically*') 'Close results were lost by the automatic refresh.'
        $state.Completed.Remove('Close') | Out-Null
        $state.LastStep = 0
        $state.Queue = $null

        # Confirming the next-workday preparation means today's tasks were reviewed and saved:
        # start reading summary sources while Outlook is still open.
        $script:summaryStarts = 0
        function Prepare-EndSessionNextWorkday { }
        function Start-WorkdaySummaryWorker {
            param($State, $Operation)
            Assert ($Operation -eq 'Sources') 'The automatic summary skipped the source review.'
            $script:summaryStarts++
            $State.Operation = $Operation
            $State.Process = [pscustomobject]@{ HasExited = $false }
        }
        $state.PrepareNext.PerformClick()
        Assert (-not $state.Completed.Contains('Prepare') -and $script:summaryStarts -eq 0) 'Cancelled preparation was marked done or started reflection.'
        Invoke-EndSessionUiAction -State $state -StepKey Prepare -Action { New-WorkdayActionResult -Message 'Reviewed plan saved.' }
        Start-EndSessionAutoSummary -State $state
        Assert ($state.Completed.Contains('Prepare') -and $script:summaryStarts -eq 1) 'The reflection summary did not start after confirmed preparation.'
        Assert ($state.Log.Text -like '*Reflection summary started*') 'The automatic summary start was not logged.'
        Assert (-not $state.CloseApps.Enabled -and $state.BusyLabel.Text -like '*Outlook*') 'Apps could be closed while summary sources were read from Outlook.'
        $state.AI.Operation = 'Generate'
        $state.Reviewed.Checked = $true
        Update-EndSessionControls -State $state
        Assert ($state.CloseApps.Enabled -and $state.QuitTray.Enabled) 'Summary generation blocked the remaining steps.'
        Assert (-not $state.StopOllama.Enabled -and -not $state.Shutdown.Enabled) 'Ollama stop or shutdown was allowed during summary generation.'
        Assert ($state.BusyLabel.Visible -and $state.BusyLabel.Text -like '*background*') 'Background summary generation was not shown.'
        $state.AI.Process = $null
        Start-EndSessionAutoSummary -State $state
        Assert ($script:summaryStarts -eq 1) 'The reflection summary started automatically more than once.'
        $state.Reviewed.Checked = $false
        $state.Completed.Remove('Prepare') | Out-Null
        $state.LastStep = 0

        [IO.File]::WriteAllText($fixturePath, 'function Stop-EndSessionDocker { param($Confirmed); throw "Simulated stop denied" }')
        $state.CorePath = $fixturePath
        function Confirm-EndSessionAction { return $true }
        Start-EndSessionBackgroundStop -State $state -Application Docker
        $timeout = [Diagnostics.Stopwatch]::StartNew()
        while ($state.Worker -and $timeout.Elapsed.TotalSeconds -lt 5) {
            Update-EndSessionProgress -State $state
            Start-Sleep -Milliseconds 50
        }
        Assert ($null -eq $state.Worker) 'Background stop worker did not finish.'
        Assert ($state.Log.Text -like '*ERROR:*Simulated stop denied*') 'Background stop failure was not surfaced in the UI.'
        Assert (-not $state.Reviewed.Checked) 'Background action did not invalidate the previous final review.'
        Assert (-not $state.Completed.Contains('Docker')) 'A failed stop was marked done.'

        [IO.File]::WriteAllText($fixturePath, 'function Invoke-EndSessionTrayQuit { param($Confirmed, $Names, $QuitCopilot); Start-Sleep -Milliseconds 300; "Quit tray applications: $($Names -join '',''). Copilot: $QuitCopilot." }')
        $state.LastStep = 5
        Start-EndSessionBackgroundStop -State $state -Application Tray
        Assert ($state.Busy.Visible -and $state.BusyLabel.Text -like '*Quit tray apps*') 'Background work did not show a busy indicator.'
        $timeout = [Diagnostics.Stopwatch]::StartNew()
        while ($state.Worker -and $timeout.Elapsed.TotalSeconds -lt 5) {
            Update-EndSessionProgress -State $state
            Start-Sleep -Milliseconds 50
        }
        Assert ($state.Log.Text -like '*Quit tray applications: ms-teams,Teams. Copilot: True.*') 'Configured tray apps and the Copilot quit setting were not passed to the worker.'
        Assert ($state.Completed.Contains('Tray') -and -not $state.Busy.Visible) 'Finished tray step was not marked done or busy indicator stayed.'
        Assert ($state.StopDocker.BackColor -eq [Drawing.Color]::LightSkyBlue) 'The next step after the tray step was not highlighted.'

        $state.Reviewed.Checked = $true
        $state.MonitorFailed = $true
        Update-EndSessionControls -State $state
        Assert (-not $state.Shutdown.Enabled -and -not $state.CloseApps.Enabled) 'A failed monitor allowed further automated close/shutdown actions.'
    }
    finally {
        if ($form.Tag.Worker) { $form.Tag.Worker.Stop(); $form.Tag.Worker.Dispose(); $form.Tag.Worker = $null }
        $form.Close()
        $form.Dispose()
        if ([IO.File]::Exists($fixturePath)) { [IO.File]::Delete($fixturePath) }
        [Windows.Forms.Application]::ExitThread()
    }
}

Write-Host 'End-session safeguards, close queue, confirmations, and UI tests passed.' -ForegroundColor Green
exit 0
