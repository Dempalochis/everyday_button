param([datetime]$Today = (Get-Date))
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'EverydayButton\demo'
$planning = Join-Path $root "Planning\$($Today.ToString('yyyy'))"
$synthetic = Join-Path $root 'synthetic'
foreach ($directory in @($planning, $synthetic)) { [void][IO.Directory]::CreateDirectory($directory) }
$yesterday = $Today.Date.AddDays(-1)
$yesterdayPath = Join-Path $root "Planning\$($yesterday.ToString('yyyy'))\$($yesterday.ToString('yyyyMMdd')) - day tasks.txt"
[void][IO.Directory]::CreateDirectory((Split-Path -Parent $yesterdayPath))
$taskText = @"
SYNTHETIC DEMO - $($yesterday.ToString('yyyy-MM-dd'))

Meetings
09:00-09:30 Project Atlas stand-up
14:00-14:45 Design review

Tasks
- [x] Review the synthetic dashboard prototype
- [x] Prepare the Atlas design slides
- [ ] Follow up on the synthetic procurement estimate
- [ ] Draft the demo test report

Focus sessions
- Completed two 60-minute focus blocks.
Achievement: finished the prototype review.
Tomorrow's first task: draft the demo test report.
"@
$files = @{
    $yesterdayPath                         = $taskText
    (Join-Path $root 'focus-sessions.csv') = @"
"SessionId","Profile","TaskFile","Started","Completed","Minutes"
"synthetic-1","synthetic-demo","$yesterdayPath","$($yesterday.ToString('yyyy-MM-dd'))T10:00:00","$($yesterday.ToString('yyyy-MM-dd'))T11:00:00","60"
"synthetic-2","synthetic-demo","$yesterdayPath","$($yesterday.ToString('yyyy-MM-dd'))T15:00:00","$($yesterday.ToString('yyyy-MM-dd'))T16:00:00","60"
"@
}
foreach ($day in @($yesterday, $Today.Date)) {
    $sources = @(
        @{ Kind = 'Calendar'; Title = "SYNTHETIC calendar $($day.ToString('yyyy-MM-dd'))"; Default = $true
            Text = '09:00-09:30 Project Atlas stand-up; 14:00-14:45 Design review. These are fictional meetings.' 
        }
        @{ Kind = 'Tasks'; Title = 'SYNTHETIC saved tasks / focus'; Default = $true; Text = $taskText }
        @{ Kind = 'Email'; Title = 'SYNTHETIC Atlas procurement estimate'; Default = $false
            Text = 'Fictional email from Alex Example: Please send the draft test report before Thursday. The procurement estimate is still pending; no order has been approved.' 
        }
        @{ Kind = 'Email'; Title = 'SYNTHETIC design review follow-up'; Default = $false
            Text = 'Fictional email from Sam Example: Prototype review completed. Please confirm the two remaining accessibility checks; completion is not yet verified.' 
        }
    )
    $files[(Join-Path $synthetic "$($day.ToString('yyyyMMdd')).json")] = ConvertTo-Json -InputObject $sources -Depth 6
}
$project = $PSScriptRoot.Replace("'", "''")
$profile = Join-Path $root 'demo.psd1'
$files[$profile] = @"
@{
    Name = 'synthetic-demo'
    Planning = @{ OneDriveVariable = 'LOCALAPPDATA'; RelativeRoot = 'EverydayButton\demo\Planning'; Template = '$project\templates\daily-tasks.txt'; IncludeMeetings = `$false }
    Logging = @{ RootVariable = 'LOCALAPPDATA'; RelativeRoot = 'EverydayButton\demo'; Transcript = `$false }
    AI = @{ Synthetic = `$true }
    Steps = @{
        Mute = `$false; Outlook = `$false; Music = `$false; PyCharm = `$false; PlanningFolder = `$false
        Tasks = `$true; Meetings = `$false; Docker = `$false; Ollama = `$false; Layout = `$false
        Timer = `$true; Dashboard = `$true; Health = `$true; Maintenance = `$false; Assistant = `$false
    }
    Startup = @{ MinimizeWindows = `$false; WatchMaintenance = `$false; CloseAfterSeconds = 0; AutoStartSummary = `$false }
    Maintenance = @{ Docker = `$false; Ollama = `$false; Copilot = `$false; Windows = `$false; Defender = `$false }
    EndOfDay = @{ CloseApps = `$false; OfferDockerStop = `$false; OfferOllamaStop = `$false; OfferShutdown = `$false; QuitTrayApps = `$false }
}
"@
foreach ($name in @('start-of-day', 'end-of-day')) {
    $files[(Join-Path $root "$name-demo.bat")] = "@echo off`r`ncall `"$PSScriptRoot\$name.bat`" -ConfigPath `"$profile`"`r`n"
}
# The profile and buttons belong to this script, so they follow the current settings and launchers;
# demo data (tasks, focus log, synthetic sources) is never overwritten.
$generated = @($profile) + @(foreach ($name in @('start-of-day', 'end-of-day')) { Join-Path $root "$name-demo.bat" })
foreach ($path in $files.Keys) {
    if ([IO.File]::Exists($path)) {
        $keep = $path -notin $generated
        if (-not $keep -and [IO.File]::ReadAllText($path) -ceq $files[$path]) { continue }
        $note = if ($keep) { "Preserved existing demo file: $path" } else { "Updated demo file to match this version: $path" }
        Write-Host $note
        if ($keep) { continue }
    }
    [IO.File]::WriteAllText($path, $files[$path], [Text.UTF8Encoding]::new($false))
}
Write-Host "Demo ready: $root"
Write-Host "Yesterday's data: $($yesterday.ToString('yyyy-MM-dd')); choose that date in either summary panel."
Write-Host 'Demo buttons do not close real apps/terminals, mute, rearrange, update or shut down. Task files open in Notepad++.'
Write-Host 'Ollama must already be running. Summary source preview still requires confirmation.'
