# Back up OneDrive to CharlesFiles with rclone (CT100)

rclone in LXC 100 (`nas`) downloads OneDrive into
`\\192.168.8.49\CharlesFiles\OneDrive`. The existing AORUS backup then copies
it to NAS6TB.

**Status:** parked, to be revisited later. Not installed, and these steps have
not been run on this system.

- It is one-way. rclone does not change files in OneDrive with these commands.
- Files changed or deleted in OneDrive are moved to `CharlesFiles\OneDrive-old`
  and kept for 90 days.
- Files placed only in `CharlesFiles\OneDrive` are also moved there on the next
  run. Stop using robocopy into this folder.
- Personal Vault is not downloaded. Back it up separately.
- Check that your employer allows work files on home storage.

Unless a step says otherwise, run commands in the **Proxmox host shell**.
`pct exec 100 --` runs the command inside CT100.

## Step 1: Install rclone in CT100

```sh
pct exec 100 -- wget -O /tmp/rclone.deb https://downloads.rclone.org/rclone-current-linux-amd64.deb
```

Downloads the current official rclone package.

```sh
pct exec 100 -- apt install -y /tmp/rclone.deb
```

Installs it.

```sh
pct exec 100 -- rclone version
```

Shows the installed version. It does not update by itself; repeat this step to
upgrade.

## Step 2: Sign in on your Windows PC

CT100 has no web browser, so sign in on the PC. In PowerShell:

```powershell
winget install Rclone.Rclone
```

Installs rclone on the PC. Open a new PowerShell window afterwards.

```powershell
rclone --config $env:TEMP\rclone-onedrive.conf config
```

Creates a separate, temporary configuration file. Answer:

| Prompt | Answer |
|---|---|
| New remote | `n` |
| Name | `onedrive` |
| Storage | `onedrive` |
| `client_id`, `client_secret` | leave blank |
| Region, if asked | Microsoft global |
| Edit advanced config | `n` |
| Use web browser | `y`, then sign in |
| Type of connection | OneDrive Personal or Business |
| Drive | your OneDrive |
| Keep this remote | `y`, then `q` to quit |

## Step 3: Move the configuration to CT100

The file holds a sign-in token that gives access to your OneDrive. Do not share
it, commit it, or put it in a file share.

On the PC:

```powershell
scp -i <AORUS SSH key> $env:TEMP\rclone-onedrive.conf root@192.168.8.51:/root/rclone.conf
```

Copies the file to AORUS.

In the Proxmox host shell:

```sh
pct exec 100 -- install -d -o nasdata -g nasdata -m 700 /etc/rclone
```

Creates a folder only `nasdata` (and root) can read.

```sh
pct push 100 /root/rclone.conf /etc/rclone/rclone.conf --user 1000 --group 1000 --perms 600
```

Copies the file into CT100, owned by `nasdata` (ID 1000).

```sh
rm /root/rclone.conf
```

Removes the copy on AORUS. Then remove the copy on the PC:

```powershell
Remove-Item $env:TEMP\rclone-onedrive.conf
```

## Step 4: Test

```sh
pct exec 100 -- runuser -u nasdata -- rclone --config /etc/rclone/rclone.conf lsd onedrive:
```

Lists the top-level OneDrive folders. This confirms the sign-in works.

```sh
pct exec 100 -- runuser -u nasdata -- rclone --config /etc/rclone/rclone.conf sync onedrive: /srv/disk-z/balong-NAS6TB/CharlesFiles/OneDrive --backup-dir /srv/disk-z/balong-NAS6TB/CharlesFiles/OneDrive-old/test --exclude "/Personal Vault/**" --dry-run
```

Shows what would be copied and moved, without changing anything. Review it
before continuing.

## Step 5: Create the script

```sh
pct exec 100 -- nano /usr/local/bin/onedrive-backup.sh
```

Opens a new file. Paste the following, then press `Ctrl+O`, `Enter`, `Ctrl+X`:

```sh
#!/bin/sh
set -eu
BASE=/srv/disk-z/balong-NAS6TB/CharlesFiles

[ -d "$BASE" ] || { echo "CharlesFiles is not available"; exit 1; }

rclone --config /etc/rclone/rclone.conf sync onedrive: "$BASE/OneDrive" \
  --backup-dir "$BASE/OneDrive-old/$(date +%Y%m%d-%H%M%S)" \
  --exclude "/Personal Vault/**" \
  --max-delete 500 -v

if [ -d "$BASE/OneDrive-old" ]; then
  find "$BASE/OneDrive-old" -mindepth 1 -maxdepth 1 -type d -name '20*' -mtime +90 -exec rm -rf -- {} +
fi
```

| Part | Meaning |
|---|---|
| `sync` | Makes the local folder match OneDrive |
| `--backup-dir` | Moves replaced or deleted files to a dated folder |
| `--max-delete 500` | Stops with an error rather than remove more than 500 files |
| `-v` | Logs each file |
| `find ... -mtime +90` | Deletes dated folders older than 90 days |

```sh
pct exec 100 -- chmod 755 /usr/local/bin/onedrive-backup.sh
```

Makes the script runnable.

## Step 6: Schedule it

```sh
pct exec 100 -- nano /etc/systemd/system/onedrive-backup.service
```

The service describes what to run:

```ini
[Unit]
Description=Download OneDrive to CharlesFiles
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
User=nasdata
ExecStart=/usr/local/bin/onedrive-backup.sh
```

```sh
pct exec 100 -- nano /etc/systemd/system/onedrive-backup.timer
```

The timer says when to run it: 10 minutes after CT100 starts, then daily while
it stays on.

```ini
[Unit]
Description=Daily OneDrive download

[Timer]
OnBootSec=10min
OnUnitActiveSec=1d

[Install]
WantedBy=timers.target
```

```sh
pct exec 100 -- systemctl daemon-reload
pct exec 100 -- systemctl enable --now onedrive-backup.timer
```

Loads the new files and turns the schedule on. A first run may start at once.

## Step 7: Run and check

```sh
pct exec 100 -- systemctl start --no-block onedrive-backup
```

Starts a run now.

```sh
pct exec 100 -- journalctl -u onedrive-backup -f
```

Follows the log. `Ctrl+C` stops watching, not the backup.

```sh
pct exec 100 -- systemctl status onedrive-backup
pct exec 100 -- systemctl list-timers onedrive-backup.timer
```

Shows the last result and the next run.

## Things to know

- Home Assistant does not monitor this job or send an alert if it fails. Check
  the log now and then.
- Shutting down AORUS stops a running download. The next run continues.
- If sign-in stops working, for example after AORUS has been off for months,
  repeat steps 2 and 3.
- To stop the schedule:
  `pct exec 100 -- systemctl disable --now onedrive-backup.timer`

## Reference

- [rclone OneDrive documentation](https://rclone.org/onedrive/)
