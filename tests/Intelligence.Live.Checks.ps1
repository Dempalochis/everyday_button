param([string]$Model = 'qwen2.5:7b-instruct')
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Workday-Tools.ps1"
. "$PSScriptRoot\Test-Helpers.ps1"
Initialize-WorkdayForms
$fixture = New-WorkdayTestFixture
$root = Join-Path $env:LOCALAPPDATA 'EverydayButton\demo'
$day = (Get-Date).Date.AddDays(-1)
try {
    $profile = Join-Path $fixture.Root 'live.psd1'
    $escapedModel = $Model.Replace("'", "''")
    [IO.File]::WriteAllText($profile, "@{ AI = @{ Model = '$escapedModel'; Synthetic = `$true } }")
    (Get-WorkdayConfiguration).Runtime.ConfigPath = $profile
    (Get-WorkdayConfiguration).AI.Model = $Model
    $sourcesPath = Join-Path $root "synthetic\$($day.ToString('yyyyMMdd')).json"
    if (-not [IO.File]::Exists($sourcesPath)) { throw 'Create the synthetic fixtures with New-WorkdayDemo.ps1 first.' }
    $sources = Get-Content -LiteralPath $sourcesPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($purpose in @('Morning', 'Reflection')) {
        $panel = New-WorkdaySummaryPanel -Purpose $purpose
        try {
            $panel.Tag.Date.Value = $day
            Start-WorkdaySummaryWorker -State $panel.Tag -Operation Generate -Sources $sources
            $deadline = [Diagnostics.Stopwatch]::StartNew()
            while ($panel.Tag.Process -and $deadline.Elapsed.TotalSeconds -lt 150) {
                Update-WorkdaySummaryPanel -State $panel.Tag
                Start-Sleep -Milliseconds 100
            }
            if ($panel.Tag.Process -or $panel.Tag.Output.Text -notlike 'AI DRAFT*') {
                throw "$purpose live UI/worker test failed: $($panel.Tag.Output.Text)"
            }
            if ($panel.Tag.Output.Text -notmatch '09:00' -or $panel.Tag.Output.Text -notmatch '14:00' -or
                $panel.Tag.Output.Text -notmatch '(?i)report' -or $panel.Tag.Output.Text -notmatch '(?i)pending|unverified|uncertain|confirm') {
                throw "$purpose draft omitted meeting times, open report, or uncertainty: $($panel.Tag.Output.Text)"
            }
            $path = Join-Path $root "$($day.ToString('yyyyMMdd'))-$purpose-draft.txt"
            [IO.File]::WriteAllText($path, $panel.Tag.Output.Text, [Text.UTF8Encoding]::new($false))
            Write-Host "$purpose live synthetic worker/UI output passed ($([int]$deadline.Elapsed.TotalSeconds)s): $path"
        }
        finally { Stop-WorkdaySummaryWorker -State $panel.Tag; $panel.Dispose() }
    }
}
finally { Remove-WorkdayTestFixture -Fixture $fixture; [Windows.Forms.Application]::ExitThread() }
