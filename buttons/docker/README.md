# Docker

Buttons for checking and maintaining Docker Desktop. Docker Desktop must be running, except for `docker_restart.bat`. Each button tells you if it isn't running.

## Information (changes nothing)

| File | What it does |
|---|---|
| `docker_status.bat` | Shows: <ul><li>whether Docker is running, and its version</li><li>running containers with their ports, CPU and memory use</li><li>stopped containers</li><li>disk usage</li></ul> |
| `docker_disk_usage.bat` | Shows: <ul><li>how much disk space Docker uses, and how much can be freed</li><li>the 15 largest images, and whether a container uses them</li><li>how many volumes are not attached to any container</li><li>the size of Docker's data file on your disk</li></ul> |
| `docker_logs.bat` | Lists containers, asks for a name, and shows its last 200 log lines. You can then watch new lines live (Ctrl+C to stop). |

## Actions

| File | What it does | Risk |
|---|---|---|
| `docker_stop_all.bat` | Lists running containers and asks **Y/N** before stopping them all. | Low: containers can be started again |
| `docker_restart.bat` | Restarts Docker Desktop after asking **Y/N**, then waits up to 3 minutes until it is ready. Use it when Docker hangs or stops responding. | Low: running containers stop. Those with a restart policy start again. |
| `docker_cleanup.bat` | Removes stopped containers, unused networks, untagged images and unused build cache, after asking **Y/N**. Keeps running containers, tagged images and **all volumes**. | Low |
| `docker_deep_clean.bat` | **Step 1** (type `YES`): removes **all** images no container uses, all build cache, stopped containers and unused networks. <br>**Step 2** (type `DELETE`): removes volumes not attached to any container. Each step can be skipped. | **High**: removed images must be downloaded or built again. Removed volumes are **permanently deleted**, including any database data in them. |

## Tips

- Start with `docker_disk_usage.bat` to see where the space goes. Then run `docker_cleanup.bat`. Use `docker_deep_clean.bat` only when you need much more space.
- Before typing `DELETE` in `docker_deep_clean.bat`, check that no volume holds data you need. For example, a stopped database container's data is lost if its container was removed.
- Docker's data file on your disk (`docker_data.vhdx`) may not shrink right away after a cleanup.
