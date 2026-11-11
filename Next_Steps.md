# Everyday Button – Next Steps

Ideas for the next versions of Everyday Button, collected November 2026.
Sections are roughly in priority order, and later features reuse data from earlier ones.
Mark items `[x]` as they're done.

Implemented settings and usage are documented in `README.md`. The default and
Focus profiles use configurable monitor/grid layouts; maintenance runs separately
from the workspace, with its actions serialized in the background process.

Completion review, 10 November 2026: **22 implemented items are checked; 31 remain
unchecked**, including partially implemented and optional ideas. Code sketches
do not count as completed features. Git initialization alone does not complete
the changelog/first-commit item, and existing task review does not complete the
guided achievement-note prompt.

Some remaining items require company-policy approval, credentials, installed
third-party tools, or physical hardware. Keep those requirements visible rather
than marking an integration tested based only on mocked checks.

Latest manual-feedback implementation: the dashboard now shows startup/waiting
time, completion/errors and maintenance status; both interfaces have reviewed
Ollama summary panels; startup opens the Copilot desktop app; and end of day has
a separately confirmed terminal-close selection protecting its own host.
Yesterday demo fixtures/buttons are available without changing real Outlook or
planning data. All ten regression suites and both live synthetic summary tests
passed on 10 November 2026. Real Outlook permissions, Copilot app availability
and user-terminal closure still need manual verification. See `README.md` for
usage and AI accuracy/privacy limits.

---

## 1. Fix before it breaks

- [x] **Derive the planning year from the date.** The planning path ends in `\2026` and the folder must already exist, so the button will fail or write to the wrong folder from 1 January 2027. Build the path from the OneDrive variable instead of the hard-coded user path. Keep the check that the root folder exists, so typos are still caught, but create the year subfolder automatically.

  ```powershell
  $PlanningRoot   = Join-Path $env:OneDriveCommercial 'Documents\3. PLANNING'
  $PlanningFolder = Join-Path $PlanningRoot (Get-Date -Format 'yyyy')
  if (-not (Test-Path $PlanningFolder)) {
      New-Item -ItemType Directory -Path $PlanningFolder | Out-Null
  }
  ```

- [x] **Mute instead of setting the volume to zero.** Muting through Core Audio keeps the previous level, so one keypress restores it.
- [x] **Add layout profiles per monitor setup.** Thirds on a laptop screen are too narrow, and the "foreground window" monitor at launch is usually the desktop, so the choice can be arbitrary. Choose the layout by monitor count, or prefer a configured monitor.

## 2. Make startup faster

- [x] **Launch working apps first.** Open the dashboard, Outlook and Firefox early, then prepare tasks while the calendar is read in the background. The task file opens after the meeting-header refresh, which currently follows Docker/Ollama startup. Maintenance runs in a separate process alongside the workspace; its individual checks/updates are serialized.
- [x] **Throttle Docker and Ollama updates.** Check weekly instead of daily, using a state file with a last-checked timestamp. This also avoids a Docker update breaking things on a workday morning.
- [x] **Measure every step.** Log each step's duration to a CSV file and show the total startup time on the welcome screen.
- [x] **Auto-close the welcome screen on success.** Keep it open only when a step failed.
- [x] **Work offline gracefully.** Detect when there's no network, skip the network-dependent steps, and report "rerun when online" instead of erroring. Offline/limited connectivity skips maintenance and remote Ollama without updating success timestamps. Unknown connectivity is reported and normal command errors remain visible; `Maintenance.SkipWhenOffline` provides a corporate-network override.

## 3. Make it easier to grow

- [x] **Add a config file** (`workday.config.psd1`). It holds paths, the playlist URL, layouts and an on/off switch per step. Per-project profiles then become alternate config files.
- [x] **Give every step the same shape.** Each step returns a name, status, message and duration, and the main script runs through a list of steps. Adding a feature then means adding one entry.
- [ ] **Use Git version control** with a short `CHANGELOG.md`. Git is initialized locally and the changelog exists; the first local commit remains. No remote push is authorized.
- [x] **Move tests to Pester.** The `.Tests.ps1` naming already matches Pester conventions, so one `Invoke-Pester` call could run all suites.
- [x] **Add a log file** with `Start-Transcript`, so failures can be reviewed after the welcome screen closes.
- [x] **Add task templates.** `templates\daily-tasks.txt` provides date, weekday, profile, and unfinished-task placeholders.
- [x] **Add per-project profiles.** Default settings and the Focus override support different step switches, layouts, templates, and planning roots without editing scripts.

