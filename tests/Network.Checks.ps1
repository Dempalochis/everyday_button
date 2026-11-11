$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Start-Workday.ps1"
. "$PSScriptRoot\Test-Helpers.ps1"
function Assert {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}
$fixture = New-WorkdayTestFixture
try {
    & {
        function Get-WorkdayConnectivityFlags { return 64 }
        Assert ((Get-WorkdayNetworkState).State -eq 'Online') 'IPv4 Internet was not recognized.'
        function Get-WorkdayConnectivityFlags { return 1024 }
        Assert ((Get-WorkdayNetworkState).State -eq 'Online') 'IPv6 Internet was not recognized.'
        function Get-WorkdayConnectivityFlags { return 0 }
        Assert ((Get-WorkdayNetworkState).State -eq 'Offline') 'Disconnected state was not recognized.'
        function Get-WorkdayConnectivityFlags { return 2 }
        Assert ((Get-WorkdayNetworkState).State -eq 'Limited') 'Local-only connectivity was claimed as Internet.'
        function Get-WorkdayConnectivityFlags { throw 'Policy denied' }
        Assert ((Get-WorkdayNetworkState).Message -like '*Policy denied*') 'Connectivity lookup failure was hidden.'
    }
    & {
        function Get-WorkdayNetworkState { return @{ State = 'Offline'; Message = 'Offline: rerun maintenance when online.' } }
        function Update-Copilot { throw 'Offline update must not run.' }
        function Update-WorkdayApp { throw 'Offline install must not run.' }
        function Test-WorkdayPackageUpdate { throw 'Offline package check must not run.' }
        function Update-DefenderDefinitions { throw 'Offline signature update must not run.' }
        function Get-PendingWindowsUpdates { throw 'Offline update search must not run.' }
        Assert ((Invoke-WorkdayMaintenance -InstallUpdates) -eq 0) 'Offline maintenance blocked normal work.'
        foreach ($key in @('Docker.DockerDesktop', 'Ollama.Ollama', 'Copilot', 'Defender', 'Windows')) {
            Assert (Test-WorkdayDue -Key $key -Days 1) "Offline skip stamped a successful $key check."
        }
        function Test-AppRunning { return $false }
        function Get-OllamaEndpoint { return [uri]'http://example.test:11434/api/version' }
        function Test-OllamaReady { throw 'Remote probe must not run offline.' }
        Assert ((Start-WorkdayOllama).Status -eq 'Skipped') 'Remote Ollama did not skip offline.'
    }
    & {
        function Get-WorkdayNetworkState { return @{ State = 'Unknown'; Message = 'Connectivity permission denied; attempting normal commands.' } }
        $config = Get-WorkdayConfiguration
        $config.Maintenance.Ollama = $false
        $config.Maintenance.Copilot = $false
        $config.Maintenance.Windows = $false
        $config.Maintenance.Defender = $false
        $script:networkCalls = 0
        function Test-WorkdayPackageUpdate { $script:networkCalls++; New-WorkdayActionResult -Message 'Checked normally.' }
        Assert ((Invoke-WorkdayMaintenance) -eq 0 -and $script:networkCalls -eq 1) 'Unknown connectivity silently suppressed normal work.'
        function Get-WorkdayNetworkState { throw 'Override must bypass connectivity detection.' }
        $config.Maintenance.SkipWhenOffline = $false
        Assert ((Invoke-WorkdayMaintenance -InstallUpdates:$false) -eq 0) 'Explicit network-detection override failed.'
    }
    Write-Host 'Offline, limited, unknown, override, remote Ollama, and maintenance-state tests passed.' -ForegroundColor Green
} finally { Remove-WorkdayTestFixture -Fixture $fixture }
exit 0
