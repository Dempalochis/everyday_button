# Productivity

Buttons for everyday tasks.

| File | What it does |
|---|---|
| `open_apps.bat` | Opens a set of apps in one click. By default: Outlook, Edge, Teams and Notepad++. |
| `create_date_folder.bat` | Creates a folder named with today's date (for example `2026-10-05`) on your Desktop and opens it. If it already exists, it just opens it. Drag a folder onto the .bat file to create the dated folder there instead. |
| `screenshots.bat` | Takes a screenshot every few seconds. It asks for the interval (5-3600 seconds, default 60) and how many to take (default: until you close the window). Screenshots are saved as PNG files in `Pictures\Timed Screenshots\<date>`. |
| `rename_files.bat` | Adds text to the start and/or end of every file name in a folder. For example `photo1.jpg` becomes `OLD_photo1_v2.jpg`. It shows a preview and asks **Y/N** first. Subfolders are not touched, and a file is skipped if the new name already exists. |
| `toggle_dark_mode.bat` | Switches Windows and apps between dark and light mode. Each run switches to the other mode. |
| `teams_keep_active.bat` | Keeps your Teams status "Available" while the window is open. When you haven't touched the keyboard or mouse for 30 seconds, it sends a harmless F15 key press (a key no keyboard has) every 30 seconds. It also keeps the computer and screen from going to sleep. Close the window to stop. |

## Changing the apps in `open_apps.bat`

Open the file in Notepad and edit the list. Put one item per line, in quotes:

```bat
for %%A in (
    "outlook"
    "msedge"
    "shell:AppsFolder\MSTeams_8wekyb3d8bbwe!MSTeams"
    "notepad++"
) do (
```

You can add:

- apps by name, such as `"chrome"` or `"excel"`
- full program paths, such as `"C:\Program Files\App\app.exe"`
- folders, such as `"%USERPROFILE%\Documents"`
- files
- websites, such as `"https://github.com"`

## Notes

- `screenshots.bat` captures all monitors in one image. While the screen is locked, it skips screenshots.
- `rename_files.bat` can't be undone with one click. Check the preview before typing **Y**.
- `teams_keep_active.bat` only sends key presses while you're idle, so it never gets in your way. If you lock the screen (Windows+L), Teams still shows "Away". Check that your company allows tools like this.
- None of these buttons need administrator rights.