## 4. Daily planning (highest value)

- [x] **Carry over unfinished tasks** from the most recent previous task file, not just yesterday's, so weekends and holidays work. Use a `[ ]` / `[x]` convention.
- [ ] **Add a catch-up mode after time off.** Gather open tasks from the last N task files at once.
- [ ] **Count carry-overs.** Track how many days each task has been rolled forward and flag anything carried 3+ days, since those are likely the tasks being avoided.
- [x] **Put today's meetings at the top of the task file**, read from classic Outlook through COM. Handle recurring meetings (the secretGeek gist shows how). New Outlook has no COM support, so this depends on classic Outlook.

## 5. End-Workday button (shutdown ritual)

- [ ] **Plan tomorrow's first task.** Ask for it and write it at the top of tomorrow's task file, so the morning button opens straight to it.
- [ ] **Review the day.** Mark what got done, prepare tomorrow's carry-over, and add a one-line note of what was achieved. Task review, confirmed next-weekday carry-over and a reviewed local-model reflection are implemented; a guided editable achievement-note prompt and confirmed write-back remain (section 8).
- [x] **Free up resources.** Stop Docker Desktop and Ollama to free memory.
- [x] **Log the day's timer sessions** in the task file.
- [ ] *(If commuting by train)* **Show the next departures and delays.** A free key from the NS API portal gives access to this travel information.
- [ ] **Close with a fixed "Shutdown complete" message** as a clear end-of-day signal.

## 6. Time and focus

- [ ] **Log work hours from lock and unlock.** Task Scheduler can trigger on workstation lock and unlock. Append the timestamps to a CSV to get your start time on the welcome screen and weekly hours for timesheets.
- [ ] **Auto-pause the timer** when the screen is locked.
- [ ] **Make the timer calendar-aware.** When Start is clicked, cap the block at the next meeting, for example "ends 10:55, standup at 11:00".
- [x] **Alert visibly when the timer expires.** Use a toast notification (BurntToast module) or the built-in Windows Forms balloon if module installs are blocked. The button mutes audio, so sound alone won't work. Implemented with window/taskbar flashing, without an extra module.
- [x] **Log completed focus blocks** in the day's task file.
- [ ] **Add a focus mode using Windows Focus**, which turns on Do Not Disturb and hides taskbar badges and flashing. Avoid registry hacks that restart shell processes, since they're unsupported and fragile.
- [ ] *(Optional)* **Add break reminders**, either built into the timer or through Stretchly.

## 7. Copilot CLI sessions

The CLI already has a session dashboard built in: the sidebar (`←` with an empty prompt), the Sessions tab (`Tab` or `/session`, searchable, full history including cloud sessions) and the `/resume` picker (`s` cycles the sort order). What's missing is opening it from one place and landing in the right project folder.

- [ ] **Add a resume launcher** (`Resume-Copilot.ps1` + `copilot-sessions.bat`). It lists recent sessions with name, folder and last-used time from `~/.copilot/session-state/<id>/workspace.yaml`, switches to the chosen session's original folder, and runs `copilot --resume=<id>`. It falls back to `copilot --resume` when no session files are found. Sketch in the appendix.
- [ ] **Open the launcher from the morning button**, but only after the background Copilot update job has finished, so the CLI isn't started while it's being updated. Skip it when Copilot is already running.
- [ ] **Name sessions** with `copilot --name "..."` or `/rename`, so the launcher list stays readable.
- [ ] **Add a Pester test.** Move the session listing into a function so it can be tested without starting Copilot. Use a temporary `session-state` folder with fake `workspace.yaml` files to cover parsing, sort order, a missing project folder, and the empty-folder fallback.

Caveats:
- `workspace.yaml` isn't a documented format, and the CLI updates often. The fallback to the built-in picker covers breakage.
- Cloud sessions have no local files; open them from the Sessions tab.
- The built-in picker started from an unrelated folder may resume in the launch folder instead of the session's own folder (unverified; check with `!pwd`). The launcher avoids this.

Current choice and alternative tools:
- External session dashboards: ghcp-cli-dashboard runs a local web server (against the design rules), and Microsoft's ghc-cli-dashboard only covers usage.
- GitHub Copilot app: the morning button now opens it with documented `copilot app`. Installation, sign-in and organization enablement still apply. This does not implement the CLI resume launcher above.
- cli-sessions (pip): a ready-made equivalent of the launcher, if maintaining our own isn't worth it.

