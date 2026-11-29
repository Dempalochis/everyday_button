# CLAUDE.md

## What this app does

Everyday Button is a personal Windows desktop automation tool, written in PowerShell with small C# helpers.
- **Start of day** (`start-of-day.bat` → `Start-Workday.ps1`): opens and arranges apps, prepares the daily task file, and launches a dashboard, a focus timer and background maintenance.
- **End of day** (`end-of-day.bat` → `End-Session.ps1`): a Windows Forms window that closes apps, prepares the next workday and shuts down, with a separate confirmation for each step.
- `README.md` is the detailed behaviour spec. `Next_Steps.md` is a roadmap of **unimplemented** sketches, not supported code.

## Project structure

- `Start-Workday.ps1`, `End-Session.ps1`, `Workday-Tools.ps1` (`-Mode Timer|Dashboard`), `New-WorkdayDemo.ps1`: entry points.
- `Workday-Config.ps1` ← `Workday-Core.ps1` ← `Workday-Planning` / `Workday-NextDay` / `Workday-Desktop` / `Workday-System` / `Workday-Intelligence` / `Workday-EndSession` ...: dot-sourced libraries.
- `Workday-Maintenance.ps1`, `Workday-SummaryWorker.ps1`, `Workday-Calendar.ps1`: helper processes.
- `Workday-Desktop.cs`, `Workday-Audio.cs`: C# compiled at runtime with `Add-Type -Path`. There is no build step.
- `workday.config.psd1`: base config. `profiles\*.psd1`: partial overrides. `templates\daily-tasks.txt`: task-file template.
- `tests\Workday.Tests.ps1`: the Pester runner. `tests\*.Checks.ps1`: standalone suites. `tests\Test-Helpers.ps1`: fixtures.
- `.github\workflows\ci.yml`: lint, format check and tests on `windows-latest` (the required check).
- `.github\workflows\native-tests.yml`: the full suite on the self-hosted runner (a real PC with audio and a desktop). Runs on push to `main` and on demand: `gh workflow run native-tests.yml --ref <branch>`. It fails if the Core Audio check was skipped.

## Setup

```powershell
# Lint dependency, same version as CI (installs for pwsh 7; lint runs under pwsh)
Install-Module PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser
```
Pester 3.4.0 ships with Windows PowerShell. Nothing else is needed for tests.

## Run

```powershell
.\start-of-day.bat [-ConfigPath .\profiles\focus.psd1] [-Maintenance]
.\end-of-day.bat   [-ConfigPath .\profiles\focus.psd1]
powershell.exe -NoProfile -STA -File .\Workday-Tools.ps1 -Mode Timer      # or -Mode Dashboard
.\New-WorkdayDemo.ps1   # fictional "yesterday" data and demo buttons under %LOCALAPPDATA%\EverydayButton\demo
```
- These act on the **real** desktop: they open and close apps, mute audio and write to the OneDrive planning folder. For a harmless run, pass `-ConfigPath` a profile written by `Write-IsolatedWorkdayProfile` (`tests\Test-Helpers.ps1`). It disables every step and puts data under `%TEMP%`.
- `-Maintenance` can install Docker/Ollama updates. Don't use it for verification.

## Test

```powershell
Invoke-Pester                     # all suites; CI uses: Import-Module Pester -RequiredVersion 3.4.0; Invoke-Pester -Path .\tests -EnableExit
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\Next-Day.Checks.ps1   # one suite; non-zero exit = failure

# Optional live AI test, not in Invoke-Pester. Needs .\New-WorkdayDemo.ps1 first, and Ollama running with qwen2.5:7b-instruct (or pass -Model)
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\Intelligence.Live.Checks.ps1
```
- The full run takes about 1 minute and works with Pester 3.4 (Windows PowerShell) and Pester 6 (pwsh 7).
- The suite list in `tests\Workday.Tests.ps1` is hard-coded, so add every new `*.Checks.ps1` there. Each suite runs in its own `powershell.exe -STA`. UI/native suites share the real desktop, so never run suites in parallel.
- Suites use local `Assert` / `Assert-Throws` instead of Pester syntax, and mock Outlook and Ollama. `New-WorkdayTestFixture` redirects OneDrive and the data root to temp via `EVERYDAY_BUTTON_TEST_ONEDRIVE` / `EVERYDAY_BUTTON_TEST_DATA`. Tests must never touch the real planning folder, apps or updates, or change audio.

## Lint

```powershell
Invoke-ScriptAnalyzer -Path . -Recurse -Severity Error     # CI fails on any error
Invoke-ScriptAnalyzer -Path . -Recurse -Severity Warning   # reported only; about 350 existing warnings, don't add more
```

## Code style

