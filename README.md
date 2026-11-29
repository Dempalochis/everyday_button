# Everyday Button

## Project intent

Everyday Button is a personal development project to make my everyday professional life more efficient. Its goal is to reduce the time and effort spent getting ready to work by automating routine startup tasks.

## Starting point

The workflow started with a single batch-file button for morning setup. It now
has two complementary buttons: prepare the workspace at the start of the day,
then review work and safely prepare to finish at the end of the day.

## Growing over time

I plan to return to this project and add features as I discover what would make my workday smoother. The initial workflow should be a useful foundation that can grow into a more capable and advanced personal productivity tool over time.

## Current feature overview

Implemented as of November 2026:

| Area | Available now |
| --- | --- |
| Morning workspace | Outlook (classic or new), a music app (Spotify in Firefox or the Spotify desktop app), Notepad++, Explorer, PyCharm welcome screen, Docker Desktop, Ollama, and an assistant app (GitHub Copilot or Claude desktop); reuse running apps where appropriate. |
| Daily planning | A task folder chosen once per PC (OneDrive, Dropbox or any local folder) with year subfolders, task templates, unfinished-task carry-over, and classic Outlook meeting times/subjects. |
| Focus | Configurable paused timer, visible expiry alert, durable focus-session CSV, and task-file entries with retry protection. |
| Desktop | Volume-preserving mute, three side-by-side columns for Outlook/music/assistant, and minimization of other apps. |
| System visibility | Non-admin CPU/GPU/RAM/disk/process dashboard, live startup/waiting time, finished/error details, separate maintenance status, and free-space/uptime/pending-reboot reporting. |
| Maintenance | Background weekly app-version checks/Copilot updates, daily Windows/Defender checks, and explicit Docker/Ollama installation mode. |
| End of day | Numbered steps, saved-task/focus summary, confirmed next-weekday preparation, graceful app-close queue, separately confirmed terminal/tray-app closure, background-tool stops, and shutdown. |
| Local AI | Reviewed morning briefs and end-of-day reflections from calendar/tasks and opt-in selected Outlook emails; installed local-model guards and bounded background inference. |
| Demo and testing | Isolated yesterday fixtures/buttons, twelve Pester check suites, and an optional live synthetic Ollama test. |
| Foundation | PSD1 settings, per-PC `local-settings.json` and Focus profile, structured results, per-step/total timings, transcripts, and duplicate-run guards with profile-specific timer/dashboard/end-session instances. |

The workflow is local automation, not an always-on service. It does not install
Windows updates, force-close document apps, or download Ollama models. AI summaries
require source review and explicit local-generation consent. Dashboard progress
and summary panels are implemented; broader UI consolidation and the remaining
roadmap items are still future work.

## Quick start

From the project directory:

| Action | Command |
| --- | --- |
| Prepare the default workspace | `.\start-of-day.bat` |
| Start the quieter two-column Focus workspace | `.\start-of-day.bat -ConfigPath .\profiles\focus.psd1` |
| Review and finish the day | `.\end-of-day.bat` |
| Finish using the same Focus profile | `.\end-of-day.bat -ConfigPath .\profiles\focus.psd1` |
| Explicitly request maintenance/app installation | `.\start-of-day.bat -Maintenance` |
| Change this PC's task folder | `.\start-of-day.bat -ChooseTaskFolder` (or `.\end-of-day.bat -ChooseTaskFolder`) |
| Create isolated yesterday demo data/buttons | `.\New-WorkdayDemo.ps1` |

