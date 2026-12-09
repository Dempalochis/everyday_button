# Changelog

## Unreleased

### Fixed

- `start-of-day.bat` and `end-of-day.bat` (and the demo buttons that call them) now work
  when launched from PowerShell 7: they clear the inherited `PSModulePath` so Windows
  PowerShell 5.1 loads its own modules.
- `New-WorkdayDemo.ps1` refreshes its demo profile and buttons when they are outdated
  (for example after the `Steps.Music`/`Steps.Assistant` rename); demo data is still kept.

### Changed

- **Breaking for custom profiles:** `Steps.Firefox` is now `Steps.Music` and
  `Steps.CopilotApp` is now `Steps.Assistant`; layout slots use `App = 'Music'` and
  `App = 'Assistant'` without `ProcessNames`.

### Added

- `buttons\power\deep_shutdown.bat` and `deep_restart.bat`: ask every app to close
  normally, then shut down completely (skipping Fast Startup, so the next start is a
  cold boot) or restart. Both give 5 seconds to cancel and never force apps closed.
- `buttons\` folder of standalone quick-action `.bat` files, grouped as backup,
  cleanup, docker, network, power, productivity and system, each with a README.
  They run on their own and are not part of the start/end-of-day steps. A few ask
  for administrator rights through a Windows prompt (restore point, IP renew, Wi-Fi
  repair), and destructive ones ask **Y/N** first.
- First-run task-folder picker: the folder chosen once per PC (work OneDrive, Dropbox
  or any folder) becomes the planning root, saved as `Planning.Root` in
  `local-settings.json`. Cancel, unwritable folders, folders inside the project and a
  missing saved folder are explicit errors; nothing is recreated or written elsewhere.
  `-ChooseTaskFolder` on both buttons changes it. A standalone timer without a saved
  folder logs to CSV only.
- Per-PC settings in `%LOCALAPPDATA%\EverydayButton\local-settings.json` (plain JSON,
  same keys as `workday.config.psd1`). A `-ConfigPath` profile still wins.
- `Apps.Assistant` (`Copilot`, `Claude` or `None`) chooses the assistant desktop app
  that startup opens, places and keeps visible. Claude is started from its standalone
  install or the Microsoft Store app.
- `Apps.Music` (`FirefoxWeb`, `SpotifyApp` or `None`). `SpotifyApp` opens the playlist
  in the Spotify desktop app instead of the Firefox web player.
- PCs with only new Outlook: startup opens new Outlook, and the meeting steps are
  Skipped with an explanation instead of failing.
- Optional focus-timer end-time shortcuts for the next meeting and the fixed
  12:00-13:00 lunch break. Outlook options refresh in the background; custom
  durations remain available, and paused shortcut blocks keep their deadline
  without counting paused time as focus.
- Adjustable focus-timer minutes with an explicit paused reset. Expiry restores
  the timer above other windows without sound; resetting releases its topmost alert.
- Reviewed next-day planning with grouped unfinished tasks, one-time historical
  recovery, new tasks, optional meeting links, work dates, preview and explicit save.
  The meeting review covers the next 10 weekdays through read-only classic Outlook
  access. Existing plans merge safely with saved notes preserved; source days are
  unchanged, and cancelled or stale reviews never overwrite files.
- Dashboard **All unfinished tasks** tab and consolidated morning carry-over,
  retaining future-dated work alongside current tasks.
- Start-of-day and end-of-day batch buttons with configurable PowerShell steps.
- Year-safe OneDrive planning, templates, unfinished-task carry-over, and classic
  Outlook meetings.
- Configurable desktop layout, volume-preserving mute, application reuse,
  paused focus timer, and a non-admin performance dashboard.
- Focus-session logging, guided graceful closure, next-weekday preparation,
  and separately confirmed background stops and shutdown.
- Background maintenance, weekly Docker/Ollama version checks, explicit
  installation mode, and Windows/security checks without automatic Windows installation.
- Structured results, duration CSVs, transcripts, profiles, and isolated/native Pester checks.
- Offline-aware maintenance and remote Ollama skipping. Offline skips remain
  due for retry; unknown connectivity reports a warning instead of pretending
  commands succeeded. Corporate connectivity detection can be overridden.
- Startup minimizes other windows at the end (keeping progress console, timer and
  dashboard), shows a spinner for slow steps, watches background maintenance,
  and auto-closes after a countdown on success.
- End-of-day numbered, vertically stacked steps with done markers, next-step
  highlight, busy indicator, and a confirmed Quit Teams/tray-apps step.
- Dashboard startup progress, elapsed/waiting time, finished/error details and
  separate maintenance status, retained after the startup console closes.
- Morning launch of the GitHub Copilot desktop app without creating a session.
- Reviewed local Ollama brief/reflection panels with source previews and
  opt-in selected Outlook emails; installed-model/cloud guards and timeouts.
- A separately confirmed terminal-close selection protecting this procedure's
  console/host and rechecking ownership before non-forced close requests.
- Isolated yesterday demo fixtures/buttons and optional live synthetic inference
  tests; profile-specific timer/dashboard/end-session instance markers.

### Fixed

- Task parsing accepts `[]`, `[ ]`, and multiple spaces/tabs inside unchecked
  brackets, retaining project headings rather than dropping unspaced checkboxes.
- Cancelled next-day preparation no longer marks the step complete or starts
  the end-of-day summary as if a plan had been saved.
- PyCharm uses the complete 2026.2.3 installation before the leftover unversioned
  installation, and startup reports early launcher exits or a missing window
  rather than claiming success.
- Startup positions only Outlook, Firefox and GitHub Copilot in three equal-width,
  full-height columns (left to right). Other apps, including PyCharm, the task
  editor and timer, minimize; the progress console and dashboard remain visible.
  The Focus profile keeps positioning disabled.
- The dashboard automatically starts morning-summary source collection once startup
  finishes (`Startup.AutoStartSummary`), retaining explicit source review before inference.
- Dashboard content allocates more height to logs and the Ollama draft (35%/45%)
  and less to the process table (20%), resizing proportionally.
- Summary source collection preserves saved tasks before reading Outlook, uses the
  configured calendar timeout, and offers explicitly warned, reviewed partial sources
  if Outlook stalls. Completed results no longer wait for helper-process teardown.
- Layout waits for stable outer/visible window bounds before calculating resize
  borders, avoiding stale DWM measurements after restore, resize or DPI changes.
- Copilot startup launches only the installed desktop executable without arguments;
  it no longer uses `copilot app`, which opens a directory/session.
- Startup no longer aborts when the dashboard is reading the progress file
  ("Cannot create a file when that file already exists"); updates retry and
  only warn on failure, and the dashboard reads the file without blocking it.
- The performance dashboard stays on top so startup progress remains visible.
- Copilot startup requests the desktop app launch without waiting and keeps its window visible
  when other windows are minimized.
- End-of-day Ollama stop waits up to 15 s for processes to exit, also stopping
  model runners started meanwhile, instead of failing immediately.
- The end-of-day reflection summary starts automatically after task review
  (`EndOfDay.AutoStartSummary`), so sources are read before Outlook closes;
  generation runs in the background without blocking other steps.
- End-of-day step 6 also quits the GitHub Copilot desktop app and its tray icon
  (`EndOfDay.QuitCopilotApp`) without waiting for it to exit.
- The end-of-day application list refreshes automatically when the close step finishes.
- Copilot startup reuses existing desktop windows.
- The end-of-day close queue recognizes windows hidden by close-to-tray apps,
  while continuing to wait for minimized windows and cancelled save prompts.
- End-of-day tray/Ollama stops tolerate processes exiting during ownership
  verification without hiding ownership errors or remaining processes.
- Calendar header: Outlook COM is read in the background during startup with a
  60 s timeout instead of failing right after Outlook launches.
- Layout: windows are pre-moved before resizing and placement is retried, for
  apps such as Notepad++ that resize after a DPI change.

### Pending

- Real Outlook permissions, Copilot desktop-app availability and user-terminal
  closure still require manual verification; synthetic tests do not establish
  factual accuracy of AI drafts.
- Remaining non-optional ideas in `Next_Steps.md` are being implemented in order.
- Optional external tools, train integration, and physical hardware are deferred.
- No remote repository publication is part of this workflow.

### Validation

- 10 November 2026: all ten isolated/native regression suites passed.
- Both morning and reflection summaries passed live synthetic inference through
  the helper process and UI output panel with local `qwen2.5:7b-instruct`.
- Fictional 9 November data has two completed tasks, two open tasks and two
  focus blocks (120 minutes); open-only carry-over to 10 November was verified.
