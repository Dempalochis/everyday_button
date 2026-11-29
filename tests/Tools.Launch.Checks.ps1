$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Start-Workday.ps1"
. "$PSScriptRoot\Test-Helpers.ps1"
Initialize-DesktopInterop
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class TestWindowClose
{
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool PostMessage(IntPtr window, uint message, IntPtr wparam, IntPtr lparam);
    private delegate bool Callback(IntPtr window, IntPtr parameter);
    [DllImport("user32.dll")] private static extern bool EnumWindows(Callback callback, IntPtr parameter);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out int id);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr window, uint command);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr window, StringBuilder text, int length);
    public static string DescribeWindows(int id)
    {
        StringBuilder description = new StringBuilder();
        EnumWindows(delegate(IntPtr window, IntPtr parameter) {
            int processId;
            GetWindowThreadProcessId(window, out processId);
            if (id == processId)
            {
                StringBuilder title = new StringBuilder(512);
                GetWindowText(window, title, title.Capacity);
                description.AppendFormat("Title={0}; Visible={1}; Owner={2}. ", title, IsWindowVisible(window), GetWindow(window, 4));
            }
            return true;
        }, IntPtr.Zero);
        return description.ToString();
    }
}
'@

$hostPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$toolPath = (Resolve-Path "$PSScriptRoot\..\Workday-Tools.ps1").Path
function Test-LaunchedToolRunning {
    param([string]$Name)
    if ($Name -ne 'EndOfDay') { return (Test-WorkdayToolRunning -Mode $Name) }
    try {
        $mutex = [Threading.Mutex]::OpenExisting((Get-WorkdayMutexName -Mode EndSession))
        $mutex.Dispose()
        return $true
    } catch [Threading.WaitHandleCannotBeOpenedException] { return $false }
}
foreach ($mode in @('Timer', 'Dashboard', 'EndOfDay')) {
    $process = $null
    $duplicate = $null
    $logFolder = Join-Path ([IO.Path]::GetTempPath()) ('EverydayButton-launch-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($logFolder)
    try {
        $profilePath = Join-Path $logFolder 'isolated.psd1'
        Write-IsolatedWorkdayProfile -Path $profilePath -DataRootRelative ((Split-Path -Leaf $logFolder) + '\runtime')
        Initialize-WorkdayConfiguration -Path $profilePath
        $arguments = if ($mode -eq 'EndOfDay') {
            "-NoProfile -STA -File `"$PSScriptRoot\..\End-Session.ps1`""
        } else { "-NoProfile -STA -File `"$toolPath`" -Mode $mode" }
        $arguments += " -ConfigPath `"$profilePath`""
        $process = Start-Process $hostPath -ArgumentList $arguments -WindowStyle Hidden -PassThru `
            -RedirectStandardOutput "$logFolder\stdout.txt" -RedirectStandardError "$logFolder\stderr.txt"
        $null = $process.Handle
        $timeout = [Diagnostics.Stopwatch]::StartNew()
        $window = $null
        do {
            $window = [EverydayButton.Desktop]::GetWindows() |
                Where-Object { $_.ProcessId -eq $process.Id } | Select-Object -First 1
            if ($window -and (Test-LaunchedToolRunning -Name $mode)) { break }
            if ($process.HasExited) { throw "$mode exited before opening a window." }
            Start-Sleep -Milliseconds 100
        } while ($timeout.Elapsed.TotalSeconds -lt 15)
        if (-not $window) {
            $description = [TestWindowClose]::DescribeWindows($process.Id)
            $process.Kill()
            $process.WaitForExit()
            $details = [IO.File]::ReadAllText("$logFolder\stderr.txt")
            throw "$mode did not open a window within 15 seconds. $description $details"
        }

        $duplicate = Start-Process $hostPath -ArgumentList $arguments -WindowStyle Hidden -PassThru
        $null = $duplicate.Handle
        if (-not $duplicate.WaitForExit(5000) -or $duplicate.ExitCode -ne 0) {
            throw "$mode did not skip launching a duplicate instance."
        }
        # WM_CLOSE is sent only to the exact child window created by this test.
        if (-not [TestWindowClose]::PostMessage($window.Handle, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)) {
            throw "Could not close the temporary $mode window."
        }
        if (-not $process.WaitForExit(15000) -or $process.ExitCode -ne 0) {
            $description = [TestWindowClose]::DescribeWindows($process.Id)
            if (-not $process.HasExited) { $process.Kill(); $process.WaitForExit() }
            $details = [IO.File]::ReadAllText("$logFolder\stderr.txt")
            throw "$mode did not exit cleanly after its window closed (exit code $($process.ExitCode)). $description $details"
        }
        if (Test-LaunchedToolRunning -Name $mode) { throw "$mode left its single-instance marker behind." }
        Write-Host "$mode standalone launch, duplicate prevention, and shutdown passed."
    } finally {
        foreach ($child in @($duplicate, $process)) {
            if ($null -eq $child) { continue }
            if (-not $child.HasExited) { Stop-Process -Id $child.Id }
            $child.Dispose()
        }
        Remove-Item -LiteralPath $logFolder -Recurse -Force
    }
}

# The batch buttons must start Windows PowerShell with its own module path, even when launched from pwsh 7
# through cmd (pwsh 7's PSModulePath would otherwise load PowerShell 7 modules into 5.1).
foreach ($button in @('start-of-day.bat', 'end-of-day.bat')) {
    $lines = @([IO.File]::ReadAllLines((Join-Path "$PSScriptRoot\.." $button)))
    $clear = [array]::IndexOf($lines, 'set "PSModulePath="')
    $launch = @(for ($index = 0; $index -lt $lines.Count; $index++) { if ($lines[$index] -like 'powershell.exe *') { $index } })
    if ($clear -lt 0 -or $launch.Count -ne 1 -or $clear -gt $launch[0]) { throw "$button does not clear PSModulePath before starting Windows PowerShell." }
}
$pwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $pwsh) {
    Write-Output 'pwsh 7 is not installed; skipped the polluted-module-path launch check.'
} else {
    $launchRoot = Join-Path ([IO.Path]::GetTempPath()) ('EverydayButton-bat-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($launchRoot)
    $savedLocal = $env:EVERYDAY_BUTTON_LOCAL_SETTINGS
    try {
        $env:EVERYDAY_BUTTON_LOCAL_SETTINGS = Join-Path $launchRoot 'local-settings.json'
        Initialize-WorkdayConfiguration
        $isolated = Join-Path $launchRoot 'isolated.psd1'
        Write-IsolatedWorkdayProfile -Path $isolated -DataRootRelative ('EverydayButton-bat-data-' + [guid]::NewGuid().ToString('N'))
        # Ask pwsh for its real home: on Store installs pwsh.exe on PATH is only an app alias.
        $pwshModules = Join-Path (& $pwsh.Source -NoProfile -NoLogo -Command '$PSHOME') 'Modules'
        if (-not [IO.Directory]::Exists($pwshModules)) { throw "pwsh 7 module folder not found: $pwshModules" }
        $polluted = "$pwshModules;" + [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')
        $button = (Resolve-Path "$PSScriptRoot\..\start-of-day.bat").Path
        $output = & $env:ComSpec /d /c "set `"PSModulePath=$polluted`" & `"$button`" -ConfigPath `"$isolated`" < nul" 2>&1
        if ($LASTEXITCODE -ne 0) { throw "start-of-day.bat failed with pwsh 7 modules on PSModulePath (exit $LASTEXITCODE): $($output -join ' ')" }
        Write-Output 'start-of-day.bat launch with a pwsh 7 module path passed.'
    } finally {
        $env:EVERYDAY_BUTTON_LOCAL_SETTINGS = $savedLocal
        Remove-Item -LiteralPath $launchRoot -Recurse -Force
    }
}
