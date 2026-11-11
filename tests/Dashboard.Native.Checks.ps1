$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Workday-Tools.ps1"
Initialize-WorkdayForms
(Get-WorkdayConfiguration).Startup.AutoStartSummary = $false
[Windows.Forms.Application]::SetUnhandledExceptionMode('ThrowException')

$form = New-PerformanceDashboardForm
try {
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    foreach ($height in @(960, 800)) {
        $form.ClientSize = [Drawing.Size]::new(1040, $height)
        $form.PerformLayout()
        $content = $form.Tag.Grid.Parent
        $content.PerformLayout()
        if ($form.Tag.WorkflowDetails.Height -le $form.Tag.Grid.Height -or
            $form.Tag.AI.Panel.Height -le $form.Tag.Grid.Height) { throw 'Logs and summary did not receive more space than the process table.' }
        if ($form.Tag.Grid.Height -lt 50 -or $form.Tag.AI.Output.Height -lt 100) { throw 'Dashboard sections became unusable at the supported window size.' }
    }
    $timeout = [Diagnostics.Stopwatch]::StartNew()
    do {
        [Windows.Forms.Application]::DoEvents()
        if ($form.Tag.Status.Text -like 'Refresh failed*') {
            throw $form.Tag.Errors.Text
        }
        if ($form.Tag.Status.Text -like 'Updated *') { break }
        Start-Sleep -Milliseconds 100
    } while ($timeout.Elapsed.TotalSeconds -lt 90)
    if ($form.Tag.Status.Text -notlike 'Updated *') { throw 'Dashboard did not produce a sample within 90 seconds.' }
    if ($null -eq $form.Tag.Grid.DataSource) { throw 'Dashboard did not bind the process table.' }
    Write-Host $form.Tag.Status.Text
    Write-Host $form.Tag.Summary.Text
    if ($form.Tag.Errors.Text) { Write-Host "Unavailable metric details: $($form.Tag.Errors.Text)" }
}
finally {
    $form.Close()
    $form.Dispose()
    [Windows.Forms.Application]::ExitThread()
}

Write-Host 'Native dashboard background sampling and UI lifecycle passed.' -ForegroundColor Green
exit 0