## 8. Local AI with Ollama

Both interfaces now offer reviewed local briefs/reflections from calendar times/subjects, saved tasks and explicitly selected Outlook emails (unchecked by default). No automatic mailbox scan or task-file insertion is implemented. Synthetic yesterday fixtures and live local-model tests cover both summary types; real-data processing remains user-selected and subject to company policy.

Ground rules for every item below:
- **Local models only.** Summary requests use numeric loopback only, reject cloud-named/backed models through model metadata checks, and disallow HTTP redirects. Starting Ollama at a configured remote endpoint does not authorize sending summaries there.
- **No downloads.** Check that the model is installed via `/api/tags` and report "model not installed"; the button doesn't download models.
- **Structured output.** Pass a JSON schema in `format` and use temperature 0; validate responses rather than assuming deterministic output.
- **Background only.** Use a bounded helper and show waiting seconds. Optional summary failures appear in their own panel without failing workspace startup; the configured inference timeout defaults to 120 seconds.
- **Drafts only.** Current output stays in the interface; future persistence requires review and confirmation. Never automatically edit existing work, send mail or commit. Exact calendar context is shown separately because model drafts can misstate attendance or completion.
- **Config.** Model name, enabled features, timeouts and project folders for the git check go in `workday.config.psd1`.
- **Plain code first.** Where the format is fixed, like `[ ]` / `[x]` carry-over, code beats a model.
- **Tests.** Mock the model in the Pester suites; real model calls only in an optional native test.

- [x] **Add a shared local-model helper** with cloud guards, installed-model check, timeout and structured-output validation. Implemented as `Invoke-WorkdayLocalSummary` with a bounded background worker and reviewed source-selection UI.
- [ ] **Generate a morning brief.** Summarize overnight unread email and extract action items into a short block at the top of the task file.
  - Partial: the dashboard displays a reviewed brief from selected emails/calendar/tasks; automatic unread-email collection and task-file insertion are deliberately not implemented.
  - Run it in the background after the apps are up.
  - It needs a model downloaded, which the button currently doesn't do.
  - Check TNO's data policy before putting work email into any model, even a local one.
  - It can also use today's meetings (already read for the task file) and the open tasks to suggest what fits in the free blocks.
- [ ] **Draft the day's achievement note** at end of day from today's `[x]` items, for the "Review the day" step in section 5. You confirm or edit it before it's written.
  - Partial: the end-of-day interface now displays a reviewed local reflection. A guided editable achievement note and confirmed write-back remain.
- [ ] **Draft a Friday weekly review** from the week's task files: done, still open, hours logged and meetings.
- [ ] **Summarize uncommitted work** at end of day. Run `git status` and `git diff --stat` in the configured project folders, then show a summary and draft commit messages in the end-of-day checklist. Never commit. This pairs with "Show recent code work" in section 10.
- [ ] **Explain failed steps.** Send only a failed step's error text, then add a likely cause and manual fix to the welcome screen. Never run the fix.
- [ ] **Unload models instead of stopping Ollama**, as a lighter end-of-day option: `ollama stop <model>`, or a request with `keep_alive` set to 0, frees memory but leaves the server running.
- [ ] **Pre-warm the model** once Ollama responds, so the first real request is fast. A long `keep_alive` holds memory all day, which the dashboard will show.
- [ ] *(Low value)* **Tailor the daily tip** to today's tasks, falling back to the built-in tips.

For summaries of Copilot work itself, use Copilot CLI's `/chronicle standup` instead of Ollama.

## 9. Health line and housekeeping

- [x] **Show one read-only health line on the welcome screen**: low disk space, days since the last reboot, and whether a reboot is pending.
- [ ] **Report critical errors** from the System and Application event logs in the last 12 hours.
- [ ] **Clean up Downloads weekly** by archiving or removing files older than 30 days.

## 10. Optional / later

- [ ] **Show recent code work.** If you keep Git repositories, show git-standup output (your commits since the last working day across all repositories) and warn about uncommitted or unpushed work. The Ollama summary in section 8 can build on this.
- [ ] **Try PowerToys Workspaces** for extra layout profiles, such as office and laptop-only. Use it as a supplement: the current code is better at reusing already-running windows.
- [ ] **Try ActivityWatch** for automatic local time tracking. Its REST API could feed a "where today went" summary into End-Workday. It needs install approval on a managed laptop.
- [ ] **Add network-aware profiles** that pick home or office settings from the connected network's name.
- [ ] **Make it a physical button** with a Stream Deck or macro pad: one key each for start, focus, meeting and end of day.