- Target **Windows PowerShell 5.1**: no `??`, no ternary, no `&&`/`||` chains, no pwsh-7-only cmdlets. UI scripts need `-STA`.
- No modules: libraries are dot-sourced. Entry points wrap their main code in `if ($MyInvocation.InvocationName -ne '.') { ... }` so tests can dot-source them.
- Formatting: `Invoke-Formatter -Settings .\PSScriptAnalyzerFormatting.psd1` (the shared copy of the OTBS preset: 4-space indent, `} catch {`, aligned hashtables). CI fails on unformatted `.ps1`/`.psm1` files. A PostToolUse hook (`.claude/hooks/format-ps.ps1`) formats `.ps1`/`.psm1` after every Edit/Write; it never fails the edit, writes only on change and keeps each file's encoding and line endings. To format by hand: `& .\.claude\hooks\format-ps.ps1 -Path <files>`. Files stay CRLF, ASCII or UTF-8 with BOM.
- `git blame`: the one-time reformat is listed in `.git-blame-ignore-revs`. Run once per clone: `git config blame.ignoreRevsFile .git-blame-ignore-revs`.
- `$ErrorActionPreference = 'Stop'` at the top of entry points.
- Startup steps are `@{ Key; Name; Action }` run through `Invoke-WorkdayStep`. Actions return `New-WorkdayActionResult` (Ready/Skipped/Warning/Failed). Extend that result stream; don't duplicate step logic.
- Record user-facing changes under `## Unreleased` in `CHANGELOG.md`.

## Architecture notes

- **Strict config.** `Test-WorkdayConfigurationKeys` (`Workday-Config.ps1`) hard-codes every section and key, and an unknown or missing key throws. A new setting needs both that list and `workday.config.psd1`.
- **Per-PC settings.** `%LOCALAPPDATA%\EverydayButton\local-settings.json` (JSON, same keys) merges between the base config and a `-ConfigPath` profile. Machine-specific choices (`Apps.Assistant`, `Apps.Music`, ...) go there, not in the repo. `EVERYDAY_BUTTON_LOCAL_SETTINGS` overrides its path; `New-WorkdayTestFixture` points it into the temp fixture so tests never read the real file.
- **Separate processes.** The timer, dashboard, maintenance, Ollama worker (JSON files via `-InputPath`/`-OutputPath`) and the Outlook calendar read each run in their own `powershell.exe`, guarded by a named mutex (`Get-WorkdayMutexName`, scoped per profile).
- **Planning files** live at `%OneDriveCommercial%\Documents\3. PLANNING\<year>\YYYYMMDD - day tasks.txt`. `[ ]` items carry over; `[x]`/`[-]` don't. Preserve the `[meetings:start]`/`[meetings:end]`, `[backlog:reviewed]`, `[planned:yyyy-MM-dd]` and `[meeting:...]` markers.
- **Local AI** (`Workday-Intelligence.ps1`) only calls `http://127.0.0.1:11434`. It never downloads models, rejects redirects and requires source review. Email bodies are opt-in.

## Safety invariants (tested; don't weaken)

- No elevation, no Windows Update installs, no forced closes. Windows are closed by close requests, one at a time. `shutdown /s` is sent without `/f`.
- Processes are stopped only in the current user's session, verified by owner SID and PID. The procedure's own console, host and ancestry are protected.
- Running apps are reused, not restarted. Docker/Ollama installs only happen with `-Maintenance`.
- Task-file writes never silently overwrite. They detect files open in Notepad++, abort on changed sources and never modify source-day files.

## Gotchas

- **Audio device required.** `Workflow-Upgrade.Checks.ps1` reads the default playback volume through Core Audio (`Workday-Audio.cs`), read-only. If **no playback device exists**, it skips only that assertion: the COM error must be `E_NOTFOUND` (`0x80070490`). Every other error still fails. That covers hosted CI runners. There is no CI env-var check, and on a machine with audio the check must run.
- **The skip is invisible.** It prints from the child process, and Pester discards that output, so Pester always reports `Skipped: 0`. To see it, run `tests\Workflow-Upgrade.Checks.ps1` directly; `native-tests.yml` does that and fails on the skip message, so keep that message text in sync.
- **The self-hosted runner needs an interactive desktop.** Start it with `run.cmd` while logged in, not as a Windows service (session 0 has no desktop, and the job fails fast). While a job runs, the UI suites take over that PC's desktop.
- **pwsh 7 → cmd → powershell.exe breaks module loading.** Launching a `.bat` (or `Start-Process powershell.exe`) from a pwsh 7 shell leaks pwsh 7's `PSModulePath`, and 5.1 then fails with `Import-PowerShellDataFile ... not recognized`. Claude's PowerShell tool is pwsh 7. Call `powershell.exe -File ...` directly, or clear the variable first: `$env:PSModulePath = $null`. Double-clicking and cmd are unaffected.
- From PowerShell, `.bat` files need the `.\` prefix (`.\start-of-day.bat`), including inside `cmd /c`.
- PSScriptAnalyzer installed from pwsh 7 isn't visible to Windows PowerShell 5.1. Run lint in pwsh, as CI does.
