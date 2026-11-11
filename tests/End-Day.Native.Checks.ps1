$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\End-Session.ps1"
Initialize-WorkdayForms
Initialize-DesktopInterop

$form = New-Object Windows.Forms.Form
$form.Text = 'Everyday Button disposable save-prompt test'
$state = [pscustomobject]@{ AllowClose = $false; CloseRequests = 0; HideOnClose = $false }
$form.Add_FormClosing({
        param($sender, $eventArgs)
        $state.CloseRequests++
        $eventArgs.Cancel = -not $state.AllowClose
        if ($state.HideOnClose) { $sender.Hide(); $eventArgs.Cancel = $true }
    }.GetNewClosure())
try {
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    $target = [pscustomobject]@{
        Handle = $form.Handle; ProcessId = $PID
        Application = 'Disposable test form'; Protection = $null
    }
    $queue = New-EndSessionCloseQueue -Targets @($target)
    Step-EndSessionCloseQueue -Queue $queue
    [Windows.Forms.Application]::DoEvents()
    Step-EndSessionCloseQueue -Queue $queue
    if ($state.CloseRequests -ne 1 -or $queue.Done -or -not $form.Visible) {
        throw 'A cancelled save/close prompt was not respected.'
    }
    $rejected = $false
    try { [EverydayButton.Desktop]::RequestWindowClose($form.Handle, -1) }
    catch { $rejected = $true }
    if (-not $rejected -or $state.CloseRequests -ne 1) { throw 'A mismatched window owner was not rejected.' }
    Skip-EndSessionActiveWindow -Queue $queue
    Step-EndSessionCloseQueue -Queue $queue
    if (-not $queue.Done -or -not $form.Visible) { throw 'Keep-open unexpectedly closed the test form.' }

    $form.WindowState = 'Minimized'
    [Windows.Forms.Application]::DoEvents()
    if (-not (Test-EndSessionWindowOpen -Target $target)) { throw 'A minimized window was incorrectly treated as closed.' }
    $form.WindowState = 'Normal'
    $state.HideOnClose = $true
    $queue = New-EndSessionCloseQueue -Targets @($target)
    Step-EndSessionCloseQueue -Queue $queue
    [Windows.Forms.Application]::DoEvents()
    Step-EndSessionCloseQueue -Queue $queue
    if (-not $queue.Done -or (Test-EndSessionWindowOpen -Target $target) -or
        -not [EverydayButton.Desktop]::IsWindowForProcess($target.Handle, $PID)) {
        throw 'A close-to-tray window blocked the queue after it became hidden.'
    }
    if ($queue.Results[0].Status -notlike '*hidden*background process may remain*') {
        throw 'A hidden window was incorrectly reported as a terminated application.'
    }
    $state.HideOnClose = $false
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    $queue = New-EndSessionCloseQueue -Targets @($target)
    Step-EndSessionCloseQueue -Queue $queue
    [Windows.Forms.Application]::DoEvents()
    $form.Hide()
    Step-EndSessionCloseQueue -Queue $queue
    if (-not $queue.Done) { throw 'Manually hiding a window did not advance the close queue.' }
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    $state.AllowClose = $true
    $queue = New-EndSessionCloseQueue -Targets @($target)
    Step-EndSessionCloseQueue -Queue $queue
    [Windows.Forms.Application]::DoEvents()
    Step-EndSessionCloseQueue -Queue $queue
    if (-not $queue.Done -or (Test-EndSessionWindowOpen -Target $target)) {
        throw 'The test window did not close after it accepted the graceful request.'
    }
} finally {
    $state.AllowClose = $true
    $form.Close()
    $form.Dispose()
    [Windows.Forms.Application]::ExitThread()
}

Write-Host 'Native graceful close, cancelled-save behavior, and window-owner guards passed.' -ForegroundColor Green
exit 0