## 11. Reconsider

- **The custom performance dashboard** costs a lot of maintenance for something Task Manager already does. The health line may give most of its value with far less code.
- **`-ExecutionPolicy Bypass`** can be flagged by security tooling on a managed laptop. Check with IT, or sign the scripts.
- **Items from the original ideas list:**
  - Keep: task templates, per-project profiles, the security health summary and resource warnings (all covered above).
  - Drop: the clipboard-history, voice-typing and Snipping Tool shortcuts, which are already one keystroke away.
  - Replace the Do Not Disturb settings shortcut with Windows Focus.

---

## Suggested build order

1. Fix the year folder (before 1 January 2027)
2. Config file and uniform step shape
3. Task carry-over and today's meetings
4. End-Workday button
5. Copilot resume launcher (small and independent)
6. Lock/unlock hours log
7. Calendar-aware timer
8. Ollama helper, then the morning brief and end-of-day drafts

---

## Appendix: code sketches

### Copilot resume launcher

```powershell
# Resume-Copilot.ps1
# Lists Copilot CLI sessions and resumes the chosen one in its original folder.
param([int]$Top = 20)

$copilotHome = if ($env:COPILOT_HOME) { $env:COPILOT_HOME } else { Join-Path $env:USERPROFILE '.copilot' }
$stateDir    = Join-Path $copilotHome 'session-state'

$sessions = @(Get-ChildItem $stateDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $yaml = Join-Path $_.FullName 'workspace.yaml'
    if (-not (Test-Path -LiteralPath $yaml)) { return }
    $f = @{}
    foreach ($line in Get-Content -LiteralPath $yaml) {
        if ($line -match '^(id|cwd|name):\s*(.*)$') { $f[$Matches[1]] = $Matches[2].Trim().Trim('"', "'") }
    }
    $events = Join-Path $_.FullName 'events.jsonl'
    $ref    = if (Test-Path -LiteralPath $events) { $events } else { $yaml }
    [pscustomobject]@{
        LastUsed = (Get-Item -LiteralPath $ref).LastWriteTime
        Name     = if ($f.name) { $f.name } else { '(untitled)' }
        Folder   = $f.cwd
        Id       = if ($f.id) { $f.id } else { $_.Name }
    }
} | Sort-Object LastUsed -Descending | Select-Object -First $Top)

# Session format changed or nothing found: fall back to the built-in picker.
if ($sessions.Count -eq 0) { copilot --resume; return }

for ($i = 0; $i -lt $sessions.Count; $i++) {
    $s = $sessions[$i]
    $missing = if ($s.Folder -and (Test-Path -LiteralPath $s.Folder)) { '' } else { '  [folder missing]' }
    '{0,2}  {1:dd-MM HH:mm}  {2,-35}  {3}{4}' -f ($i + 1), $s.LastUsed, $s.Name, $s.Folder, $missing
}

$choice = Read-Host "`nResume which session? (number, Enter = built-in picker)"
if (-not $choice) { copilot --resume; return }
if ($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $sessions.Count) {
    Write-Host 'Invalid choice.'; return
}

