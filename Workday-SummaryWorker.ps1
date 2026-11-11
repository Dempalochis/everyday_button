param(
    [ValidateSet('Sources', 'Generate')][string]$Operation,
    [string]$ConfigPath,
    [string]$InputPath,
    [string]$OutputPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Workday-Core.ps1"
. "$PSScriptRoot\Workday-Planning.ps1"
. "$PSScriptRoot\Workday-Intelligence.ps1"
try {
    Initialize-WorkdayConfiguration -Path $ConfigPath
    $data = Get-Content -LiteralPath $InputPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $date = [datetime]::ParseExact($data.Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $result = if ($Operation -eq 'Sources') {
        @{ Sources = @(Get-WorkdaySummarySources -Date $date -CheckpointPath "$OutputPath.partial") }
    } else {
        @{ Draft = Invoke-WorkdayLocalSummary -Sources @($data.Sources) -Date $date -Purpose $data.Purpose }
    }
    Write-WorkdaySummaryJson -Path $OutputPath -Value $result
}
catch {
    Write-WorkdaySummaryJson -Path $OutputPath -Value @{ Error = $_.Exception.Message }
    exit 1
}
