# Home Server Inventory and Storage Benchmarks

Reference for planning self-hosted applications and backup routines.
Benchmarks measured on **2026-12-30**; configuration re-verified on **2027-01-02**. Serial numbers, MAC addresses and credentials are intentionally omitted.

## Summary

| Server | IP | Always on | OS | CPU | RAM | Network |
|---|---|---|---|---|---|---|
| **AP34** | 192.168.8.60 | Yes (Home Assistant host) | Home Assistant OS (Linux 6.18) | Intel Celeron N3450, 4 cores, 1.1 GHz (burst ~2.0 GHz) | 3.7 GB (+1.2 GB swap) | 1 x Ethernet |
| **AORUS** | 192.168.8.51 | No | Proxmox VE 9.3.1 (kernel 7.0.14-37-pve) | AMD Ryzen 5 5600G, 6C/12T | 32 GB DDR4-3200 (2 x 16 GB Kingston) | Realtek 2.5GbE, linked at 1 Gbps |
| **NAS6TB** | 192.168.8.50 | No | Debian 5.0 / WD firmware 02.43.10-048, Linux 2.6.32 (2012) | AMCC APM82181 PowerPC, 800 MHz, 1 core | 256 MB | 1 Gbps full duplex |

## AP34 (192.168.8.60) - Home Assistant OS, always on

- **Board:** small Intel Apollo Lake box (xHCI controller 8086:5aca; USB 2 root hub with 8 ports and a separate USB 3 root hub with 7 ports; Intel Bluetooth 8087:0a2a).
- **System disk:** 64 GB eMMC (`DF4064`, `mmcblk1`), 8 partitions. About 57 GB data partition, 17 GB used. Holds the OS, HA config, add-ons, backups and `/share`.
- **Software (2027-01-02):** Home Assistant OS 19.0, Core and Supervisor 2026.12.4; healthy and up to date.
- **Add-ons:** ESPHome 2026.12.3, Samba 12.11.0 (shares `backup`, `config`, `media`, `share`), Tailscale 0.32.3 and [Transmission](transmission_ap34_storage.md) 1.3.0, all running and starting on boot. **Terminal & SSH** 10.6.0 (`core_ssh`, port 22, key-only login, extra packages `iperf3` and `samba-client`) is manual start and normally stopped.
- **HA backups:** daily, to local storage and OneDrive, keeping 2 backups.
### Attached USB storage

As of 2027-01-02 only the Toshiba drive is attached: `/share/Ventoy`, 44 GB used, holding ISO images and `TorrentFiles`. The host log warns that the exFAT volume was not properly unmounted; run `fsck` on it. The Kingston 2 TB drive was unplugged on purpose, so `/share/NSwitch` is gone. The table and port map below record the 2026-12-30 arrangement.

| Device | Drive | Capacity | Enclosure | Link | Filesystem | Mounted as |
|---|---|---|---|---|---|---|
| `sda` | Toshiba KSG60ZMV512G M.2 2280 SATA SSD | 512 GB (477 GB usable) | JMicron USB-to-ATA bridge (152d:0578) | USB 3 SuperSpeed (5 Gbps), port `usb 2-3` | exFAT, Ventoy layout (data + 32 MB `VTOYEFI`) | `/share/Ventoy`, 12 GB used |
| `sdb` | Kingston SNV2S2000G M.2 NVMe SSD | 2 TB (1.8 TiB) | Realtek RTL9210B-CG (0bda:9210) | USB 3 SuperSpeed (5 Gbps), port `usb 2-2` | exFAT | `/share/NSwitch`, 546 GB used |

(Device letters and ports change when drives are re-plugged. Values above are from the last arrangement, 2026-12-30 15:11.)

USB 3 port map (physical location):

| Kernel port | Location | Currently used by |
|---|---|---|
| `usb 2-1` | Back | free |
| `usb 2-2` | Side, near the front | Kingston 2 TB |
| `usb 2-3` | Side, near the back | Toshiba 512 GB |

Notes:
- The AP34 has one USB 3 bus (Bus 2, 7 ports) and one USB 2 bus (Bus 1, 8 ports). A USB 3 enclosure on a bad cable silently falls back to Bus 1 (USB 2). Check `usb 2-x ... SuperSpeed` in the host log to confirm.
- Both enclosures use the `usb-storage` driver (not UAS), which limits queue depth.
- The 2 TB enclosure first ran at USB 2 speed (37 MiB/s write) because of a poor cable (`usb usb2-port3: Cannot enable. Maybe the USB cable is bad?`). After changing the cable it links at SuperSpeed and reaches the gigabit limit. The cable was the fault, not the port or drive.
- exFAT has no journal. The 2 TB volume was flagged "not properly unmounted" after being unplugged. Always stop or unmount before unplugging.

### Benchmarks

Local access to the USB drives is blocked inside add-ons, so both were tested **over the network** from AORUS (see the network section below). Both reach the gigabit limit, so the real local speed of each drive is higher than shown.

