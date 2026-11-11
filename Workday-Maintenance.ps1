param([string]$ConfigPath = "$PSScriptRoot\workday.config.psd1")
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Start-Workday.ps1" -ConfigPath $ConfigPath
Initialize-WorkdayConfiguration -Path $ConfigPath
$created = $false
$mutex = [Threading.Mutex]::new($false, 'Local\EverydayButton.Updates', [ref]$created)
if (-not $created) { $mutex.Dispose(); exit 0 }
try {
    $Host.UI.RawUI.WindowTitle = 'Everyday Button - Update checks'
    $result = Invoke-WorkdayMaintenance
    if ($result -ne 0) { [void](Read-Host "`nMaintenance had errors. Review the transcript. Press Enter to close") }
    exit $result
}
finally { $mutex.Dispose() }
