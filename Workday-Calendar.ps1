param([string]$Date, [int]$WaitSeconds = 10, [int]$WorkingDays = 0, [string]$ResultPath)
$ErrorActionPreference = 'Stop'

. "$PSScriptRoot\Workday-Outlook.ps1"
function Read-WorkdayCalendar {
    param([datetime]$Day, [int]$TimeoutSeconds = 10, [int]$WorkingDays = 0)
    $arguments = @{ Day = $Day; TimeoutSeconds = $TimeoutSeconds }
    if ($WorkingDays -gt 0) {
        . "$PSScriptRoot\Workday-Planning.ps1"
        $dates = @(Get-WorkdayWorkingDates -Start $Day -Count $WorkingDays)
        $arguments.EndDate = $dates[-1].AddDays(1)
    }
    $meetings = @(Read-OutlookCalendar @arguments)
    if ($WorkingDays -gt 0) {
        $meetings = @($meetings | Where-Object {
            $meeting = $_
            @($dates | Where-Object { [datetime]$meeting.Start -lt $_.AddDays(1) -and [datetime]$meeting.End -gt $_ }).Count -gt 0
        })
    }
    return $meetings
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        $day = [datetime]::ParseExact($Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        $meetings = @(Read-WorkdayCalendar -Day $day -TimeoutSeconds $WaitSeconds -WorkingDays $WorkingDays)
        $json = ConvertTo-Json -InputObject $meetings -Depth 4 -Compress
        if ($ResultPath) {
            [IO.File]::WriteAllText("$ResultPath.tmp", $json, [Text.UTF8Encoding]::new($false))
            [IO.File]::Move("$ResultPath.tmp", $ResultPath)
        }
        else { $json }
    }
    catch { Write-Error $_ -ErrorAction Continue; exit 1 }
}