| Test | Result | Notes |
|---|---|---|
| eMMC system disk (fio, 4 GB file, direct I/O) | write 60 MiB/s, read 175 MiB/s, 4K random read ~5.5k IOPS, 4K random write ~2.1k IOPS | Approximate: run while Home Assistant was active; random read partly cached |

## AORUS (192.168.8.51) - Proxmox VE host, not always on

### Current state (2027-01-02)

- Proxmox VE 9.3.1 on the 1 TB NVMe. Windows is no longer installed. `power-tune.service` is active, `nic0` links at 1 Gbps with wake-on-LAN enabled, and the installed `aorus-backup.sh` matches the repo copy.
- **LXC 100 `nas`** (192.168.8.49): 2 cores, 1 GB RAM, Samba 4.22.11. See [Samba reference](adding_a_samba_share.md).
- **VM 200 `win11`:** Windows 11 Pro 22H2, 6 cores, 8 GB RAM, 128 GB disk, guest agent on. Does not start at boot; shutdown timeout 600 s. Used for OneDrive.
- **LXC 101 `apps`** (192.168.8.48): 8 cores, 8 GB RAM, 2 GB swap, 220 GB disk (36 GB used), Docker 26.1.5, Compose 2.26.1. All containers restart automatically:

| Container | Version | Address | Compose folder |
|---|---|---|---|
| `immich_server`, `immich_machine_learning` | 4.0.1 | `:2283` | `/opt/immich` |
| `immich_postgres` | PostgreSQL 19 (VectorChord 1.5.0) | internal | `/opt/immich` |
| `immich_redis` | Valkey 9 | internal | `/opt/immich` |
| `jellyfin` | 12.4.0 | `:8096` | `/opt/jellyfin` |
| `immich-pet-tagger` | 1.11.0 (CPU) | `192.168.8.48:2287` | `/opt/pet-tagger` |

| Disk | Used | Free | SMART |
|---|---|---|---|
| Z: `/mnt/disk-z` (Seagate 3 TB) | 2.0 TB (72%) | 783 GB | Passed, 0 reallocated, 916 h |
| Y: `/mnt/disk-y` (WD Green 3 TB) | 2.1 TB (76%) | 698 GB | Passed, **14 reallocated** (unchanged), 4,414 h |
| Gigabyte 1 TB NVMe | root 6.9 of 94 GB; LVM-thin 26% | | Passed, 1% wear |
| Samsung 119 GB NVMe | unused | | Passed, 6% wear |

#### Pet tagger

