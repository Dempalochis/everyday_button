# Formats PowerShell files with PSScriptAnalyzer's Invoke-Formatter (CodeFormattingOTBS).
# Hook mode (no args): reads the Claude Code hook JSON from stdin and formats tool_input.file_path.
# Bulk mode: pass one or more paths.
# Keeps CRLF line endings; writes UTF-8 without BOM, or with BOM if the file has non-ASCII text
# (Windows PowerShell 5.1 reads BOM-less files as ANSI).
param([string[]]$Path)
$ErrorActionPreference = 'Stop'

if (-not $Path) {
    $payload = [Console]::In.ReadToEnd() | ConvertFrom-Json
    $Path = @($payload.tool_input.file_path)
}

$targets = @($Path | Where-Object { $_ -and $_ -match '\.(ps1|psm1)$' -and (Test-Path -LiteralPath $_ -PathType Leaf) })
if (-not $targets) { exit 0 }

if (-not (Get-Module -ListAvailable PSScriptAnalyzer)) {
    [Console]::Error.WriteLine('format-ps: PSScriptAnalyzer is not installed; skipping format.')
    exit 0
}
Import-Module PSScriptAnalyzer

foreach ($file in $targets) {
    $full = (Resolve-Path -LiteralPath $file).Path
    $source = [IO.File]::ReadAllText($full)
    $formatted = Invoke-Formatter -ScriptDefinition $source -Settings CodeFormattingOTBS
    $formatted = ($formatted -replace "`r`n", "`n") -replace "`n", "`r`n"
    if ($formatted -ceq $source) { continue }
    $bom = $formatted -match '[^\x00-\x7F]'
    [IO.File]::WriteAllText($full, $formatted, [Text.UTF8Encoding]::new($bom))
}
