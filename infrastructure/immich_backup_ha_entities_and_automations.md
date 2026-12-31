# Immich Backup: Home Assistant Entities, Automations, and Shutdown Actions

This document describes the Home Assistant monitoring and control for the one-way Immich backup from AORUS to NAS6TB.

## Architecture

- **AORUS** (`192.168.8.51`) runs `/usr/local/bin/immich-backup.sh`.
- The script creates a fresh PostgreSQL dump from Immich, then rsyncs the Immich library and dump to NAS6TB.
- **NAS6TB** (`192.168.8.50`) exposes the destination share `\\192.168.8.50\Immich`. AORUS mounts it with SMB 2.0 at `/mnt/nas6tb-immich`.
- Home Assistant on AP34 (`192.168.8.60`) polls the script over SSH, automatically starts a backup only when it is overdue and both devices are reachable, and reports failures. Shutdown actions originate on AP34; the NAS6TB action connects directly to NAS6TB rather than relaying through AORUS.
- The AORUS library is mirrored to NAS6TB. Files removed from the source are moved out of the live library tree into dated folders under `/_deleted-files/` and retained for at least 28 days; they are pruned at the next backup run after they pass that age. The staging step identifies only paths absent from the source, so replacing an existing source file does not archive its previous version. Database dumps are retained separately in `/_db-backups/`, with only the newest 14 kept.
- Immich's own scheduled database dump is disabled. A fresh dump is produced at the beginning of each HA-started backup run.

### File locations

| File | Active location | Repository copy |
|---|---|---|
| HA package (SSH command, 120-second status polling, templates) | `\\192.168.8.60\config\packages\immich_backup.yaml` on AP34/Home Assistant | `C:\Users\C4G\CoPilotTemp\_Personal\HA-Yaml\packages\immich_backup.yaml` |
| AP34 direct NAS shutdown SSH key and pinned NAS host key | `/config/.ssh/nas6tb_shutdown` and `/config/.ssh/nas6tb_shutdown_known_hosts` on AP34 | Not stored in the repository |
| Auto-start automation | Loaded by Home Assistant from `automations.yaml` | `C:\Users\C4G\CoPilotTemp\_Personal\HA-Yaml\automations\immich_backup_auto_start.yaml` |
| Failure-alert automation | Loaded by Home Assistant from `automations.yaml` | `C:\Users\C4G\CoPilotTemp\_Personal\HA-Yaml\automations\immich_backup_failure_alert.yaml` |
| AORUS control script (backup, status, and AORUS shutdown) | `/usr/local/bin/immich-backup.sh` on AORUS | `C:\Users\C4G\CoPilotTemp\_Personal\HA-Yaml\infrastructure\immich-backup\immich-backup.sh` |
| NAS6TB shutdown handler | `/root/ha-nas-shutdown.sh` on NAS6TB | Installed directly on NAS6TB |

The AORUS script is named for its primary job, the Immich backup, but it also handles status polling and guarded AORUS shutdown. The backup process runs independently of HA. Home Assistant invokes the script over SSH and resumes polling from its package after startup.

The package's `shell_command:` entries are SSH wrappers only. Backup start and AORUS shutdown invoke the AORUS script; NAS6TB shutdown connects directly from AP34 to NAS6TB using its restricted key. The rsync and backup logic remains on AORUS.

## Entities

### Backup status and run details

| Entity | Type | Meaning |
|---|---|---|
| `sensor.immich_backup` | Command-line sensor | Live state returned by AORUS: normally `idle` or `running`. HA first checks AORUS TCP port 22; when it is closed, the sensor reports unavailable without generating an expected SSH connection error. SSH errors are still logged if the port is reachable but the SSH command fails. |
| `sensor.immich_backup_progress` | Template sensor, `%` | Current rsync progress while running; reports `100%` after a successful run so HA's two-minute poll cannot miss completion. It becomes unavailable when the live poll is unavailable or there is no successful run to report, while keeping its state numeric whenever available. |
| `sensor.immich_backup_last_success` | Trigger-based template timestamp sensor | Last successful completed run. It reads `last_success` and falls back to `finished` when the result is `ok`. HA displays it in local time (often as a relative age such as “2 minutes ago”). Its cached state is retained while AORUS is unreachable and restored after an HA restart. |
| `sensor.immich_backup_last_result` | Trigger-based template sensor | Last reported result, normally `ok` or `failed`, with its `message` attribute. The cached state and attribute are retained when the live AORUS poll is unavailable and restored after an HA restart. |
| `sensor.immich_backup_last_copied` | Trigger-based template sensor | Amount transferred during the last completed run, rounded to two decimals. Its `files` attribute contains the transferred-file count. Cached values persist while AORUS is unavailable. The value divides bytes by 1,073,741,824 but is labeled `GB`, so it is technically GiB. |
| `sensor.immich_backup_last_duration` | Trigger-based template sensor, minutes | Duration of the last completed run, rounded to one decimal minute. The cached value persists while AORUS is unavailable. |

