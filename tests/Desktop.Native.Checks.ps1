$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Start-Workday.ps1"

function Assert {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

$area = Get-LaunchWorkArea
Assert ($area.Right -gt $area.Left -and $area.Bottom -gt $area.Top) 'Invalid launch-monitor work area.'
foreach ($selection in @('Primary', 'Foreground')) {
    $selected = [EverydayButton.Desktop]::GetWorkArea($selection)
    Assert ($selected.Right -gt $selected.Left -and $selected.Bottom -gt $selected.Top) "Invalid $selection monitor work area."
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class LayoutTestDpi
{
    [DllImport("user32.dll", SetLastError = true)]
    public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
}
'@
$previousDpi = [LayoutTestDpi]::SetThreadDpiAwarenessContext([IntPtr]::new(-4))
Assert ($previousDpi -ne [IntPtr]::Zero) 'Could not create DPI-aware layout test windows.'
$forms = [Collections.Generic.List[System.Windows.Forms.Form]]::new()
$processName = (Get-Process -Id $PID).ProcessName
try {
    foreach ($column in 0..2) {
        $form = New-Object System.Windows.Forms.Form
        $forms.Add($form)
        $form.Text = 'Everyday Button temporary layout test ' + [guid]::NewGuid().ToString('N')
        $form.Show()
        [System.Windows.Forms.Application]::DoEvents()
        # Move only windows owned by this test, never the user's applications.
        try { Set-WorkdayWindow -ProcessNames @($processName) -TitleContains $form.Text -Area $area -Column $column }
        catch {
            Write-Host "Form minimum=$($form.MinimumSize); maximum=$($form.MaximumSize); bounds=$($form.Bounds); state=$($form.WindowState); autosize=$($form.AutoSize)"
            throw
        }
        $expected = Get-ColumnBounds -Area $area -Column $column
        $actual = [EverydayButton.Desktop]::GetVisibleBounds($form.Handle)
        Assert ([math]::Abs($actual.Left - $expected.X) -le 3) "Column $column has the wrong left edge."
        Assert ([math]::Abs($actual.Top - $expected.Y) -le 3) "Column $column has the wrong top edge."
        Assert ([math]::Abs($actual.Right - $expected.X - $expected.Width) -le 3) "Column $column has the wrong right edge."
        Assert ([math]::Abs($actual.Bottom - $expected.Y - $expected.Height) -le 3) "Column $column has the wrong bottom edge."
    }
    foreach ($state in @('Maximized', 'Minimized')) {
        $forms[0].WindowState = $state
        [Windows.Forms.Application]::DoEvents()
        Set-WorkdayWindow -ProcessNames @($processName) -TitleContains $forms[0].Text -Area $area -Column 0
        $expected = Get-ColumnBounds -Area $area -Column 0
        $actual = [EverydayButton.Desktop]::GetVisibleBounds($forms[0].Handle)
        Assert ([math]::Abs($actual.Left - $expected.X) -le 3 -and
            [math]::Abs($actual.Right - $actual.Left - $expected.Width) -le 3) "Restoring from $state used stale frame borders."
    }
    $forms[0].MinimumSize = [Drawing.Size]::new(800, 400)
    $rejected = $false
    try { [EverydayButton.Desktop]::PlaceWindow($forms[0].Handle, $area.Left, $area.Top, 200, 400) }
    catch {
        Assert ($_.Exception.Message -like '*minimum size and DPI compatibility*') "Unexpected placement error: $($_.Exception.Message)"
        $rejected = $true
    }
    Assert $rejected 'An app minimum size was falsely reported as a successful placement.'
    # Minimize only this test's own windows; real user windows are excluded by the process filter.
    $count = [EverydayButton.Desktop]::MinimizeWindows(@(), [IntPtr[]]@($forms[1].Handle), [int[]]@($PID))
    [System.Windows.Forms.Application]::DoEvents()
    Assert ($count -eq 2) "Expected two test windows to be minimized, got $count."
    Assert ($forms[0].WindowState -eq 'Minimized' -and $forms[2].WindowState -eq 'Minimized') 'Test windows were not minimized.'
    Assert ($forms[1].WindowState -eq 'Normal') 'A window on the keep-visible list was minimized.'
    Assert (([EverydayButton.Desktop]::MinimizeWindows([int[]]@($PID), @(), [int[]]@($PID))) -eq 0) 'A keep-visible process was minimized.'
    $null = [EverydayButton.Desktop]::GetConsoleWindows()
}
finally {
    foreach ($form in $forms) { $form.Close(); $form.Dispose() }
    [void][LayoutTestDpi]::SetThreadDpiAwarenessContext($previousDpi)
}

Write-Host 'Native window discovery and three-column placement tests passed.' -ForegroundColor Green