Before first use, check the [requirements](#requirements) and review
`workday.config.psd1`. On the first run, start-of-day (or end-of-day) asks once
for the folder that holds your daily task files; see
[Daily planning](#daily-planning-and-window-handling). Disable steps for apps you do not have installed.
Keep the scripts, C# helpers, configuration, profiles, and templates together.
Double-clicking either batch file uses the default configuration.
After updating scripts, close and reopen existing dashboard/end-of-day windows
to load the new interface; startup reuses an already-open dashboard.

## Using the buttons

Double-click `start-of-day.bat`. Keep the project files, `profiles`, and
`templates` together; a desktop shortcut to the batch file can serve as the
button. Launching apps needs no administrator rights. Explicitly requested
application installations may show a Windows elevation prompt.

The button:

1. Opens the performance dashboard immediately.
2. Opens Outlook, then starts reading today's classic Outlook calendar in the
   background (up to `Planning.CalendarTimeoutSeconds`, default 60 s) so Outlook
   has time to register its COM interface while the other steps run. Classic
   Outlook is preferred; if only new Outlook is installed, new Outlook opens and
   the meeting steps are reported as Skipped (new Outlook has no COM access).
3. Opens the playlist in the chosen music app (`Apps.Music`, step `Steps.Music`),
   prepares today's tasks, and opens the planning folder and
   PyCharm welcome screen, reusing running apps.
4. Mutes default playback devices without changing their volume levels.
5. Opens the paused focus timer. The non-admin dashboard shows the active
   startup step, elapsed/waiting seconds, results and errors throughout startup.
6. Shows free system-disk space, uptime, and standard pending-reboot flags.
7. Starts Docker Desktop and Ollama if stopped, then opens the chosen assistant
   desktop app (`Apps.Assistant`: GitHub Copilot or Claude; step `Steps.Assistant`)
   without arguments. This is the desktop app, not an automatic CLI session or resume launcher.
8. Launches maintenance in a separate minimized process.
9. Writes the meeting header and opens the task file in Notepad++.
10. Positions Outlook left, the music app middle, and the assistant app right, each using
    one third of the captured monitor's usable width and its full usable height.
    Minimizes other app windows, including PyCharm, the task editor and timer, except
    Outlook, the music app and the assistant app (`Startup.MinimizeWindows`).
    The progress console and dashboard remain visible.
11. Displays step statuses, elapsed time, and a daily productivity tip, then
    shows a spinner while background maintenance finishes and prints its
    results (`Startup.WatchMaintenance`; press Esc to stop watching).
12. On success, closes after `Startup.CloseAfterSeconds` (press any key to keep
    it open); errors always wait for a keypress.

Long-running steps (for example starting Docker or Ollama) show a console
spinner with elapsed seconds.

The dashboard stays on top of other windows so startup progress remains visible
while apps open; it retains the finished message and errors after the console closes,
and reports maintenance separately while it is still running. Its summary panel
automatically starts source collection for a reviewed local Ollama brief after startup
finishes (`Startup.AutoStartSummary`, default on), even if another step reported an
error. You still review sources and click Generate before Ollama is called; the
button remains available for retries. Each dashboard starts this automatically only
once, not on every refresh. See **Local Ollama summaries** below.
Progress-file updates retry briefly while the dashboard reads the file and
only warn if they still fail, so they cannot abort startup.
Assistant startup reuses an existing desktop window; otherwise it launches the app
and continues immediately, without waiting for the window, sign-in, or model loading:
- `Copilot`: `%LOCALAPPDATA%\Programs\GitHub Copilot\github.exe`. It does not run
  `copilot app` (which opens the current directory as a session) or create a session.
- `Claude`: `%LOCALAPPDATA%\AnthropicClaude\claude.exe` if present, otherwise the
  Microsoft Store Claude app through its Start-menu entry.
- `None`: the step and its layout slot are skipped.

Music startup follows `Apps.Music`:
- `FirefoxWeb` (default): opens `Apps.PlaylistUrl` in a new Firefox tab.
- `SpotifyApp`: converts the `open.spotify.com` link to a `spotify:` link and opens
  it in the Spotify desktop app (Store or standalone), starting the app if needed.
- `None`: the step and its layout slot are skipped.

### This PC's settings (`local-settings.json`)

Settings that differ between PCs go in
`%LOCALAPPDATA%\EverydayButton\local-settings.json`, outside the project folder.
It is plain JSON with the same sections and keys as `workday.config.psd1`, and
only the keys you want to change. For example:

```json
{
  "Apps": {
    "Assistant": "Claude",
    "Music": "SpotifyApp"
  }
}
```

Precedence: `workday.config.psd1` < `local-settings.json` < a profile passed with
`-ConfigPath`. Unknown keys, invalid values or invalid JSON stop the button with
the file's path in the error; `Name` cannot be set here. The welcome message shows
the settings file when one was applied. Delete the file to return to the defaults.

Normal startup **does not install Docker Desktop or Ollama updates**. Background
version checks are weekly by default. Installation is a separate, explicit action:

```powershell
.\start-of-day.bat -Maintenance
```

This mode runs maintenance instead of opening the workspace. It uses only the
`Docker.DockerDesktop` and `Ollama.Ollama` WinGet packages and skips running apps,
including their background processes. Close them fully before requesting an
update. The script does not force installation, request a reboot, or stop apps
to make installation possible. Package/source agreements are accepted; packages
not managed by WinGet may require manual updating.

The music app opening the playlist (a new Firefox tab, or the Spotify app
navigating to it), opening today's task file, and minimizing other app
windows are intentional exceptions to leaving running apps unchanged. The
playlist opens without automatically starting playback.

PyCharm starts with JetBrains' documented
[`dontReopenProjects`](https://www.jetbrains.com/help/pycharm/working-with-the-ide-features-from-command-line.html#arguments)
option, with a minimized launch request. The final minimization step also includes
PyCharm. This does not change its saved startup preferences or close projects
in an already running instance.
`Apps.PyCharmPaths` checks the current 2026.2.3 installation before the older
unversioned directory. Startup verifies a PyCharm window appears within 60 seconds;
a failed launcher or missing window is reported instead of marking the launch done.

### Configuration and profiles

Edit **`workday.config.psd1`**, not the orchestration scripts. It contains paths,
the playlist URL, step switches, timeouts, maintenance intervals, timer
duration, health thresholds, end-of-day options, and logging settings. Unknown
settings and invalid values are reported rather than silently ignored.

Profiles are partial overrides of that default configuration:

```powershell
.\start-of-day.bat -ConfigPath .\profiles\focus.psd1
.\end-of-day.bat -ConfigPath .\profiles\focus.psd1
```

The Focus example disables Outlook, Spotify, Docker, Ollama, meetings, background
maintenance, and the dashboard; it starts tasks and PyCharm without positioning them.
Running tools retain their current profile/settings rather than being restarted.
The Focus profile changes this project's startup choices; it does not currently
enable Windows Focus or Do Not Disturb.
For per-project profiles, copy this example, change `Name`, and override settings
such as `Planning.RelativeRoot` and `Planning.Template`.
Profiles share daily files unless their planning roots differ.

### Daily planning and window handling

**Choosing the task folder.** The first time start-of-day or end-of-day needs task
files on a PC, it opens a folder picker in front of all other windows. That folder
becomes the planning root, and task files go in a year subfolder inside it:

`<chosen folder>\<current year>\YYYYMMDD - day tasks.txt`

- The picker pre-selects `%OneDriveCommercial%\Documents\3. PLANNING` when work
  OneDrive is set up, otherwise `<Dropbox>\3. PLANNING`, otherwise Documents.
  It is only a suggestion.
- The folder must be a full path outside the project folder, and writable (a test
  file is written and deleted). The year folder is shown before you confirm.
- The choice is saved for this PC only, as `Planning.Root` in
  `%LOCALAPPDATA%\EverydayButton\local-settings.json`. Later runs, the timer,
  the dashboard and the summary helper use it without asking.
- **Cancel** stops the button with an error and a nonzero exit code. Nothing is
  created, and tasks are never written somewhere else.
- Run either button with `-ChooseTaskFolder` to pick a different folder later.
- If the saved folder is missing (OneDrive or Dropbox has not synced yet, or a
  drive is disconnected), it is **not** recreated. The button offers to choose
  another folder or stop.
- Only the two buttons ever ask. A timer or dashboard started on its own uses the
  saved folder; without one, the timer logs focus blocks to CSV only and says so.
- A profile that sets its own `Planning.OneDriveVariable`/`RelativeRoot` (or
  `Planning.Root`) uses that location and never asks, like the demo and test profiles.

Year subfolders are created as needed, and carry-over works across years.

The filename is `YYYYMMDD - day tasks.txt`, for example
`20261110 - day tasks.txt`. Existing task files are reused, not regenerated.
New files use `templates\daily-tasks.txt` and carry unfinished `[]`, `[ ]`, or
`[  ]` items (any number of spaces/tabs inside the brackets) from the most recent
previous daily file, across weekends, holidays, and year changes. Project headings
and task indentation are retained. Mark completed items `[x]` or `[X]`; checked,
explicitly removed `[-]`, or blank-description items are not carried forward.
Future-dated unfinished tasks remain in the backlog, not hidden until their date.
The dashboard's **All unfinished tasks** tab shows the saved file's full pending
list. Without a prepared plan, startup falls back to the latest saved day; use
next-day preparation for the one-time recovery of tasks missing from that day.
Template placeholders are `{{date}}`, `{{weekday}}`, `{{profile}}`, and `{{openTasks}}`.

The managed `[meetings:start]` / `[meetings:end]` header contains today's times
and subjects from the default **classic Outlook** calendar. This is local COM
access, not a Microsoft Graph connection. New Outlook does not support it: on a
PC with only new Outlook, the header is left unchanged and the step is Skipped.
Calendar failures are warnings and do not prevent task access. Subjects are
stored in the planning file, including its OneDrive synchronization; disable
`Planning.IncludeMeetingSubjects` or calendar integration if inappropriate.
To protect unsaved edits, calendar refresh is skipped when the task file is
recognized as open in Notepad++; it is reported rather than silently overwritten.
An already open task file is recognized by its active Notepad++ window title;
a file in an inactive Notepad++ tab may be opened or selected again.

With `Steps.Layout` enabled (default), startup captures the monitor under the mouse
before opening apps (`Layout.Monitor`) and places Outlook, the music app and the
assistant app in three full-height columns, left to right. `Layout.Slots` defines
these placements; the `Music` and `Assistant` slots need no `ProcessNames`, because
they follow `Apps.Music` and `Apps.Assistant`. Disable `Steps.Layout` to leave sizes
and positions unchanged. The Focus profile disables layout.
`Startup.MinimizeWindows` minimizes other apps while leaving Outlook, the music app,
the assistant app and the procedure's progress windows alone. Layout restores its
three target windows when necessary; PyCharm and the task editor are not positioned.

Tips rotate through a small built-in collection by calendar date, requiring no
internet access or AI model. Failed steps do not prevent later steps from
running; the welcome screen reports errors and the batch returns a nonzero exit code.

### Timing, transcripts, and maintenance history

Each startup, maintenance, and end-of-day run writes a CSV and transcript under
`%LOCALAPPDATA%\EverydayButton\logs`. Results have a run/profile identifier,
name, status, message, start time, and duration; a Total row records elapsed time.
Console progress uses these same structured results. Disabled or already-running
steps are reported as Skipped. Successful launches are not confused with
background completion: maintenance has its own results and transcript.
Workspace steps run in order; maintenance actions are serialized within their
separate process, rather than installing/checking every package concurrently.

Run logs expire after 30 days by default. Maintenance timestamps and durable
`focus-sessions.csv` records live in `%LOCALAPPDATA%\EverydayButton`.
These files are local but can contain paths, update details, and error context;
do not publish them. Task files and calendar subjects belong in your planning
folder, not in Git. Logging settings are configurable, including transcripts.

### Requirements

- Windows 10/11 with Windows PowerShell 5.1 or later and an interactive desktop.
- WinGet (Windows App Installer), with Docker Desktop and Ollama recognized as
  installed packages, plus internet access for updates.
- GitHub Copilot CLI on PATH and internet access for its update.
- Docker Desktop installed, with `docker` on PATH and support for
  `docker desktop start --timeout`.
- Ollama installed, with `ollama` on PATH. The standard Windows app is preferred;
  otherwise the button starts `ollama serve`.
- Classic Outlook for meetings and mail selection. With only new Outlook installed,
  startup opens new Outlook and skips the calendar steps.
- Firefox (`Apps.Music = 'FirefoxWeb'`) or the Spotify desktop app (`'SpotifyApp'`).
- The GitHub Copilot desktop app (`Apps.Assistant = 'Copilot'`) or the Claude
  desktop app (`'Claude'`).
- Notepad++ installed and discoverable on PATH or in Windows App Paths.
- PyCharm installed, with `pycharm64.exe` on PATH or in Windows App Paths. The
  button also checks `C:\Program Files\JetBrains\PyCharm\bin` and
  `%LOCALAPPDATA%\Programs\PyCharm\bin`. For another installation location, add its
  `bin` folder to PATH.
- Windows Forms and CIM/WMI access for the built-in timer and dashboard.

Ollama readiness uses `http://127.0.0.1:11434` by default, or `OLLAMA_HOST` if set.
An already responding server is reused. A remote server must be started on its
own host and is not updated by this button. Stopped Docker Desktop gets up to
120 seconds to start; a newly launched Ollama gets up to 60 seconds to respond.
Running apps are left alone even if they are still starting or unresponsive.
The button does not download models or start containers, and it does not shut
down your tools when the welcome screen closes.

The batch file bypasses execution policy for this PowerShell process only; it
does not change your saved system policy. Organizational policies may still
prevent it from running.

### Timer, sound, and performance dashboard

The project timer opens at **01:00:00**, paused, or your configured duration.
Use **Minutes** (1-1440) and **Set duration (reset)** to change the block length.
Applying a duration resets the current block and leaves it paused; partial blocks
are not logged. Start, Pause, and Reset are available; Reset restores the last
applied duration without starting it. Adjustments apply to this timer window;
`Timer.Minutes` remains the default for future launches.
Optional **End at next meeting** and **End at lunch (12:00)** shortcuts reset the
timer paused to that exact end time; click Start to begin. Pauses do not move a
shortcut's deadline, and only active focus time is logged. A shortcut that was
never started does not count as a completed block. Reset returns to the last
custom duration; custom blocks are never automatically shortened.

Lunch is always **12:00-13:00 local time**. During lunch the timer shows that
interval; after noon it no longer offers the past noon deadline. Meeting options
use today's future timed appointments from the default classic Outlook calendar,
excluding all-day events. Calendar reads run in the background on opening, every
five minutes and at day rollover; **Refresh calendar** requests an immediate
refresh. Refreshing options never changes a selected timer's end time.
Unavailable/disabled calendars are shown explicitly; lunch and custom durations
still work. `Planning.IncludeMeetings` and `Planning.IncludeMeetingSubjects`
also control the timer's calendar access and displayed subjects.

Expiry restores the timer above other windows and keeps it on top until Reset
or a new duration is applied. It plays **no sound**; optional window/taskbar
flashing remains controlled by `Timer.FlashOnExpiry`. Completed blocks are recorded
once in the focus CSV and appended to the task file; pauses do not add focus
minutes. Partial/reset blocks are not counted as completed sessions.

Write failures remain visible, offer Retry logging, and block Reset until the
entry is saved. Closing with an incomplete entry requires confirmation. Retry
does not duplicate records. The CSV is the durable record if the task-file write
fails or later editor saves replace an externally appended entry. When Notepad++
reports an external file change, preserve unsaved edits before reloading. A
Tasks-disabled profile logs to CSV only. Re-running startup does not reset an
open timer. A standalone timer uses today's existing task path; it does not
silently create a missing task file.

Muting uses Windows Core Audio for default console, multimedia, and communications
output devices, preserving their previous volume. Use your normal mute key to
unmute the current output; a distinct communications device may need its own
unmute control. Microphones and non-default devices are not changed; newly
selected devices are not automatically muted.

The dashboard runs locally without a browser, network server, administrator
request, or extra installation. It displays CPU usage, RAM usage, the busiest
engine on each GPU, average disk activity/read-write throughput, free storage,
and a sortable running-process table with CPU and private working-set memory.
Process CPU is normalized across logical processors. Memory and rates use binary
units (GiB and MiB). Samples refresh about three seconds after the previous
sample finishes, using a background sampler so the UI stays responsive.
The resizable main content gives 35% of its height to startup logs, 45% to the
Ollama summary and 20% to the process table, prioritizing progress and the draft.

GPU metrics require driver-provided Windows performance counters. Company policy
can also restrict CIM/WMI or process counters. Restricted/missing readings display
**Unavailable** with the actual error, not a misleading zero. This is a read-only
alternative to Task Manager, not a way around administrator or organization
restrictions; it does not offer process termination or privileged inspection.
An already open dashboard for the same profile is not duplicated. Closing it
stops its sampler and any summary helper owned by that window. Demo and normal
profiles can have separate timer/dashboard/end-of-day windows.

To open either tool independently:

```powershell
powershell.exe -NoProfile -STA -File .\Workday-Tools.ps1 -Mode Timer
powershell.exe -NoProfile -STA -File .\Workday-Tools.ps1 -Mode Dashboard
```

### Windows and security updates

Maintenance runs separately and minimized. By default, Docker/Ollama versions
are checked weekly; Copilot is updated weekly unless running. Defender
definitions are refreshed and the configured Windows Update source is searched
daily, including applicable security patches. Successful checks save timestamps;
failed checks remain due. An already open maintenance process is reused.
`Maintenance.OpenSettings` optionally opens Windows Update settings.
Offline or local-only connectivity skips network maintenance with a "rerun when
online" message and leaves checks due. Unknown connectivity is reported, not
treated as success. If corporate policy blocks Windows connectivity detection
despite working access, set `Maintenance.SkipWhenOffline = $false` to let the
commands run normally. Remote Ollama startup also respects offline skipping;
local applications remain usable.

The button **does not install Windows updates, request administrator approval,
change security policy, or request a restart**. Defender definitions update only
when the current account and active antivirus configuration permit it. Other
antivirus providers must be maintained through their own tools. Existing Windows
or organization-managed automatic-update/restart policies remain unchanged.

By default the welcome screen waits for maintenance with a spinner and shows its
results; with `Startup.WatchMaintenance = $false` it confirms launch only.
Successful maintenance closes automatically; failures keep its console open. Review its separate transcript
and timing CSV for final results. Checks may take several minutes but do not
block use of Outlook, Firefox, or tasks. Explicit Docker/Ollama installations
can still request elevation, as described above.

### End of day

Double-click **`end-of-day.bat`** for the separate guided shutdown-preparation
window. It does not automatically close apps, stop services, or shut down Windows.

The left side shows numbered step buttons stacked top to bottom (1 Review tasks,
2 Prepare next workday, 3 Refresh list, 4 Close selected apps, 5 Close other
terminals, 6 Quit Teams/Copilot/tray apps, 7 Stop Docker, 8 Stop Ollama, 9 Final review,
10 Shut down). Completed steps
are marked "- done" and the next suggested step is highlighted; skip any step you
don't need. A busy bar and label show while a background stop is running.
The bottom-right summary panel displays a reviewed Ollama reflection. It starts
automatically (`EndOfDay.AutoStartSummary`) once **Prepare next workday...** is
confirmed (or after **Review today's tasks** when preparation is disabled), so its
sources are read from Outlook before apps close. Other steps wait only while
sources are read; the source-review dialog still appears and nothing is sent to
Ollama until you click Generate. Generation then runs in the background while you
continue, but stopping Ollama and shutdown stay disabled until it finishes.

1. Use **Review today's tasks** to open the existing daily task file in Notepad++.
   Mark completed work `[x]`, note anything for tomorrow, and save it. The window
   reports saved-file open/completed task counts and completed focus blocks/minutes.
   A missing task file is reported rather than silently created.
   After the final save, **Prepare next workday...** opens a three-tab planner:
   review grouped unfinished tasks and add new ones; review upcoming meetings;
   then preview and explicitly confirm the saved plan. The target is the next
   weekday, skipping weekends but not public holidays.

   On the first preparation, older daily files are scanned for missing unfinished
   tasks. The newest exact project/description match wins; later completed or
   removed tasks are not resurrected. Older candidates and matching descriptions
   in different projects are flagged for review. Changed wording cannot reliably
   be matched, so explicitly review these candidates before confirming. Choose
   Open, Completed, Removed, or Deferred; Deferred requires a future work date.
   New-task fields ask what should be added for the next day.

   The meeting tab reads the default classic Outlook calendar in the background
   for **10 weekdays starting on the target day**, including recurring occurrences
   and overlapping all-day events. Create a meeting task or link a selected
   existing task; neither is automatic. Edit its description, project and work
   date in the task grid. No appointments are created or changed in Outlook.
   Calendar failure is shown explicitly and requires consent to save without a
   verified meeting list.

   Existing next-day tasks are merged for review; notes, focus logs and the daily
   calendar header are preserved. Save today's edits first. When the destination
   already exists, close Notepad++ before saving the merge: inactive tabs may
   contain unsaved edits that cannot be detected from window titles. Changed
   source/destination files abort saving rather than overwrite newer saved work.
   Cancel writes nothing and does not complete the preparation step. Source-day
   files are never changed. Later edits require reopening preparation; they are
   not merged automatically.

   Saved plans contain `[backlog:reviewed]` to prevent repeated historical
   recovery, and task metadata `[planned:yyyy-MM-dd]` / `[meeting:date time subject]`
   for dates and links. Keep that metadata when editing the plain-text file.
   Startup carries the consolidated unfinished list, including future-dated work,
   forward if preparation was skipped. The day's calendar header is refreshed
   separately at startup.
2. Review the application list, save documents and web drafts, and deselect any
   windows you want to keep. The list includes normal visible/minimized
   application windows, not just apps started by the morning button.
3. Click **Close selected apps** and confirm. Close requests are sent one window
   at a time, allowing each app's own save prompts. The queue waits for the
   current window to close. If you cancel a save prompt or want to keep that
   window, choose **Keep open / next** to continue with the other apps.
   Apps such as Copilot may hide their window instead of destroying it; the queue
   advances when the window closes or becomes hidden, but not when minimized.
   A closed/hidden window does not guarantee its background processes have quit.
   When the queue finishes, the application list refreshes automatically; windows
   left open or that failed are kept in the log.
4. **Close other terminals...** lists other current-account terminal windows,
   initially unchecked. Select the ones to close and confirm the warning about
   running jobs and unsaved shell history. This procedure's console, host window
   and process ancestry are protected; ownership and identity are rechecked
   before each non-forced window-close request. A Windows Terminal window may
   contain multiple tabs. Leave it open if any tab is still needed.
5. Optionally use **Quit Teams / Copilot / tray apps...** (`EndOfDay.TrayApps`, default
   `ms-teams`, `Teams`). Closing Teams only hides it in the tray; after
   confirmation this ends your own same-session processes (no force flag), like
   the tray icon's Quit. Finish calls and drafts first.
   Processes that exit during ownership verification are treated as already
   closed; the step still checks for remaining or restarted processes.
   With `EndOfDay.QuitCopilotApp` (default on), the same step also quits the
   GitHub Copilot desktop app, including its tray icon: only the installed
   `github.exe` under `%LOCALAPPDATA%\Programs\GitHub Copilot` and its
   `copilot-runtime` children owned by you are stopped (running agent sessions
   end), and the step does not wait for them to exit. If the Copilot app hosts
   this procedure, it is left running and reported.
   Optionally use **Stop Docker...** or **Stop Ollama...**. Each has a separate
   warning and confirmation. Docker uses its normal stop command without
   `--force`. Ollama stopping terminates its current-account, current-session
   processes by verified process ID, cancelling inference and unloading models;
   no model files are deleted. It waits up to 15 seconds for them to exit,
   also stopping a model runner started meanwhile. Permission/ownership errors are reported.
6. Refresh the final checklist and manually review excluded windows, terminal
   jobs, cloud sync, and updates/installers. Tick the final-review checkbox.
7. If desired, click **Shut down Windows...** and confirm separately. Remaining
   normal application windows block this action. The button rescans immediately
   before submitting `shutdown.exe /s /t 0`, without `/f`.

The project timer and dashboard can be closed through this list. The end-of-day
window, Windows desktop/taskbar, terminal windows, and recognized system,
security, sync, and installer windows are not automatically closed. These
exclusions are deliberate safeguards and are listed for manual review where
applicable. Background/tray-only apps are not comprehensively listed, and the
tool cannot reliably identify every installer or running job.

This is **not a universal Save All tool**. It does not send synthetic Ctrl+S,
choose filenames, dismiss prompts, force-close document apps, or verify cloud
uploads. Some apps and websites close without offering a save prompt: save that
work yourself before proceeding. A completed close request is not proof that
work was saved. Windows may still block shutdown or apply already-pending
updates under its existing policies; the button does not override them or
request administrator rights.

Closing the end-of-day window stops any further queued close requests, but does
not undo requests already sent. A confirmed background stop must finish before
the window closes. Reopening the button does not create another end-of-day window.
Run logs record action results and durations, not document contents. End-of-day
actions and offered buttons can be disabled through the configuration.

### Testing

From the project directory in Windows PowerShell, run:

```powershell
Invoke-Pester
```

`tests\Workday.Tests.ps1` runs twelve check suites in isolated Windows PowerShell
processes, compatible with the installed Pester 3.4. The `.Checks.ps1` scripts
can also be run individually with `powershell.exe -NoProfile -STA -File`.

Tests cover configuration, rollover/carry-over, mocked calendar data, logging,
maintenance cadence and installation safeguards, focus expiry/retry, and
end-of-day confirmations/ownership, flexible task parsing, reviewed historical
recovery, safe next-day merging, meeting links and future-task preservation.
UI/native tests use disposable windows,
including a simulated cancelled save prompt, and read-only system metrics/audio.
Full startup/maintenance entry tests use an all-disabled temporary profile.
They do not change audio, run real updates, stop your apps/services, or shut down
Windows. Fixtures clean up their temporary files.

The standalone launch suite uses a unique profile and single-instance markers;
it does not close existing project windows. UI tests must run sequentially
because they share the desktop.
Git is initialized locally; no commit or remote publication is automatic.

Validation on **10 November 2026**: all ten regression suites passed. The optional
live test also passed for both morning and reflection drafts using the installed
`qwen2.5:7b-instruct` model and fictional 9 November data, through the helper
process and UI output panel. Synthetic task counts and carry-over were verified.
These checks do not establish factual accuracy of generated text or validate
real Outlook permissions, Copilot app availability, or closing user terminals.

### Troubleshooting and known limits

| Symptom | What to check |
| --- | --- |
| Planning cannot start | Run a button with `-ChooseTaskFolder`. If the saved folder is missing, let OneDrive or Dropbox finish syncing (or reconnect the drive) first; it is never recreated automatically. A profile with its own `Planning.OneDriveVariable` needs that variable and folder to exist. |
| A button fails with `Import-PowerShellDataFile ... not recognized` | Update to this version: the `.bat` buttons now clear PowerShell 7's `PSModulePath` before starting Windows PowerShell, so they work from cmd, Windows PowerShell and pwsh 7. Rerun `New-WorkdayDemo.ps1` to refresh the demo buttons. |
| The timer says "CSV-only logging" | No task folder is saved on this PC yet, or it is missing. Run start-of-day once to choose it. |
| Startup fails to open the assistant or music app | Choose the installed app in `local-settings.json` (`Apps.Assistant`, `Apps.Music`), or set it to `None`. |
| Meetings are missing | Use classic Outlook; new Outlook has no COM access, so the meeting steps are Skipped. Its COM interface may take time to become ready; calendar access is bounded and failures are logged. An already-open task file is deliberately protected from header refresh. |
| A window will not fit | Check the selected monitor, app minimum size, and DPI compatibility. Try a two-column profile or another monitor; placement errors include actual bounds. |
| Maintenance did not install Docker/Ollama | Normal startup only checks versions. Use explicit Maintenance mode with those apps fully stopped, and inspect its separate log. |
| Focus entry is missing from the task file | Preserve unsaved editor changes, inspect `focus-sessions.csv`, and use Retry logging if offered. The CSV remains the durable record. |
| Dashboard readings are unavailable | Read the displayed driver/counter/permission error. The dashboard does not request elevation or bypass company policy. |

Offline detection uses Windows connectivity state; corporate detection policies
may require the configurable override described above. Next-workday
preparation skips weekends, not public holidays. Reopen preparation to review
later saved changes before merging them into an already prepared file.
Shutdown preparation cannot verify cloud sync,
save browser drafts, or determine whether every terminal job is safe to stop.

## Ideas for the next version

The detailed checklist, references, and **unimplemented code sketches** are in
[Next_Steps.md](Next_Steps.md). This README summarizes the roadmap; sketches in
that file are proposals, not installed scripts or supported entry points.

The ideas build on the
[Windows Basics walkthrough](https://medium.com/@sunjid-ahmed/windows-basics-tryhackme-walkthrough-c1eb4408e846)
and [Microsoft's productivity tips](https://www.microsoft.com/en-us/windows/tips/productivity),
plus the project's evolving planning, focus, Copilot, and local-AI backlog.
Keep completed foundations above separate from these future additions:

| Addition | Benefit |
| --- | --- |
| Selected-step retry | Extend implemented offline-aware skipping with explicit safe retries for individual failed steps. |
| Copilot session resume launcher | Choose a recent session and its original project folder; coordinate launch with completion of the Copilot update worker. |
| Lock/unlock time tracking and timer auto-pause | Record working hours and avoid counting locked-screen time as focus. |
| Calendar-aware focus blocks | Warn about the next meeting or offer a block that ends before it. |
| Guided shutdown reflection | Capture a one-line achievement note and tomorrow's first task after reviewing saved work. |
| Carry-over aging and catch-up mode | Flag repeatedly postponed tasks and optionally gather unfinished work across several previous files. |
| Windows Focus integration and break reminders | Reduce distractions and support a sustainable work rhythm without unsupported registry changes. |
| Further progress/health UI consolidation | Extend the existing dashboard progress/results with the daily tip, richer health details and safe retry controls. |
| Profile/configuration and run-history UI | Choose existing profiles, edit validated settings, and compare recorded startup timings without opening files manually. |
| Read-only security/event/resource warnings | Extend current health reporting with antivirus/firewall status, recent critical events, and resource pressure. |
| More local Ollama drafts | Extend implemented briefs/reflections with editable achievement-note write-back, weekly reviews and failed-step explanations. |
| Read-only Git work summary | Show uncommitted/unpushed work and draft commit messages without committing or changing repositories. |
| Optional workspace conveniences | Consider network-aware profiles, train departures, confirmed Downloads archiving, or a physical button only when useful. |

### Copilot session launcher proposal

Keep this a small, independent launcher, not another web dashboard. Prefer
documented CLI resume mechanisms; if a session list reads internal metadata,
treat that format as unstable and provide a built-in-picker fallback. Validate
the selected project folder and test listing/selection with temporary fixtures,
without starting real Copilot sessions during tests.

The morning button opens only the **desktop app**, without creating a session; installation,
sign-in and organization enablement still apply. The proposed CLI resume launcher
is separate and remains unimplemented. Its eventual integration must coordinate
with the update worker and leave existing sessions alone.

### Local Ollama summaries

Both the performance dashboard and end-of-day window have a **Review sources /
Ollama summary...** button and date picker. The dashboard produces a morning
brief; end of day produces a reflection with priorities and uncertainties.

Select up to 20 messages in **classic Outlook** using Ctrl+click, then click the
button. A helper reads that selection (not the inbox), the chosen date's calendar
times/subjects and saved daily tasks. A preview dialog lets you check each source;
**email bodies are unchecked by default**. Click **Generate locally** to consent
to processing the checked sources. Cancelling sends nothing to Ollama. Outlook
security prompts/policy may block COM access; new Outlook is unsupported.

Source collection uses `Planning.CalendarTimeoutSeconds` (60 seconds by default),
not a separate hard-coded 30-second limit. Saved tasks are captured before Outlook
is read. If an Outlook call times out or fails, already collected sources can still
be reviewed: the dialog and resulting draft explicitly warn about incomplete
sources and identify the failed stage. Cancel to retry instead; unavailable calendar
data is never described as an empty calendar. Completed results are displayed
without waiting for Outlook COM cleanup to let the helper exit.

The shared helper uses only `http://127.0.0.1:11434`, checks installed models
(`/api/tags` and `/api/show`), rejects cloud-backed/embedding-only models, never
downloads models, disallows HTTP redirects, and validates structured JSON output.
`AI.Model` defaults to the installed `qwen2.5:7b-instruct`; `AI.TimeoutSeconds`
defaults to 120. Requests run in a separate helper process with visible waiting
seconds; failures/timeouts appear in the summary panel and do not block workspace
startup. Source selection is limited to 30,000 characters, with an explicit
error rather than silently truncating. Temporary request/result files under the
local data root are removed when the helper finishes or the window closes;
an abrupt crash can leave these private local files behind, including partial-source
checkpoints. Summary contents are
not written to the run transcript. Treat the local data root as private.

Output is an **AI DRAFT**, not verified fact. Nothing sends mail, changes
calendars/tasks, commits, or runs suggested actions. Local execution is not
automatic approval to process work data: check company policy before selecting
work email. Model memory is retained for up to five minutes after a request.
The exact reviewed calendar is shown separately from generated text: scheduled
meetings are not evidence of attendance, even if a draft incorrectly implies it.
Weekly reviews, Git summaries/commit-message drafts, failed-step explanations,
model pre-warming and an explicit unload-only button remain future ideas.

### Synthetic yesterday demo

Run `.\New-WorkdayDemo.ps1` to create fictional meetings, two selected-mail
candidates, completed/open tasks and two completed focus blocks for yesterday,
plus today's Outlook-source fixture. Existing demo files are preserved. Nothing
is inserted into Outlook or your real planning folder.

Open `%LOCALAPPDATA%\EverydayButton\demo` and use `start-of-day-demo.bat` or
`end-of-day-demo.bat`. They use a separate profile/planning tree, disable real
updates, mute, layout, app/terminal closure, Docker/Ollama stops and shutdown.
Ollama must already be running. Startup creates today's tasks by carrying over
yesterday's open items. In either summary panel choose yesterday's date to review
the fictional sources and generate a draft. The date picker affects summaries,
not the main workflow's date. App launch/closure and real Outlook permissions
still need normal manual testing; fixtures cannot validate those integrations.

Optional live test (synthetic data only; never included in the offline suite):

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tests\Intelligence.Live.Checks.ps1
```

It exercises actual local inference through the helper and UI output panel for
both summary types, and saves draft examples in the demo folder. The normal
Pester suite mocks inference.


### Target workflow for the next iteration

Prefer a small local desktop application around the existing automation, not a
web service or a wholesale rewrite. The following extends the current workflow;
dashboard progress/results and reviewed summaries are already implemented, while
full UI consolidation and concurrent app launching remain proposals.

1. **Show progress immediately.** Capture the launch monitor, prevent duplicate
   workflow runs, and check required paths/tools without requesting elevation.
2. **Prepare the workspace first.** Launch independent apps concurrently with
   bounded concurrency, but preserve dependencies: create the task file before
   opening it, and wait for target windows before arranging them. Reuse running
   apps and leave the one-hour timer paused.
3. **Report workspace readiness separately.** Show which tools are ready,
   skipped, or need attention, even while maintenance checks are still running.
4. **Keep maintenance off the critical path.** Collect read-only health data in
   the background. Offer a separate Maintenance action for updates to stopped
   apps; retain the no-install/no-restart policy for Windows Update checks.

Normal startup now skips Docker/Ollama installation work; explicit Maintenance
mode is implemented. The dashboard now shows background maintenance results;
further consolidation can reduce reliance on separate consoles/transcripts. Never
report "update complete" merely because a worker was launched.

### Is a batch file the best entry point?

**It is a good bootstrap, not the best place for application logic.** The current
batch file already delegates almost everything to PowerShell, which is appropriate
at this stage. Replacing it alone will not materially reduce startup time;
network checks, installers, app startup, and repeated runtime initialization
are more useful things to measure.

Keep the `.bat` as a fallback and add a desktop/Start menu shortcut with an icon.
A shortcut can eventually launch a GUI entry point directly. Consider a small,
signed Windows GUI executable only when console-free launching or distribution
justifies a build and packaging process. Do not add a Windows service, scheduled
elevated task, or always-on web server just to start a personal workspace.

### Should the backend stay PowerShell and C#?

**Yes, with a clear boundary between them.** This project needs local automation,
not a separate network backend.

| Component | Recommended responsibility |
| --- | --- |
| `.bat` or shortcut | Launch the application; no business logic. |
| PowerShell `.ps1` / reusable `.psm1` modules | Orchestrate app startup, file creation, updates, health checks, and configuration. |
| Small C# helpers | Typed Windows API access such as audio volume, monitor geometry, and window placement. |
| UI layer | Display structured results and request actions; do not perform blocking checks on the UI thread. |
| Local PSD1 configuration (implemented) | Store user-editable settings and profile overrides, not credentials. |

The existing core already produces structured step results with run/profile IDs,
statuses, messages, timestamps, and durations, plus CSV/transcript persistence.
The dashboard already reads live startup results; extend that shared result
stream rather than duplicating step logic.
Extract reusable modules as the code grows; there is no need to convert every
script immediately. Keep console output as another consumer of the same results.

Extend existing configurable timeouts with safe retry of selected failed steps and cancellation
that stops scheduling new work rather than killing an installer halfway through.
Keep bounded local logs with minimal personal data and a retention limit.
Prefer one UI process with background workers over a separate PowerShell host
for every panel, while keeping slow maintenance isolated where useful.

### An extremely light progress and health interface

**Extend the existing Windows Forms interface first.** It is already used by
the timer and dashboard, needs no new UI framework installation on the current
Windows setup, and avoids a browser engine or local HTTP server.

The current dashboard includes startup progress, waiting time, completion/errors
and reviewed AI summaries alongside performance readings. Further consolidate
these into one compact window with a startup checklist, completed-step count, elapsed
times, and expandable error details. Show actual step states such as Pending,
Running, Ready, Skipped, Failed, and Unavailable. A step count is not an estimate
of remaining time; use an indeterminate indicator for long update searches.
After startup, keep a small summary visible, with optional detailed panels:

| Panel | Suggested contents |
| --- | --- |
| Startup | Per-step status, skip/error reason, retry action, and workspace-ready indicator. |
| Performance | Existing CPU/GPU/RAM/disk/process readings; refresh only while needed. |
| Health | Free space, antivirus status and definition age, firewall status, latest update-check result/time, and restart-needed status where readable. |
| Daily work | Paused timer, task-file shortcut, and the daily tip. |

Separate performance pressure from security health. Low CPU usage does not mean
the system is secure, and an old successful update check is not a current clean
bill of health. Show unavailable or stale evidence explicitly; never turn
permission failures into a green status. Some hardware metrics, such as SMART
data or temperatures, may require privileged access or extra drivers and should
not be promised by this non-admin dashboard.

Windows Forms is the lowest-change choice, not a claim of the smallest possible
memory footprint. PowerShell hosts and polling also cost resources. Measure cold
startup time, idle CPU, and working set before choosing a rewrite. A compiled C#
Windows Forms host is a later option to consolidate UI processes; framework-
dependent deployment needs a compatible runtime, while self-contained deployment
adds package size. WPF is an option if richer layout becomes important.
Electron or a browser-based dashboard would add complexity without a clear
benefit for this small Windows-only tool.

### Suggested implementation order

1. Improve reliability: offline-aware preflight, actionable errors, and selected
   safe retries; retain existing save prompts and no-force safeguards.
2. Add the independent Copilot resume launcher and explicit coordination with
   the update worker.
3. Add lock/unlock tracking, timer auto-pause, and calendar-aware focus blocks.
4. Finish guided end-of-day reflection, tomorrow's first task, and carry-over aging.
5. Extend the implemented Windows Forms dashboard progress/health view;
   add profile selection and compare timings before introducing app concurrency.
6. Extend the implemented local-only Ollama helper and reviewed drafts with
   weekly reviews, Git/error summaries and confirmed achievement-note write-back.
7. Revisit a signed/compiled launcher or consolidated UI host only if measured
   overhead, IT policy, or distribution needs justify it.