`sensor.immich_backup` polls every 120 seconds, with a 25-second command timeout. Its raw attributes are:

| Attribute | Meaning |
|---|---|
| `running` | `true` while the backup lock or a matching rsync process is active. |
| `nas_up` | Whether NAS6TB's SMB port (TCP 445) responds. This checks network reachability, not whether the share is writable. |
| `progress` | Latest rsync percentage, or `0` if no percentage has been reported. |
| `started`, `finished`, `last_success` | Unix timestamps in seconds. Zero means no timestamp has been recorded. |
| `result`, `message` | Most recent result and message (`never`, `ok`, or `failed` are typical values). |
| `files`, `bytes` | Files and bytes transferred; reset when a run starts and populated when it completes. |
| `duration` | Last run duration in seconds. |

### Device and schedule status

| Entity | Type | Meaning |
|---|---|---|
| `binary_sensor.aorus_online` | Connectivity binary sensor | `on` when the SSH-backed `sensor.immich_backup` poll is available; `off` when it is unavailable. This is not an ICMP ping. |
| `binary_sensor.nas6tb_smb_reachable` | Command-line binary sensor | Checks TCP port 445 on `192.168.8.50` directly from AP34 every 30 seconds. |
| `binary_sensor.nas6tb_online` | Connectivity binary sensor | Mirrors the direct AP34-to-NAS6TB TCP 445 check, independent of AORUS status. It confirms network reachability, not that the share can be mounted or written. |
| `binary_sensor.immich_backup_overdue` | Problem binary sensor | `on` (shown as **Problem**) when more than 3 days have passed since the cached last-success timestamp. It is unavailable until a successful timestamp is known, rather than treating a missing live poll as an epoch-zero timestamp. `off` means the last successful run was within 3 days. |

The connectivity indicators are separate checks: AORUS Online depends on its SSH status poll, while NAS6TB Online checks the NAS directly from AP34. Therefore, NAS6TB can remain **Connected** while AORUS is off. When both hosts are shut down, the live status and progress mirror `unknown`/`unavailable`, both connectivity sensors show **Disconnected**, and the cached last-success, result, copied amount, and duration remain.

The last completed-run metadata is held by trigger-based template sensors, which restore their last state and attributes after an HA restart. Progress remains tied to the live AORUS poll: it reports the current percentage during a run and `100%` after success.

## Automations

### Immich Backup - Auto Start

**Purpose:** start a backup when the user-configured 3-day interval has elapsed and both AORUS and NAS6TB are reachable.

**Triggers:**

- A state change to `on` for any of:
  - `binary_sensor.aorus_online`
  - `binary_sensor.nas6tb_online`
  - `binary_sensor.immich_backup_overdue`
- A time-pattern trigger every 15 minutes.

**Conditions (all must be true):**

- AORUS is online.
- NAS6TB is online.
- The backup is overdue.
- `sensor.immich_backup` is `idle`.

**Actions:** call `shell_command.immich_backup_start`, wait 5 seconds, then request an immediate update of `sensor.immich_backup`. The script takes the database dump first and then rsyncs the files. AORUS performs the actual work; HA does not transfer the photo data itself.

The 15-minute trigger retries the decision while the required machines are up. The state triggers make the automation responsive when a machine or the overdue flag changes. The script also has its own lock, so it will not start a second run while one is already active.

### Immich Backup - Failure Alert

**Purpose:** create an HA persistent notification when a run fails.

**Trigger:** the `finished` attribute of `sensor.immich_backup` changes.

**Condition:** the `result` attribute of `sensor.immich_backup` is `failed`.

**Action:** create/update a persistent notification with ID `immich_backup_failed`, using the result `message`. It does not notify for a successful run. The automation is in `single` mode.

## Start and shutdown services

The following are **services**, not entity IDs. Do not add them as rows in an Entities card; call them from Developer Tools → Actions or use them as actions on dashboard Button/Tile cards.

| Service | Path and behavior |
|---|---|
| `shell_command.immich_backup_start` | Starts a backup on AORUS regardless of whether the 3-day auto-start interval has elapsed. The AORUS script refuses to start another run if its lock/rsync guard is active and fails if NAS6TB is not reachable or cannot be mounted. |
| `shell_command.immich_backup_shutdown_aorus` | HA connects to AORUS using its restricted SSH key. The AORUS script refuses if a backup/rsync is active, then requests `systemctl poweroff --no-block`. NAS6TB may remain on because its shutdown no longer depends on AORUS. |
| `shell_command.immich_backup_shutdown_nas6tb` | AP34 connects directly to NAS6TB using a dedicated restricted RSA key and pinned host key. NAS6TB's `/root/ha-nas-shutdown.sh` forced-command handler allows only its approved actions. |
| `script.immich_backup_shutdown_nas6tb_guarded` | Dashboard action for NAS6TB shutdown. If AORUS is online, it refreshes backup status and blocks with a persistent notification when a run is active or its state cannot be confirmed. If AORUS is offline, it can still contact NAS6TB directly. |

