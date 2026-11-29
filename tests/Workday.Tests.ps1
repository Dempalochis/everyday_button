Describe 'Everyday Button isolated and native checks' {
    It '<Suite> passes in an isolated Windows PowerShell process' -TestCases @(
        @{ Suite = 'Start-Workday' }, @{ Suite = 'Workflow-Upgrade' }, @{ Suite = 'Network' },
        @{ Suite = 'System-Features' }, @{ Suite = 'End-Session' },
        @{ Suite = 'Desktop.Native' }, @{ Suite = 'Dashboard.Native' },
        @{ Suite = 'End-Day.Native' }, @{ Suite = 'Tools.Launch' }, @{ Suite = 'Intelligence' }, @{ Suite = 'Next-Day' }, @{ Suite = 'Task-Folder' }
    ) {
        param($Suite)
        $hostPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $scriptPath = Join-Path $PSScriptRoot "$Suite.Checks.ps1"
        & $hostPath -NoProfile -STA -ExecutionPolicy Bypass -File $scriptPath
        if ($LASTEXITCODE -ne 0) { throw "$Suite checks failed (exit code $LASTEXITCODE)." }
    }
}
