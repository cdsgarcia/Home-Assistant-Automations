# AORUS Backup: Home Assistant Entities, Automations, and Shutdown Actions

One-way backup from AORUS (`192.168.8.51`) to NAS6TB (`192.168.8.50`), started and monitored by Home Assistant on AP34 (`192.168.8.60`).

## What is backed up

| NAS6TB share | AORUS source |
|---|---|
| `Immich` (plus a fresh database dump) | `/mnt/disk-z/balong-NAS6TB/Immich` |
| `Videos` | `/mnt/disk-z/balong-NAS6TB/Videos` |
| `CharlesFiles` | `/mnt/disk-z/balong-NAS6TB/CharlesFiles` |
| `LittleTortle` | `/mnt/disk-z/balong-NAS6TB/LittleTortle` |
| `NSwitch` | `/mnt/disk-y/balong-NAS6TB/CharlesFiles/NSwitch` |
| `PCGames` | `/mnt/disk-y/balong-NAS6TB/CharlesFiles/PCGames` |

`TorrentFiles` is not backed up. One run processes the shares one after another; a failed share does not stop the others, but the run is reported as failed.

- AORUS is the only place where files are added, changed or deleted.
- Files that are on NAS6TB but no longer on AORUS (deleted, moved or renamed) move to `_deleted-files/deleted-<time>/` in the same share. They are pruned by the first run after 28 days. A file deleted while a run is copying is moved there by the next run.
- Changed files are overwritten; old versions are not kept.
- `$RECYCLE.BIN`, `System Volume Information`, `Thumbs.db` and `.recycle` are ignored.
- A share is skipped if a required source folder is missing or empty, so an unmounted disk cannot empty the NAS copy.
- The newest Immich database dump of each of the last 14 backup days is kept in `Immich/_db-backups`. Immich's own dump schedule is off.
- NAS6TB is the only second copy; it is not off-site.

## Add a new share

Follow [Adding a Samba share](adding_a_samba_share.md); step 10 covers the backup.

## Files

| Purpose | Active location | Repository copy |
|---|---|---|
| Backup script | `/usr/local/bin/aorus-backup.sh` on AORUS | `infrastructure/aorus-backup/aorus-backup.sh` |
| HA package | `/config/packages/aorus_backup.yaml` on AP34 | `packages/aorus_backup.yaml` |
| Automations | `/config/automations.yaml` on AP34 | `automations/aorus_backup_*.yaml` |
| NAS6TB shutdown handler | `/root/ha-nas-shutdown.sh` on NAS6TB | `infrastructure/aorus-backup/ha-nas-shutdown.sh` |

SSH keys (`/config/.ssh/aorus_backup`, `/config/.ssh/nas6tb_shutdown`) and the SMB login (`/root/.nas6tb_smb` on AORUS) are not in the repository.

## Script modes

| Mode | Use |
|---|---|
| `status` | JSON for the HA sensor |
| `start` | Start a background run |
| `shutdown-aorus`, `shutdown-nas` | Shutdown, refused while a backup runs |
| `preview` | Local only: per share, counts files to copy, overwrite and move, changing nothing |

HA's SSH key is forced to this script; `run` and `preview` are refused over it. Run `aorus-backup.sh preview` on AORUS after reorganising large folders. The log is `/var/lib/aorus-backup/last_run.log`.

## NAS6TB shutdown script

HA connects to NAS6TB directly with `/config/.ssh/nas6tb_shutdown`. That key is forced to `ha-nas-shutdown.sh`, which accepts only `probe` (a harmless test) and `shutdown`. The script itself does not check for a running backup; `script.aorus_backup_shutdown_nas6tb_guarded` does that in HA.

A NAS6TB firmware update or reset may remove the script or key. Reinstall it as `/root/ha-nas-shutdown.sh`, run `chmod 700` on it, and restore the `authorized_keys` line shown in its header.

## Entities

| Entity | Meaning |
|---|---|
| `sensor.aorus_backup` | `idle`, `running`, `error` (AORUS is up but the status poll failed) or `unavailable` (AORUS is off), polled every 120 s. Attributes: `current` (share being copied), `progress` (of that share), `result`, `message`, `files`, `bytes`, `duration`, `last_success`, `nas_up` |
| `sensor.aorus_backup_progress` | Progress of the current share; 100% after a successful run |
| `sensor.aorus_backup_last_success` | Last run in which every share succeeded |
| `sensor.aorus_backup_last_result` | `ok` or `failed`, with `message` |
| `sensor.aorus_backup_last_copied` | Data copied in the last run (GiB, labelled GB) |
| `sensor.aorus_backup_last_duration` | Minutes |
| `binary_sensor.aorus_online` | The SSH status poll works |
| `binary_sensor.nas6tb_online` | NAS6TB answers on TCP 445 |
| `binary_sensor.aorus_backup_overdue` | Last success is more than 3 days old; unavailable until the first success |

Last-run values are kept while AORUS is off.

## Automations

| Automation | Behaviour |
|---|---|
| `AORUS Backup - Auto Start` | Starts a run when both hosts are online, the script is idle and the backup is overdue. Re-checked every 15 minutes |
| `AORUS Backup - Failure Alert` | Persistent notification when a run fails |
| `AORUS Backup - Shut Down NAS6TB` | Shuts NAS6TB down when a run has just finished successfully |

NAS6TB is switched on by hand; `aorus_backup_overdue` on the dashboard shows when that is needed.

## Actions and dashboard

| Action | Behaviour |
|---|---|
| `shell_command.aorus_backup_start` | Start a run now |
| `shell_command.aorus_backup_shutdown_aorus` | Shut down AORUS (refused during a backup) |
| `script.aorus_backup_shutdown_nas6tb_guarded` | Shut down NAS6TB unless a backup is running or its state cannot be confirmed |

The dashboard is UI-managed (`/nas-backup`). Buttons:

```yaml
square: false
type: grid
columns: 1
cards:
  - type: tile
    entity: sensor.aorus_backup
    name: Start AORUS Backup
    icon: mdi:backup-restore
    hide_state: true
    vertical: true
    tap_action:
      action: perform-action
      perform_action: shell_command.aorus_backup_start
      confirmation:
        text: Start an AORUS backup now?
    features_position: bottom
  - type: tile
    entity: binary_sensor.aorus_online
    name: Shut down AORUS
    icon: mdi:server-off
    hide_state: true
    vertical: true
    tap_action:
      action: perform-action
      perform_action: shell_command.aorus_backup_shutdown_aorus
      confirmation:
        text: Shut down AORUS? This also stops its VMs.
    features_position: bottom
  - type: tile
    entity: binary_sensor.nas6tb_online
    name: Shut down NAS6TB
    icon: mdi:harddisk
    hide_state: true
    vertical: true
    tap_action:
      action: perform-action
      perform_action: script.aorus_backup_shutdown_nas6tb_guarded
      confirmation:
        text: Shut down NAS6TB?
    features_position: bottom
```

After changing `shell_command` entries, run `ha core check` and restart Home Assistant.
