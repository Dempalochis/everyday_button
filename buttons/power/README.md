# Power

Buttons for sleep, shutdown, restart and keeping the computer awake. Double-click a file to run it.

The sleep and shutdown timers are Windows scheduled tasks, so you can close the window once it says **Timer is ACTIVE**. A timer only goes off while you are logged in. It is skipped if the computer is asleep or off at that moment.

| File | What it does |
|---|---|
| `sleep_timer.bat` | Asks how many minutes (1-1440), then puts the computer to sleep after that time. It shows the sleep time and the time left. |
| `sleep_in_1h.bat` | Puts the computer to sleep exactly 1 hour from now. It doesn't ask anything. |
| `shutdown_timer.bat` | Asks how many minutes (1-1440), then shuts the computer down after that time. A Windows warning appears 60 seconds before, or 55 seconds if you chose 1 minute. |
| `shutdown_in_1h.bat` | Shuts the computer down exactly 1 hour from now, with a Windows warning 1 minute before. |
| `cancel_all_timers.bat` | Cancels every sleep and shutdown timer. It also stops a shutdown warning countdown that is already running. |
| `shutdown_now.bat` | Shuts down right away. You have 5 seconds to press **N** to cancel. It first asks every open app to close normally, then waits up to 15 seconds. Apps with unsaved work may ask you to save first, so nothing is lost without asking. |
| `deep_shutdown.bat` | Like `shutdown_now.bat`, but a complete shutdown: Fast Startup is skipped, so the next start is a cold boot that reloads Windows and every driver. Use it when something still misbehaves after a normal shutdown. You have 5 seconds to press **N** to cancel, and apps are asked to close normally first. |
| `deep_restart.bat` | Asks every open app to close normally (waits up to 15 seconds), then restarts. A restart always reloads Windows and every driver. You have 5 seconds to press **N** to cancel. |
| `keep_awake_timer.bat` | Asks how many minutes to stay awake (0 = until you close the window). The computer and screen won't sleep during that time, and a countdown is shown. Normal sleep settings return when it ends or when you close the window. |
| `keep_awake.bat` | Keeps the computer and screen awake until you close the window. |

## Notes

- Running a timer button again replaces its previous timer. The minute-based timers and the 1-hour timers are separate, so both can be active.
- Each timer's window ends with a "To cancel" hint that points to `cancel_all_timers.bat`.
- None of these buttons need administrator rights.
