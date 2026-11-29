# Cleanup

Buttons for freeing up disk space. Run `..\system\disk_space.bat` first to see how much each one can free.

| File | What it does |
|---|---|
| `clean_temp.bat` | Deletes everything in your temporary files folder (`%TEMP%`). Files that open programs are using are skipped. It shows the size before and after, and how much space was freed. It doesn't ask for confirmation, because temp files are safe to delete. |
| `empty_recycle_bin.bat` | Shows how many items are in the Recycle Bin and their size, then asks **Y/N** before permanently deleting them. |
| `empty_downloads.bat` | Lists your Downloads folder, largest items first, then asks **Y/N** before moving everything to the Recycle Bin. Nothing is permanently deleted until you empty the Recycle Bin, so you can still restore files. |

## Tips

- To free the space from `empty_downloads.bat`, run `empty_recycle_bin.bat` afterwards.
- Drag any folder onto `empty_downloads.bat` to empty that folder instead of Downloads.
- None of these buttons need administrator rights.