[immich-pet-tagger](https://github.com/tedornitier/immich-pet-tagger) adds pets to Immich as people. It has **no login**, so keep it LAN-only. Its Immich API key is in `/opt/pet-tagger/.env` and its data in `/opt/pet-tagger/data`. Each pet needs reference photos added in its web UI before scans match anything. Logs: `docker logs -f immich-pet-tagger`.

### Hardware and Windows-era record (2026-12-30)

The disk table, SMART comparison and local benchmarks below were taken before or during the Proxmox migration.

- **Board:** Gigabyte B550I AORUS PRO AX, BIOS FCc (2023-09-20).
- **GPU:** AMD Radeon Graphics (integrated, Ryzen 5 5600G).
- **Power plan:** Balanced.
- **Services:** WSL installed. Docker is not installed. SSH is key-only (admin key). Shares exposed: `Temp`, `V$`, `Y$`, `Z$`, plus the admin shares.

| Disk | Model | Type | Capacity | Volume | Free | Health |
|---|---|---|---|---|---|---|
| 3 | Gigabyte AG450E1024-G | NVMe SSD | 954 GB | C: (boot, 800 GB NTFS) | 672 GB | Healthy |
| 2 | Samsung MZFLV128HCGR (OEM) | NVMe SSD | 119 GB (128 GB) | D: NTFS, 119 GB | 111 GB (nearly empty) | Healthy, 40 C, wear 0% |
| 0 | Seagate ST3000DM007 | SATA HDD, SMR | 3 TB (2795 GB) | Z: `HDD2` NTFS | 862 GB | Healthy, 877 power-on hours |
| 1 | WD WD30EZRS (WD Green) | SATA HDD | 3 TB (2795 GB) | Y: `HDD1` NTFS | 698 GB | Healthy, 4,378 power-on hours, **14 reallocated sectors** |

Watch item: the WD Green (Y:) is old and has 14 reallocated sectors. Do not rely on it as the only copy of anything.

#### SMART comparison of the two 3 TB drives (smartctl on Proxmox, 2026-12-30)

| Attribute | Z: Seagate ST3000DM007 (SMR, 5,425 rpm) | Y: WD WD30EZRS (Caviar Green) |
|---|---|---|
| Overall health | PASSED | PASSED |
| Power-on hours | 877 | 4,378 |
| Power cycles / start-stop | 379 / 504 | 854 / 2,879 |
| Reallocated sectors (5) | 0 | **14** (threshold 140, value 200) |
| Reallocated events (196) | n/a | 14 |
| Pending sectors (197) | 0 | 0 |
| Offline uncorrectable (198) | 0 | 0 |
| CRC errors (199) | 0 | 0 |
| Temperature | 35 C | 32 C |
| Local speed (write / read) | 113 / 119 MB/s | 88 / 91 MB/s |

**Verdict:** Z: is faster and cleaner, so it holds the main data (Immich library). Y: is passing but has 14 reallocated sectors; keep only data with another copy on it and re-check the reallocated count periodically (a rising count means replace the drive). Z: is SMR, so sustained random writes are its weak spot; photo uploads are mostly sequential and are fine.

### Benchmarks (DiskSpd 2.2, 8 GB file, unbuffered, 25 s per test, one drive at a time)

| Drive | Seq write 1 MiB QD8 | Seq read 1 MiB QD8 | Random read 4K QD32 | Random write 4K QD32 |
|---|---|---|---|---|
| **Y: WD30EZRS** | 84 MiB/s | 87 MiB/s | 290 IOPS (1.1 MiB/s) | 232 IOPS (0.9 MiB/s) |
| **Z: ST3000DM007** | 120 MiB/s | 123 MiB/s | 271 IOPS (1.1 MiB/s) | **60 IOPS (0.2 MiB/s)** |

Disk 2 (D: Samsung NVMe), 8 GB file, unbuffered, write-through for writes:

| Drive | Seq write 1M QD8 | Seq read 1M QD8 | Random read 4K QD32 x4 threads | Random write 4K QD32 x4 threads |
|---|---|---|---|---|
| **D: Samsung MZFLV128** | 148 MiB/s | 1,194 MiB/s | 260,541 IOPS (1,018 MiB/s) | 37,720 IOPS (147 MiB/s) |

Notes:
- D: reads fast but sustained writes are slow (about 148 MiB/s write-through), which is typical for an old OEM NVMe with no DRAM cache. Fine for scratch, cache or VM images that mostly read.
- The Seagate ST3000DM007 is a shingled (SMR) drive. Its random-write collapse (60 IOPS, 544 ms average latency) is the SMR signature. Avoid it for databases, VM disks and many small writes. It is fine for large sequential backups.
- The WD Green was about 75% full during the test, so it was running on slower inner tracks.
- **C: NVMe** was not benchmarked locally, only over the network.

## NAS6TB (192.168.8.50) - WD My Book Live style NAS, not always on

- **Hostname:** `NAS6TB` (6 TB drive).
- **Hardware:** AMCC APM82181 (PowerPC 44x, "apollo3g"), 800 MHz, 256 MB RAM, 500 MB swap. Very little free memory.
- **OS:** Debian 5.0 with WD firmware 02.43.10-048 (2012 kernel 2.6.32). OpenSSH 5.1p1 (accepts only `ssh-rsa` / `ssh-dss` host keys, so modern SSH clients need `-o HostKeyAlgorithms=+ssh-rsa -o KexAlgorithms=+diffie-hellman-group14-sha1`). Samba (`smbd`) installed.
- **Network:** 1 Gbps full duplex.
- **Disk:** one WDC WD60EFRX-68L0BN1 (WD Red 6 TB, 5700 rpm, SATA 3 Gb/s).
  - `sda1`/`sda2`: 2 GB each, software RAID1 (`md0`, root, ext3).
  - `sda3`: 500 MB swap.
  - `sda4`: 5.5 TB ext4 mounted at `/DataVolume`, 4.1 TB used, 1.5 TB free (74% full).
- **SMART (2027-01-02):** passed. 36,044 power-on hours (about 4.1 years), 0 reallocated sectors, 0 pending sectors, 37 C. On 2026-12-30: 0 CRC errors, no logged errors, 3,103 power cycles and 14,482 load cycles.
- **Running services (2027-01-02):** SSH, Apache (web UI), Samba, NFS, AFP, UPnP and mDNS. Transmission and Twonky are not running.
- **Shares:** `CharlesFiles`, `Immich` (backup target), `LittleTortle`, `NSwitch`, `PCGames`, `Public`, `Videos`. `PaT`, `TorrentFiles` and `FancyPictures` were removed on purpose.

### Benchmarks (local to the NAS, `dd` with direct I/O, no network involved, 1.5 TB free)

| Test | Result |
|---|---|
| Raw disk read (`hdparm -t --direct`, 500 MB) | 166 MB/s |
| Sequential write, 1 MiB blocks, 2 GiB | 82.6 MB/s |
| Sequential read, 1 MiB blocks, 2 GiB | 155 MB/s |
| Sequential write, 128 KiB blocks, 1 GiB | 97.1 MB/s |
| 4 KiB synchronous writes | 304 kB/s (about 74 IOPS) |

Notes:
- Over the network the NAS is limited by its 800 MHz CPU and 256 MB RAM, not by the disk (see the network table: 28 MiB/s write, 42 MiB/s read).
- The drive is healthy but nearly 75% full. Plan capacity before adding new backup jobs.
- **Verdict: no longer suitable as the primary NAS.** It is about 4 times slower than the gigabit link, has about 100 random IOPS, runs a 2012 OS and kernel with SMB1/SMB2 only and an old SSH, and cannot run Docker or modern apps. Use it only as a secondary or cold backup target.

## Network read/write benchmarks (SMB over wired gigabit)

All drives, over wired gigabit SMB (SMB3 where supported; NAS6TB's Samba 3.6 tops out at SMB 2.0), one drive at a time. The 1 Gbps ceiling is about 112 MiB/s.

| Server | Drive | Seq write | Seq read | 4K rand read | 4K rand write | Client / method |
|---|---|---|---|---|---|---|
| AP34 | Kingston 2 TB NVMe (USB 3) | 112.4 MiB/s | 111.0 MiB/s | 2,996 IOPS | 2,969 IOPS | AORUS, DiskSpd |
| AP34 | Toshiba 512 GB SATA (USB 3) | 112.3 MiB/s | 110.8 MiB/s | 2,947 IOPS | 3,330 IOPS | AORUS, DiskSpd |
| NAS6TB | WD Red 6 TB | 28.3 MiB/s | 41.9 MiB/s | 122 IOPS | 96 IOPS | AORUS, DiskSpd |
| AORUS | Y: WD30EZRS 3 TB HDD | 98.0 MiB/s | 99.2 MiB/s | 6,758 IOPS | 2,630 IOPS | Wired PC, DiskSpd |
| AORUS | Z: ST3000DM007 3 TB HDD (SMR) | 67.9 MiB/s | 87.1 MiB/s | 5,263 IOPS | 3,810 IOPS | Wired PC, DiskSpd |
| AORUS | C: Gigabyte 1 TB NVMe | 109.5 MiB/s | 101.8 MiB/s | 6,782 IOPS | 6,491 IOPS | Wired PC, DiskSpd |
| AORUS | D: Samsung 119 GB NVMe | 96.1 MiB/s | 100.9 MiB/s | 6,341 IOPS | 6,114 IOPS | Wired PC, DiskSpd |

Methods:
- **All rows:** DiskSpd 2.2, SMB3, remote caching off (`-Sr`), single thread, 1 MiB QD4 sequential and 4K QD8 random, 4 GB file, one drive at a time.
- **AP34 and NAS6TB rows:** client was AORUS (wired).
- **AORUS rows:** client was a wired Windows PC (1 Gbps Ethernet; it tops out near 100 MiB/s, a little below AORUS and AP34 at 112 MiB/s).

Notes:
- Every drive except the NAS is at or near the gigabit limit on sequential reads. Z: (SMR) is slowest on writes (68 MiB/s).
- AORUS random 4K figures (about 2,600 to 6,800 IOPS) are far above what the HDDs can do locally (about 250 IOPS, see the AORUS local table) because the 4 GB test file is served from AORUS's 32 GB RAM cache. Treat them as network round-trip limits, not disk limits. The HDD rows show cached, not raw, random speed.
- A cross-check from AP34 (`smbclient`, 3 GiB sequential) gave write 92 to 96 MiB/s and read 110 to 111 MiB/s on all four AORUS drives, which agrees.
- The AP34 4K figures (about 3,000 IOPS) are limited by SMB round-trip latency, not the drives.
- The 2 TB Kingston on a bad cable (USB 2) measured only 37 MiB/s write and 29 to 52 MiB/s read.
- NAS6TB is CPU-bound (800 MHz): 28 to 42 MiB/s over the network against 83 to 155 MB/s locally.

### Re-test after the Proxmox migration (2026-12-30, MB/s, sequential, whole-second timing)

AORUS now runs Proxmox with Samba in LXC 100 (`\\192.168.8.49`). The Windows-era AORUS rows above are history.

| Test | Result |
|---|---|
| iperf3 AP34 to AORUS (wired) | 932 Mbit/s send, 938 Mbit/s receive (full gigabit) |
| AP34 to Samba share on Y: (`smbclient`) | write about 102, read 64 |
| AP34 to Samba share on Z: | write about 102, read 93 |
| AORUS pulling from AP34 (SMB) | read 113, write 48 to 57 (limited by AP34's eMMC) |
| Local on AORUS, Y: (WD Green) | write 88, read 91 |
| Local on AORUS, Z: (Seagate SMR) | write 113, read 119 |
| This PC over Wi-Fi to Samba, Y: | write 14, read 47 |
| This PC over Wi-Fi to Samba, Z: | write 9, read 44 |

The wired network is not the limit. Wi-Fi clients are the slow part, so use a wired PC for bulk copies. AP34 timings use whole seconds because its busybox `date` has no `%N`.

## Planning takeaways

| Role | Best fit | Why |
|---|---|---|
| Always-on services, HA | AP34 eMMC | Always on, but only 3.7 GB RAM and a slow eMMC. Keep heavy apps off it. |
| Fast storage / scratch | AORUS NVMe (C:) | Not benchmarked here, but far faster than every other disk |
| Primary NAS / file share | AP34 USB drives (or a new NAS) | Both USB drives saturate gigabit. NAS6TB is too slow for this role. |
| Bulk backups, media | AORUS Z: (sequential only), AP34 2 TB USB | Large capacity. Avoid random-write workloads on Z: (SMR) |
| Secondary / cold backup copy | NAS6TB | Separate device with a healthy 6 TB drive, 1.5 TB free, but slow (28 MiB/s write) |
| Do not rely on as only copy | AORUS Y: (WD Green) | Old, logged read errors |

The AP34 2 TB drive now runs at USB 3 (about 3 times faster than before the cable change). Both AP34 USB drives are good, network-limited backup targets.

## Planned roles and AORUS migration (proposal, 2026-12-30)

This section is the original proposal, kept as history. For the current setup see the sections from "Implemented on AORUS" onwards.

All three machines are on a portable power station, which acts as a UPS.

| Server | Planned role | Power |
|---|---|---|
| AP34 | Home Assistant OS, torrent client, orchestrates wake-up, backup and shutdown | Always on |
| AORUS | Proxmox host, primary NAS (Samba) | On demand (wake-on-LAN) |
| NAS6TB | Backup target for AORUS | Powered by an HA smart plug only during backups |

### AORUS facts that shape the plan

- **CPU/GPU:** Ryzen 5 5600G has an iGPU, so the board has video output without a graphics card (the discrete GPU was sold). Proxmox can be installed and managed without extra hardware.
- **Board:** mini-ITX B550I AORUS PRO AX, 2 x 16 GB DDR4-3200, Realtek 2.5GbE (links at 1 Gbps; the switch or the peer is the limit). BIOS FCc (2023).
- **Windows boot files** (EFI System Partition, 100 MB) are on **disk 3, the 1 TB NVMe (C:)**, not on D:. So D: can be wiped for Proxmox without touching Windows. C: has no BitLocker.
- **Hibernation is off**, so Fast Startup is not active and NTFS volumes are shut down cleanly (Linux can mount Y: and Z: read/write).
- **Disk usage:** Y: 698 GB free of 2,795 GB, Z: 862 GB free of 2,795 GB. About 4 TB of the 5.6 TB is used, mostly the NAS6TB copy.
- **Current backup:** `balong-NAS3TB_Backup.bat` (in OneDrive), run by hand over RDP, uses `robocopy /MIR /R:0 /W:0`. It does both directions: AORUS user data (OneDrive, documents, games, LaunchBox) to the NAS `CharlesFiles` share, and NAS shares (`CharlesFiles`, `FancyPictures`, `LittleTortle`, `PaT`, `Public`, `TorrentFiles\torrents-Backup`, `Videos`) to Z:, with `PCGames` and `NSwitch` to Y:. `/MIR` deletes files at the destination that are missing at the source, so reversing the direction needs care.
- **NAS6TB SMB:** verified on the NAS (Samba 3.6.5, `/etc/samba/smb-global.conf`): `max protocol = SMB2`, `min protocol = CORE`, NTLMv2, no signing. So it serves SMB 2.0 (not SMB1 only), which is why Windows with the SMB1 client disabled works. On Linux use `mount -t cifs -o vers=2.0`.
- **NAS6TB data (2026-12-30):** 4.0 TB used of 5.5 TB. Shares: `CharlesFiles` 2.5 TB, `Videos` 1.2 TB, `PaT` 320 GB, `TorrentFiles` 34 GB, `FancyPictures` 7.6 GB, `LittleTortle` 4.8 GB, `Public` empty. This is mirrored to Y: and Z: on AORUS (about 4 TB used of 5.6 TB), so there are two copies today.

### Proposed layout

- **Proxmox on D: (119 GB NVMe).** Leave Windows on C: untouched. Windows stays bootable bare-metal, so going back to gaming means booting C: (no restore or P2V needed). Take a full image of C: first (Veeam Agent or Macrium) and keep it on the AP34 2 TB drive, not on NAS6TB (too slow).
- **C: NVMe** keeps Windows. Add VM or container storage later by shrinking C: if needed (670 GB free of 800 GB).
- **Y: and Z:** keep NTFS at first (mount with `ntfs3`). Move to ext4 or XFS later once the data has a verified second copy. Z: is SMR, so avoid ZFS or RAID resilvers on it. Y: has logged read errors, so the NAS6TB copy matters.
- **Samba** in a Proxmox LXC with bind mounts (lightest), or OpenMediaVault in a VM with disks passed through by ID.
- **Backup to NAS6TB:** rsync over a CIFS mount (SMB 2.0) from a cron or HA-triggered job, with `--dry-run` and a `--delete` limit first. Snapshots or a retention folder protect against accidental deletion. NAS6TB write speed (28 MiB/s) means the first full copy of about 4 TB takes days. Incrementals are quick.
- **HA flow (later):** wake AORUS (WoL), smart plug on for NAS6TB, wait for ping, run backup, SSH shutdown NAS6TB, wait for ping loss, plug off, shut down AORUS. Gate it on battery SOC (for example above 90%) to fit the solar automations.
- A cache NVMe for the NAS gives little at gigabit (the HDDs already reach about 100 MiB/s and 32 GB RAM caches reads). A 2.5 GbE switch and NIC on NAS6TB's side would help more, but NAS6TB only has 1 GbE.

### NAS6TB share permissions (to reproduce on the new Samba)

Users on NAS6TB: `Administrator` (Charles), `kodi`, `Pat`. Passwords are not recorded here. This records the 2026-12-30 permissions; `PaT`, `TorrentFiles` and `FancyPictures` have since been removed from NAS6TB.

| Share | Administrator | Pat | kodi |
|---|---|---|---|
| `CharlesFiles` | read/write | none | none |
| `TorrentFiles` | read/write | none | none |
| `FancyPictures` | read/write | read-only | none |
| `LittleTortle` | read/write | read/write | none |
| `PaT` | read/write | read/write | none |
| `Videos` | read/write | read/write | read-only |
| `Public` | guest read/write | guest read/write | guest read/write |

### Implemented on AORUS (Proxmox, 2026-12-30)

- Proxmox VE 9.3 installed on the 1 TB Gigabyte NVMe (the original Windows C: disk was overwritten by mistake during install; the 119 GB Samsung is wiped and free). Free no-subscription repositories enabled, wake-on-LAN set on `nic0` (also enable it in BIOS).
- Y: and Z: (NTFS) are mounted on the host at `/mnt/disk-y` and `/mnt/disk-z` (`ntfs3`, uid/gid 101000 = container uid/gid 1000).
- LXC 100 `nas` (Debian 13, unprivileged, 2 cores, 1 GB RAM, starts on boot, 192.168.8.49) runs Samba 4.22 with SMB2 minimum. Y: and Z: are bind-mounted at `/srv/disk-y` and `/srv/disk-z`. All files are accessed as the container user `nasdata`; Samba users `administrator` and `pat` use the NAS6TB password hashes; `kodi` was later renamed `X75H` (see [Samba reference](adding_a_samba_share.md)).
- `CharlesFiles`, `LittleTortle`, `Immich` (renamed from `PaT`; the folder on disk is now `Immich` too) and `Videos` are on Z:. `PCGames` and `NSwitch` (originally inside `CharlesFiles`) are separate shares on Y:. The AORUS `TorrentFiles` share was removed on 2027-01-01; the NAS6TB `TorrentFiles` share is separate. `FancyPictures` and `Public` are not shared.

### Immich, Jellyfin and power tuning (Proxmox, 2026-12-30)

- **LXC 101 `apps`** (Debian 13, unprivileged with nesting, 4 cores, 8 GB RAM, 120 GB thin disk on the NVMe pool, starts on boot, 192.168.8.48; later 10 cores, 12 GB RAM, 220 GB disk). Docker with:
  - **Immich** at `http://192.168.8.48:2283` (server, machine learning, Redis, PostgreSQL). The database and thumbnails are on the NVMe-backed container disk under `/opt/immich`; the library is on the HDD (next bullet). The DB password is generated and kept only in `/opt/immich/.env` inside the container.
  - **Immich storage:** the `Immich` share (Z:, `/mnt/disk-z/balong-NAS6TB/Immich`) is bind-mounted writable at `/media/immich` (CT 101 `mp1`) and used as Immich's `library` folder (`/data/library`), so phone uploads land on the HDD and are visible through `\\192.168.8.49\Immich`. Storage template `{{y}}/{{MM}}/{{dd}}/{{filename}}`; storage labels `taLong` (Pat) and `baLong` (admin), so uploads land in `taLong\YYYY\MM\DD`. Thumbnails, encoded video, profile pictures, backups and the database stay on the NVMe. The `immich-server` container runs as uid 1000 (the NTFS mount owner). There is no external library; the old read-only `/external/pat` mount was removed.
  - **Jellyfin** at `http://192.168.8.48:8096`. Config and cache in `/opt/jellyfin`. The NAS `Videos` share is mounted read-only at `/media/videos`.
  - The Ryzen iGPU (`/dev/dri/renderD128`, VA-API via `radeonsi`) is passed into the container for hardware transcoding. Jellyfin VAAPI is enabled and verified; in Immich enable hardware transcoding in Administration > Video Transcoding.
  - First login creates the admin account (the first user to register).
- **Power tuning** (host service `power-tune.service`, applied at boot): CPU governor `powersave` with energy preference `balance_power` (`amd-pstate-epp`), PCIe ASPM `powersupersave`, SATA link power management `med_power_with_dipm` where supported. HDDs (Y:, Z:) spin down after 30 minutes idle (`hdparm -S 241` via a udev rule). USB autosuspend is left off for the two USB drives.
- The Windows 11 VM was postponed. The VirtIO driver ISO is already in `local:iso/virtio-win.iso`.
- **IP note:** the router's DHCP pool is 192.168.8.50 to 192.168.8.99, so 192.168.8.51, .59 and .60 are inside it. Reserve them in the router later, or move to addresses outside the pool.

### PaT re-import through Immich (2026-12-30 to 31) - completed

- The old PaT photos (8,196 files, 320 GiB) were copied to the 2 TB USB drive at `/mnt/usb2t/PaT-backup` (rsync, verified identical). The NAS6TB original `\\192.168.8.50\PaT` also has 8,196 files.
- They were uploaded as Pat with the Immich CLI (7,988 media files, 208 non-media), so the storage template organised them under `taLong\YYYY\MM\DD`: **7,863 files**. About 125 files were identical duplicates and were skipped by checksum (all 79 unmatched-by-name files were confirmed by SHA-1 to exist in Immich). 8,196 = 7,863 + 125 + 208.
- **Lesson:** the first run filled CT 101's 120 GB root disk. Immich stages every upload on the NVMe (`/opt/immich/library/upload`) and a storage-template job moves it to the HDD later, so a fast import outruns the move on SMR Z:. Fixes: the root disk was grown to 220 GB, the import was re-run with `--concurrency 1`, and one asset database path was corrected by hand. For future bulk imports, size the root disk for the staging area or throttle the CLI.
- Failed jobs are not retried automatically. After clearing the failed counters and re-running Missing, only a handful of real failures remained (about 2 thumbnails and 3 metadata).
- The 208 non-media files were moved to `_NON-MEDIA` in both copies, then removed from the live folder. They remain in `PaT-backup\_NON-MEDIA` and on NAS6TB.
- The old media in the live folder was wiped (everything except `.immich` and `taLong`) after the verification. The folder was renamed from `PaT` to `Immich`; CT 101 `mp1` now points at it, the Samba share path was updated, and the backup mount (`mp2`) and the `/external/pat` mount were removed.
- 17 screensaver pictures from AP34 (`/config/www/screensaver`) were uploaded to the admin account (`baLong`).
- Still open: revoke the admin and Pat API keys, safely unmount `/mnt/usb2t` before unplugging the 2 TB drive, and decide when to remove `PaT-backup`.

#### Known failing files (Immich admin queues, 2026-12-31)

**Resolved:** the files themselves were damaged. Five had byte-identical copies (SHA-1) on NAS6TB `PaT` and the 2 TB backup, so re-uploading could not help; the sixth had no other copy. As the owner authorised, all six were deleted from Immich, `PaT-backup` and NAS6TB `PaT`. The healthy 2.99 GB `DJI_0059.MP4` (`taLong/2020/06/18`) was kept. NAS6TB only speaks SMB 2.0, so it is reachable from AORUS (`mount -t cifs ... vers=2.0`) but not from the Windows PC. The failed counters still need an admin-key `clear-failed`.

| File | Path | Queue | Reason |
|---|---|---|---|
| `20180813_205406.jpg` | `taLong/2018/08/13/` | Thumbnails | Truncated JPEG ("premature end of JPEG image") |
| `20180813_205423.jpg` | `taLong/2018/08/13/` | Thumbnails | Truncated JPEG |
| `20160803_133609.mp4` | `taLong/2016/10/03/` | Metadata | ffprobe error: moov atom not found (corrupt video) |
| `20170704_144301.mp4` | `taLong/2017/08/21/` | Metadata | moov atom not found |
| `DJI_0059.MP4` | `taLong/2021/01/02/` | Metadata | moov atom not found |
| `20171121_092148.mp4` | `taLong/2017/11/21/` | Thumbnails | ffmpeg exit 183 (conversion failed); cause not confirmed, may be a VAAPI issue on this clip |

Other failures seen earlier were transient and cleared by running **Missing**: OCR "Machine learning repository not been setup" (ML container not ready) and thumbnail "Output stream closed" (CT 101 restarted mid-job).

#### Bulk uploads from CharlesFiles (2026-12-31)

- 547 EXIF-dated photos and videos were uploaded (192 to the admin account from the `SGS3` folder; 355 to Pat from NEW YEAR, 100MEDIA, KONTRABIDA MAKE UP, PROJ ALINAGA, Steemit-SteemphAD and SM-N900). Each file was verified in Immich by SHA-1 checksum before the original was deleted.
- 168 of the admin account's assets were identical (same checksum) to Pat's. After the owner confirmed they were his, the 168 copies were removed from Pat's library and the admin copies kept. A recheck found no checksum, name-and-size, or capture-time overlap between the two accounts. Immich's own duplicate finder works only within one account, so cross-account duplicates need a database query.
- A scan of the remaining media in CharlesFiles was kept outside the repo.
- CT 101 was resized to 10 cores and 12 GB. **Lesson:** `/tmp` inside CT 101 is memory-backed, so staging large uploads there caused an out-of-memory kill. Stage on disk (`/var/stage`) instead.

### Immich backup to NAS6TB, run and monitored by Home Assistant (2026-12-31)

- **Target:** `\\192.168.8.50\Immich` on NAS6TB. NAS6TB only speaks SMB 2.0, so the Windows PC cannot reach it; AORUS mounts it with `vers=2.0` at `/mnt/nas6tb-immich`.
- **What is copied:** the photo library (`taLong`, `baLong`, about 346 GB) is mirrored by rsync. Files removed from the source are moved from the live NAS tree into dated folders under `/_deleted-files/` and retained for at least 28 days; they are pruned on the next backup run after they pass that age. Only source-deleted paths are staged—overwritten files are not versioned. A fresh database dump is stored in `_db-backups` (`immich-db-backup-<timestamp>.sql.gz`, newest of each of the last 14 backup days kept). AORUS is not always on, so Immich's own 02:00 dump schedule is switched off (Administration > Settings > Backup); the script takes the dump itself with `pg_dumpall --clean --if-exists` from `immich_postgres` right before each rsync, in the same format Immich's restore expects. Thumbnails and encoded video are regenerated by Immich and not backed up.
- **Script:** originally `immich-backup.sh`; replaced on 2027-01-01 by [`aorus-backup/aorus-backup.sh`](aorus-backup/aorus-backup.sh), which also backs up `Videos`, `CharlesFiles`, `LittleTortle`, `NSwitch` and `PCGames` (the last two became separate NAS6TB shares on 2027-01-01). It keeps state in `/var/lib/aorus-backup/` and the NAS login in `/root/.nas6tb_smb` (root only, not in the repo).
- **HA access:** a dedicated key (`/config/.ssh/aorus_backup` on AP34) whose `authorized_keys` entry on AORUS is forced to that script with `restrict`; HA can use only the allow-listed status, start, and backup-guarded shutdown actions. NAS6TB's separate restricted SSH key and forced shutdown handler are installed and were tested from the HA dashboard.
- **HA side:** package `packages/aorus_backup.yaml` polls `status` every 2 minutes; automations `AORUS Backup - Auto Start`, `Failure Alert` and `Shut Down NAS6TB`.
- **Entity and automation reference:** see [`aorus_backup_ha_entities_and_automations.md`](aorus_backup_ha_entities_and_automations.md).
- **Restore needs both parts:** the files plus the newest database dump from `_db-backups`.

### Immich settings and users (2026-12-30)

- **Storage template:** enabled, `{{y}}/{{MM}}/{{dd}}/{{filename}}`. It applies only to assets uploaded through Immich, not files copied into the share by hand. Changes apply to new assets unless the Storage Template Migration job is run.
- **Transcoding:** VAAPI on `/dev/dri/renderD128`, hardware decoding on.
- **Users:** `baLong` (admin) and `taLong` (Pat, not admin), each with their own storage label. Partner sharing is on both ways. Ownership follows the uploading account, not the file owner on disk.
- **External domain:** `http://192.168.8.48:2283` (affects share links only). Remote access (for example Tailscale) is not set up yet.
- **Left at defaults:** Public Users on (only affects the album-sharing user list), trash 30 days, job concurrency. Immich's own database dump is switched off (the backup script takes it).
- **Third user:** `Fancy Garcia` (`Fancy`) was added for the [FancyPictures import](immich_upload_folder_for_a_user.md).
- **Phone app:** server URL `http://192.168.8.48:2283`. On Android give the app full media access (Settings > Apps > Immich > Permissions > Photos and videos > Allow all); limited access leaves files out of the backup. Backup only copies to the server; nothing is deleted from the phone unless done manually. AORUS is not on 24/7, so the app queues uploads until the server is reachable.
- **Failed jobs** (thumbnails, metadata) are not retried automatically. Run **Missing** on the job card, then clear the failed badge.

### Converting Y: and Z: from NTFS to ext4 (later, one drive at a time)

Do not do this during the Proxmox install. Y: and Z: hold the second copy of the NAS6TB data, so wiping one leaves NAS6TB as the only copy until the data is back.

1. Proxmox is installed with Y: and Z: mounted as NTFS. Confirm Samba, rsync backups to NAS6TB, wake and shutdown all work.
2. Verify each drive against NAS6TB (`rsync --dry-run --checksum`).
3. Convert **Y: first** (old WD Green, read errors): reformat to ext4, copy its share back from NAS6TB (about 14 to 20 hours for 2 TB at 28 to 42 MiB/s), verify again, then repeat for Z:.
4. To reduce the single-copy window, replace Y: with a new drive, or hold the most important shares on the AP34 2 TB drive temporarily.

### Open items (2027-01-02)

- **AP34:** run `chkdsk` on the Ventoy exFAT volume.
- **Immich:** `library/upload` holds six partial videos (about 6 GB) from Patricia's account that no asset references. Five have complete copies in the library; the 3.1 GB one is unreadable and unidentified. Copies for review are in `Immich\_UploadStaging`.
- **VM 200:** Windows is not activated. The OneDrive copy in `CharlesFiles` is manual and incomplete; see the [rclone backup](onedrive_backup_with_rclone.md) plan (parked).
- **Y: (WD Green):** keep checking the reallocated sector count.
- NAS6TB should stay LAN-only (old Samba and SSH).

## How the tests were run

- **AP34:** fio inside a temporary Terminal and SSH add-on for the eMMC. Direct access to the USB devices is blocked there, so they were tested over SMB from AORUS (DiskSpd).
- **AORUS:** DiskSpd 2.2 over SSH, with `-Su` (unbuffered) and 25 s runs per test. The test file was removed afterwards.
- **NAS6TB:** `dd` and `hdparm` over SSH, with `oflag=direct` / `iflag=direct` after dropping the page cache. The test file was removed afterwards.
- **Network tests:** DiskSpd from AORUS to AP34 and NAS6TB (4 GB files on AP34, 2 GB on the NAS), and DiskSpd from a wired PC to AORUS's four drives (4 GB). One target at a time, using temporary SMB logins and shares that were removed afterwards.
- Drives were tested one at a time with no other benchmark running. AP34 and NAS6TB may still have had light background activity.
