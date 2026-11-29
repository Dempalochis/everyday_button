# Backup

Buttons for backing up folders and creating a Windows restore point.

| File | What it does |
|---|---|
| `backup_folder.bat` | Copies a folder, including subfolders, to a new dated folder such as `Documents_2026-10-05_185000`. Each run creates a new copy, so older backups are never overwritten. |
| `backup_zip.bat` | Saves a folder as a dated ZIP file, such as `Documents_2026-10-05_185000.zip`. It then deletes ZIP backups of the **same folder** that are older than 30 days. Files in use are skipped and listed. |
| `create_restore_point.bat` | Creates a Windows restore point you can roll back to if a change breaks something. Needs administrator rights, so it asks for them (a Windows prompt). |

## Choosing the folder

For `backup_folder.bat` and `backup_zip.bat`, either:

- double-click the file, then drag a folder into the window and press Enter, or
- drag a folder onto the .bat file.

## Settings

Open the .bat file in Notepad and edit the lines at the top:

| Setting | Default | Meaning |
|---|---|---|
| `DEST` | `%USERPROFILE%\Backups` | Where backups are saved. Use another drive (for example `E:\Backups`) to protect against disk failure. |
| `SOURCE` | empty | Set a folder here to always back up that folder without being asked. |
| `KEEP_DAYS` | `30` | `backup_zip.bat` only: how many days ZIP backups are kept. |

## Notes

- `create_restore_point.bat` fails if System Protection is turned off for drive C:, which is common on work computers. It explains how to turn it on.
- Windows normally allows only one restore point per 24 hours. The script lifts this limit for one run, then sets it back.
