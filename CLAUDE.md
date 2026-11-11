# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Everyday Button is a personal Windows desktop automation tool, written in PowerShell with small C# helpers. It has two entry points:

- **Start of day** (`start-of-day.bat` → `Start-Workday.ps1`): opens and arranges apps, prepares the daily task file, and launches a dashboard, a focus timer and background maintenance.
- **End of day** (`end-of-day.bat` → `End-Session.ps1`): a Windows Forms window that walks through closing apps, preparing the next workday and shutting down, with a separate confirmation for each step.

It targets **Windows PowerShell 5.1** (`%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe`), not just pwsh 7. Keep code 5.1-compatible: no `??`, no ternary, no `&&` pipeline chains. UI scripts must run with `-STA`.

`README.md` is the detailed behaviour spec. `Next_Steps.md` holds the roadmap and **unimplemented** sketches; it is not supported code. User-facing changes are recorded under `## Unreleased` in `CHANGELOG.md`.

## Commands

Run from the repo root in Windows PowerShell.

```powershell
# All tests (Pester 3.4 is installed; the runner launches each suite in its own powershell.exe -STA process)
Invoke-Pester

# One suite (each tests\*.Checks.ps1 is a standalone script that throws on failure, exit code != 0)
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\Next-Day.Checks.ps1

# Optional live Ollama test (real local inference, synthetic data; not part of Invoke-Pester)
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\Intelligence.Live.Checks.ps1

# Run the app
.\start-of-day.bat [-ConfigPath .\profiles\focus.psd1] [-Maintenance]
.\end-of-day.bat   [-ConfigPath .\profiles\focus.psd1]
powershell.exe -NoProfile -STA -File .\Workday-Tools.ps1 -Mode Timer|Dashboard

# Fictional "yesterday" data and demo buttons under %LOCALAPPDATA%\EverydayButton\demo
.\New-WorkdayDemo.ps1
```

There is no build step or linter. The `.cs` files are compiled at runtime with `Add-Type -Path`.

The suite list in `tests\Workday.Tests.ps1` is hard-coded. A new `*.Checks.ps1` must be added there too. UI/native suites share the real desktop, so they must run sequentially.

## Architecture

**Libraries are dot-sourced; there are no modules.** Every script is either a library (functions only) or an entry point guarded by `if ($MyInvocation.InvocationName -ne '.') { ... }`. That guard lets tests and other scripts dot-source an entry point (for example `. .\Start-Workday.ps1`) to get its functions without running it. Keep new entry points to this pattern. The dependency chain is roughly:

`Workday-Config` ← `Workday-Core` ← `Workday-Planning` / `Workday-Desktop` (+ `Workday-Desktop.cs`) ← `Start-Workday` / `End-Session` / `Workday-Tools`

**Configuration is strict.** `Workday-Config.ps1` loads `workday.config.psd1`, then deep-merges a profile (`profiles\*.psd1`, partial overrides) into it. `Test-WorkdayConfigurationKeys` holds a hard-coded list of every section and key, and any unknown or missing key throws. Adding a setting therefore means updating **both** that list and `workday.config.psd1`. Code reads settings with `Get-WorkdayConfiguration` after `Initialize-WorkdayConfiguration -Path`.

**Step engine.** Startup is an ordered list of `@{ Key; Name; Action }` in `Invoke-Workday`. Each step runs through `Invoke-WorkdayStep` (`Workday-Core.ps1`), which is gated by `Steps.<Key>` in the config. It records a structured result (Ready / Skipped / Warning / Failed, message, duration) to a CSV and a progress file under `%LOCALAPPDATA%\EverydayButton`. A failed step does not stop later steps. Actions return `New-WorkdayActionResult` to report Skipped or Warning. The console summary and the dashboard both consume the same results; extend that result stream rather than duplicating step logic.

**Separate processes.** Long-running or UI pieces run in their own `powershell.exe` processes, each with a named mutex as a single-instance guard (`Get-WorkdayMutexName`, scoped per profile):
- `Workday-Tools.ps1 -Mode Timer|Dashboard`: Windows Forms windows.
- `Workday-Maintenance.ps1`: background update checks.
- `Workday-SummaryWorker.ps1`: the Ollama helper. It talks to the UI through JSON files (`-InputPath` / `-OutputPath`).
- `Workday-Calendar.ps1`: a bounded classic-Outlook COM read with a timeout.

**Planning files** (`Workday-Planning.ps1`, `Workday-NextDay.ps1`) are plain-text daily task files under `%OneDriveCommercial%\Documents\3. PLANNING\<year>\YYYYMMDD - day tasks.txt`. Unfinished items (`[ ]`) carry over; `[x]` and `[-]` do not. The parser relies on markers such as `[meetings:start]`/`[meetings:end]`, `[backlog:reviewed]`, `[planned:yyyy-MM-dd]` and `[meeting:...]`, so preserve that format.

**Local AI** (`Workday-Intelligence.ps1`) only talks to `http://127.0.0.1:11434`. It verifies that the model is installed, never downloads models, rejects redirects, and requires the user to review sources before generating. Email bodies are opt-in.

## Safety invariants

These are deliberate. The tests check them, and changes should not weaken them:
- No elevation requests, no Windows Update installs, no forced closes. Closing uses window-close requests one at a time, and `shutdown /s` is sent without `/f`.
- Stopping processes is limited to the current user's own session, verified by owner SID and PID. The procedure's own console, host and ancestry are protected.
- Running apps are reused, not restarted. Docker and Ollama installs happen only in explicit `-Maintenance` mode.
- Task-file writes never silently overwrite. They detect files open in Notepad++, abort on changed sources, and never modify source-day files.

## Testing conventions

`tests\Test-Helpers.ps1` provides `New-WorkdayTestFixture`. It redirects OneDrive and the data root to a temp folder through the `EVERYDAY_BUTTON_TEST_ONEDRIVE` / `EVERYDAY_BUTTON_TEST_DATA` environment variables. It also provides `Write-IsolatedWorkdayProfile`, which writes an all-steps-disabled profile for entry-point tests. Suites use local `Assert` / `Assert-Throws` helpers rather than Pester syntax, and mock Outlook and Ollama. Tests must never touch the real planning folder, audio, apps or updates.