**Dashboard safety:** add a confirmation prompt to each Button or Tile card. Use `shell_command.immich_backup_shutdown_aorus` for the AORUS button; the AORUS script independently checks the backup lock. Use `script.immich_backup_shutdown_nas6tb_guarded` for NAS6TB; the NAS SSH key is restricted to the forced-command handler.

**Shutdown order:** AP34 can request either shutdown independently, so AORUS no longer has to stay on as a relay for NAS6TB. Do not shut down either host while a backup is running.

The dashboard is UI-managed. A compact Start tile can call the start service:

```yaml
type: tile
entity: sensor.immich_backup
name: Start Immich Backup
icon: mdi:backup-restore
hide_state: true
tap_action:
  action: perform-action
  perform_action: shell_command.immich_backup_start
  confirmation:
    text: Start an Immich backup now?
```

Example button action for AORUS:

```yaml
type: button
name: Shut down AORUS
icon: mdi:server-off
tap_action:
  action: perform-action
  perform_action: shell_command.immich_backup_shutdown_aorus
  confirmation:
    text: Shut down AORUS? This also stops its VMs.
```

For NAS6TB, use the same card with:

```yaml
perform_action: script.immich_backup_shutdown_nas6tb_guarded
```

The dashboard itself is UI-managed and does not need a Lovelace dashboard entry in `configuration.yaml`.

## Operational notes

- **Do not shut down either host during a backup.** AORUS shutdown checks its lock and rsync process on AORUS. NAS6TB shutdown refreshes AORUS status from HA and blocks if the backup is running or cannot be confirmed while AORUS is reachable.
- NAS6TB shutdown is initiated directly from AP34; it remains available when AORUS is already off.
- If AORUS or NAS6TB was off when the backup became overdue, the Auto Start automation waits for both online conditions and retries every 15 minutes.
- If HA restarts, the backup process on AORUS continues independently. HA resumes polling after startup.
- A run can be manually started with `shell_command.immich_backup_start`; this bypasses the auto-start interval but still goes through the AORUS lock and NAS checks.
- After adding or changing `shell_command` definitions in the package, run `ha core check` and restart HA to load the new services. For template-only changes, `template.reload` can reload the template entities. Changes to a UI-managed dashboard are made in the dashboard UI and do not require a package edit.
- After a successful run, the progress sensor shows `100%`. When the AORUS status sensor is `unknown`/`unavailable`, progress mirrors that state; this does not change the retained last-run metadata.
- No passwords, API keys, or private SSH keys belong in this document or the repository.

## Verification record (2026-12-31)

- Initial library backup completed successfully: 5,028 files, 327,548,183,834 bytes.
- Follow-up run after Fancy's upload completed successfully: 2,205 files, 7,616,502,859 bytes, about 469 seconds. The matching 2,205 Fancy assets were copied to NAS6TB.
- SHA-1 comparison of both original `FancyPictures` copies and both Immich `Fancy` folders: each original had 2,292 files and 2,205 unique hashes; each Immich folder had 2,205 files. All original unique hashes were present in Immich, and the AORUS Immich library and NAS6TB backup had 0 relative-path/content mismatches.
- After verification, the NAS6TB `FancyPictures` share and AORUS `/mnt/disk-z/balong-NAS6TB/FancyPictures` copy were removed. The Immich `Fancy` folders remain intact.
- AORUS's backup script refused a simulated AORUS shutdown request while its lock was held.
- NAS6TB's restricted SSH shutdown key and forced-command handler were installed. A `probe` succeeded; pressing its HA shutdown button powered NAS6TB off, and AORUS subsequently reported `nas_up: false` while the backup remained idle.
- The AORUS shutdown button initially caused the SSH connection to disconnect immediately, consistent with the host powering off. The user later shut down both hosts through HA; the dashboard then showed AORUS disconnected and NAS6TB unavailable before the offline-state display change.
- A manual HA-started backup completed successfully: 32 files, 4,216,425,574 bytes, 223 seconds. Both online sensors were `on`, the overdue sensor was `off`, and the backup returned to `idle`.
- A later dashboard-started run also completed successfully; the dashboard showed `100%`, result `ok`, 3.32 GB copied, and 3.1 minutes duration.
- After deploying the corrected package to AP34 and reloading template entities, `sensor.immich_backup_last_success` showed `2026-12-31 16:48:13` local time and `sensor.immich_backup_progress` showed `100%`.
- After both hosts were shut down and the updated templates reloaded, HA reported backup status `unknown`, progress `unknown`, AORUS Online `off`, and NAS6TB Online `off`. Last-success, result, copied amount, duration, and overdue state remained populated (`ok`, 3.32 GB, 3.1 minutes, overdue `off`).
- The direct AP34-to-NAS6TB restricted SSH `probe` returned `nas-shutdown-key-ok`; no shutdown was issued during this test.
