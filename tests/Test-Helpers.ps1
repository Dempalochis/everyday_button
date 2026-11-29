function New-WorkdayTestFixture {
    $root = Join-Path ([IO.Path]::GetTempPath()) ('EverydayButton-test-' + [guid]::NewGuid().ToString('N'))
    $oneDrive = Join-Path $root 'OneDrive'
    [void][IO.Directory]::CreateDirectory($oneDrive)
    $env:EVERYDAY_BUTTON_TEST_ONEDRIVE = $oneDrive
    $env:EVERYDAY_BUTTON_TEST_DATA = $root
    # Never read this PC's real local-settings.json in tests; suites may write their own here.
    $env:EVERYDAY_BUTTON_LOCAL_SETTINGS = Join-Path $root 'local-settings.json'
    Initialize-WorkdayConfiguration
    $config = Get-WorkdayConfiguration
    $config.Planning.OneDriveVariable = 'EVERYDAY_BUTTON_TEST_ONEDRIVE'
    $config.Planning.RelativeRoot = 'Planning'
    # Like a profile with its own planning location: no saved folder, no prompt.
    $config.Planning.Root = ''
    $config.Runtime.PlanningFromProfile = $true
    $config.Logging.RootVariable = 'EVERYDAY_BUTTON_TEST_DATA'
    $config.Logging.RelativeRoot = 'Runtime'
    $config.Logging.Transcript = $false
    return [pscustomobject]@{ Root = $root; OneDrive = $oneDrive }
}

function Remove-WorkdayTestFixture {
    param($Fixture)
    Remove-Item -LiteralPath $Fixture.Root -Recurse -Force -ErrorAction Stop
}

function Write-IsolatedWorkdayProfile {
    param([string]$Path, [string]$DataRootRelative)
    $steps = ((Get-WorkdayConfiguration).Steps.Keys | Sort-Object | ForEach-Object { "$_ = `$false" }) -join '; '
    $profileName = 'isolated-test-' + [guid]::NewGuid().ToString('N')
    $text = @"
@{
    Name = '$profileName'
    Planning = @{ OneDriveVariable = 'TEMP'; RelativeRoot = '$DataRootRelative\Planning'; IncludeMeetings = `$false }
    Logging = @{ RootVariable = 'TEMP'; RelativeRoot = '$DataRootRelative'; Transcript = `$false }
    Steps = @{ $steps }
    Startup = @{ MinimizeWindows = `$false; WatchMaintenance = `$false; CloseAfterSeconds = 0; AutoStartSummary = `$false }
    Timer = @{ LogCompletedSessions = `$false }
    Maintenance = @{ Docker = `$false; Ollama = `$false; Copilot = `$false; Windows = `$false; Defender = `$false }
    EndOfDay = @{ OfferDockerStop = `$false; OfferOllamaStop = `$false; OfferShutdown = `$false; QuitTrayApps = `$false }
}
"@
    [IO.File]::WriteAllText($Path, $text)
}
