# System

Buttons for checking your computer and fixing Windows Explorer.

| File | What it does |
|---|---|
| `system_info.bat` | Shows your computer's details: model, serial number, Windows version, processor, memory, disks, network and time since the last restart. It also saves this as a text file on your Desktop, which is handy for IT support. |
| `disk_space.bat` | Shows free space on every drive, with a bar. Green means fine, yellow means under 20% free, and red means under 10% or under 10 GB free. It also lists how much space Docker, temp files, the Recycle Bin and Downloads use, with the button that cleans each one. |
| `restart_explorer.bat` | Restarts Windows Explorer, which runs the taskbar, Start menu and desktop. Use it when these freeze. The screen may flicker briefly. Open apps are not affected, but open File Explorer windows close. |

## Notes

- `system_info.bat` creates a new file each time, such as `system_info_2026-10-05_1849.txt` on your Desktop. You can delete it afterwards.
- None of these buttons need administrator rights.
