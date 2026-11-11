# Formats PowerShell files with Invoke-Formatter and the repo's shared PSScriptAnalyzerFormatting.psd1.
# Hook mode (no args): reads the Claude Code PostToolUse JSON from stdin and formats tool_input.file_path.
# Manual mode: pass one or more paths.
# Never fails the edit: every problem prints a note to stderr and exits 0.
# Writes only when the content changes, and keeps each file's encoding (UTF-8 with or without BOM)
# and line-ending style (CRLF or LF). Windows PowerShell 5.1 reads BOM-less non-ASCII files as ANSI,
# so a BOM-less file that gains non-ASCII text is reported instead of silently re-encoded.
param([string[]]$Path)
$ErrorActionPreference = 'Stop'

function Write-FormatNote([string]$Message) { [Console]::Error.WriteLine("format-ps: $Message") }

try {
    if (-not $Path) {
        $raw = [Console]::In.ReadToEnd()
        if (-not $raw) { exit 0 }
        $payload = $raw | ConvertFrom-Json
        $Path = @($payload.tool_input.file_path)
    }

    $targets = @($Path | Where-Object { $_ -and $_ -match '\.(ps1|psm1)$' -and (Test-Path -LiteralPath $_ -PathType Leaf) })
    if (-not $targets) { exit 0 }

    $analyzer = Get-Module -ListAvailable PSScriptAnalyzer | Sort-Object Version -Descending | Select-Object -First 1
    if (-not $analyzer) {
        Write-FormatNote 'PSScriptAnalyzer is not installed; file left unformatted. Install-Module PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser'
        exit 0
    }
    Import-Module $analyzer

    $settings = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'PSScriptAnalyzerFormatting.psd1'
    if (-not (Test-Path -LiteralPath $settings)) {
        Write-FormatNote "Shared settings not found at $settings; file left unformatted."
        exit 0
    }

    foreach ($file in $targets) {
        try {
            $full = (Resolve-Path -LiteralPath $file).Path
            $bytes = [IO.File]::ReadAllBytes($full)
            $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
            $encoding = New-Object Text.UTF8Encoding($hasBom)
            $offset = 0
            if ($hasBom) { $offset = 3 }
            $source = $encoding.GetString($bytes, $offset, $bytes.Length - $offset)
            $crlf = $source.Contains("`r`n") -or -not $source.Contains("`n")

            $formatted = (Invoke-Formatter -ScriptDefinition $source -Settings $settings) -replace "`r`n", "`n"
            if ($crlf) { $formatted = $formatted -replace "`n", "`r`n" }
            if ($formatted -ceq $source) { continue }

            if (-not $hasBom -and $formatted -match '[^\x00-\x7F]') {
                Write-FormatNote "$file has non-ASCII text but no BOM; Windows PowerShell 5.1 will misread it. Save it as UTF-8 with BOM."
            }
            [IO.File]::WriteAllText($full, $formatted, $encoding)
        } catch {
            Write-FormatNote "Could not format ${file}: $($_.Exception.Message)"
        }
    }
} catch {
    Write-FormatNote "Skipped: $($_.Exception.Message)"
}
exit 0
