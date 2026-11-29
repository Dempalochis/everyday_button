function Test-ClassicOutlookInstalled {
    # Only classic Outlook registers the Outlook.Application COM class; new Outlook (olk.exe) has no COM.
    return [bool](Test-Path -LiteralPath 'Registry::HKEY_CLASSES_ROOT\Outlook.Application\CLSID')
}

function Get-ActiveOutlookApplication {
    return [Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
}

function Wait-ClassicOutlookApplication {
    param([int]$TimeoutSeconds = 10)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try { return (Get-ActiveOutlookApplication) }
        catch [Runtime.InteropServices.COMException] {
            $failure = $_.Exception
            while ($failure.InnerException) { $failure = $failure.InnerException }
            if ($failure.HResult -ne -2147221021) { throw }
            if (-not (Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue)) {
                if (-not (Test-ClassicOutlookInstalled)) {
                    throw 'Classic Outlook is not installed on this PC; new Outlook has no COM access, so calendar and mail cannot be read.'
                }
                throw 'Classic Outlook is not running; new Outlook does not support calendar COM access.'
            }
            if ($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
                throw "Classic Outlook did not register its calendar COM interface within $TimeoutSeconds seconds."
            }
            Write-Verbose 'Classic Outlook is starting; waiting for its COM interface.'
            Start-Sleep -Milliseconds 250
        }
    }
}

function Read-OutlookCalendar {
    param([datetime]$Day, [int]$TimeoutSeconds = 10, [datetime]$EndDate = [datetime]::MinValue)
    if ($EndDate -eq [datetime]::MinValue) { $EndDate = $Day.Date.AddDays(1) }
    $application = $null; $session = $null; $calendar = $null; $items = $null; $selected = $null
    try {
        $application = Wait-ClassicOutlookApplication -TimeoutSeconds $TimeoutSeconds
        $session = $application.GetNamespace('MAPI')
        $calendar = $session.GetDefaultFolder(9)
        $items = $calendar.Items
        $items.Sort('[Start]')
        $items.IncludeRecurrences = $true
        $start = $Day.Date.ToString('g', [Globalization.CultureInfo]::CurrentCulture)
        $end = $EndDate.ToString('g', [Globalization.CultureInfo]::CurrentCulture)
        $selected = $items.Restrict("[Start] < '$end' AND [End] > '$start'")
        foreach ($appointment in $selected) {
            try {
                $time = if ($appointment.AllDayEvent) { 'All day' } else {
                    ([datetime]$appointment.Start).ToString('HH:mm') + '-' + ([datetime]$appointment.End).ToString('HH:mm')
                }
                if ($appointment.MeetingStatus -in @(5, 7)) { continue }
                [pscustomobject]@{
                    Time = $time; Subject = [string]$appointment.Subject
                    Start = ([datetime]$appointment.Start).ToString('o')
                    End   = ([datetime]$appointment.End).ToString('o')
                }
            } finally { if ($appointment) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($appointment) } }
        }
    } finally {
        foreach ($item in @($selected, $items, $calendar, $session, $application)) {
            if ($null -ne $item) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($item) }
        }
    }
}