$pick = $sessions[[int]$choice - 1]
if ($pick.Folder -and (Test-Path -LiteralPath $pick.Folder)) {
    Set-Location -LiteralPath $pick.Folder
} else {
    Write-Warning "Original folder not found; resuming in $PWD instead."
}
copilot --resume="$($pick.Id)"
```

```bat
@echo off
rem copilot-sessions.bat (keep next to Resume-Copilot.ps1)
start "Copilot sessions" /D "%USERPROFILE%" powershell.exe -NoProfile -ExecutionPolicy Bypass -NoExit -File "%~dp0Resume-Copilot.ps1"
```

### Ollama helper

```powershell
# Reuses the existing Ollama URL logic ($OllamaBaseUrl); $LlmModel comes from workday.config.psd1.
function Invoke-LocalLlm {
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [hashtable]$Schema,                  # optional JSON schema -> parsed object
        [string]$Model = $LlmModel,
        [int]$TimeoutSec = 60
    )
    if ($Model -like '*-cloud') { throw "Cloud model '$Model' refused: work notes stay local." }

    $body = @{
        model      = $Model
        messages   = @(@{ role = 'user'; content = $Prompt })
        stream     = $false
        keep_alive = '30m'
        options    = @{ temperature = 0 }
    }
    if ($Schema) { $body.format = $Schema }

    $bytes = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 10))
    $resp  = Invoke-RestMethod -Uri "$OllamaBaseUrl/api/chat" -Method Post `
             -ContentType 'application/json; charset=utf-8' -Body $bytes -TimeoutSec $TimeoutSec

    if ($Schema) { $resp.message.content | ConvertFrom-Json } else { $resp.message.content }
}

# Example: draft the day's achievement note from today's [x] items
# ($TodayTaskFile = path of today's task file)
$done = @(Get-Content -LiteralPath $TodayTaskFile) -match '^\s*\[x\]'
if ($done) {
    $note = Invoke-LocalLlm -TimeoutSec 30 -Prompt @"
Write one plain sentence of at most 20 words summarising what was achieved today.
Use only the completed tasks below; do not add anything.

$($done -join "`n")
"@
}
```

---

## References

- [secretGeek – Grab your agenda from Outlook as plain text](https://secretgeek.net/ps_outlook) and [the gist](https://gist.github.com/secretGeek/3adcc10d27ca0cb4e6e24fce94599749)
- [Obsidian Task Rollover plugin (carry-over and catch-up ideas)](https://community.obsidian.md/plugins/task-rollover)
- [Todoist – How productive people end the workday](https://todoist.com/inspiration/how-exceptionally-productive-people-end-the-workday/)
- [Sunsama – The shutdown ritual](https://sunsama.com/blog/the-shutdown-ritual)
- [Microsoft – Task Scheduler triggers, including lock/unlock](https://technet.microsoft.com/library/cc748841.aspx)
- [Logging work time with lock/unlock scheduled tasks](https://guidingtechab.pages.dev/posts/how-to-keep-track-of-when-you-work-using-a-scheduled-task)
- [BurntToast – PowerShell toast notifications](https://github.com/windos/burnttoast)
- [Microsoft – Focus in Windows](https://support.microsoft.com/en-US/Windows/Experience/Focus-stay-on-task-without-distractions-in-windows)
- [How-To Geek – Automatic meeting mode on Windows 11](https://tech.yahoo.com/computing/articles/set-automatic-meeting-mode-windows-190016274.html)
- [GitHub Docs – Working with multiple Copilot CLI sessions](https://docs.github.com/en/copilot/how-tos/copilot-cli/use-copilot-cli/work-with-multiple-sessions)
- [GitHub Docs – Using Copilot CLI session data (/chronicle, resume)](https://docs.github.com/en/copilot/how-tos/copilot-cli/use-copilot-cli/chronicle)
- [copilot-cli issue #1467 – per-folder resume via workspace.yaml](https://github.com/github/copilot-cli/issues/1467)
- [cli-sessions – list and resume CLI sessions](https://github.com/pavbyte/cli-sessions)
- [Ollama – Structured outputs](https://docs.ollama.com/capabilities/structured-outputs.md)
- [n8n – Email triage and morning digest with local Ollama](https://n8n.io/workflows/15913)
- [Local AI morning email summary with Ollama](https://sturbull.github.io/posts/automation/local_email_summary_ai.html)
- [Asian Efficiency – Automating the weekly review with AI](https://www.asianefficiency.com/productivity/automate-weekly-review-ai/)
- [NS API portal](https://apiportal.ns.nl/)
- [git-standup](https://github.com/nilbuild/git-standup)
- [PowerToys Workspaces guide](https://www.windowscentral.com/microsoft/windows-11/how-to-automate-your-desktop-layout-with-powertoys-workspaces-on-windows-11)
- [ActivityWatch](https://activitywatch.net)
- [Stretchly](https://github.com/hovancik/stretchly)
- [Morning IT checklist (event-log errors)](https://slicker.me/powershell/morning-it-checklist.html)
- [Offline-aware morning script (Ubuntu example)](https://levelup.gitconnected.com/how-i-automated-my-entire-ubuntu-developer-workflow-as-an-android-engineer-using-linux-df9615ae2121)
- [Elgato – Being more productive with Stream Deck](https://www.elgato.com/de/en/explorer/products/stream-deck/how-to-be-more-productive-with-stream-deck/)