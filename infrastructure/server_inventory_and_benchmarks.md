# Home Server Inventory and Storage Benchmarks

Hardware, services and benchmarks for the home servers.
Benchmarks measured on **2026-12-30**; configuration verified on **2027-01-02**. Serial numbers, MAC addresses and credentials are intentionally omitted.

## Summary

| Server | IP | Always on | OS | CPU | RAM | Network |
|---|---|---|---|---|---|---|
| **AP34** | 192.168.8.60 | Yes | Home Assistant OS (Linux 6.18) | Intel Celeron N3450, 4 cores, 1.1 GHz (burst ~2.0 GHz) | 3.7 GB (+1.2 GB swap) | 1 x Ethernet |
| **AORUS** | 192.168.8.51 | No | Proxmox VE 9.3.1 (kernel 7.0.14-37-pve) | AMD Ryzen 5 5600G, 6C/12T | 32 GB DDR4-3200 (2 x 16 GB Kingston) | Realtek 2.5GbE, linked at 1 Gbps |
| **NAS6TB** | 192.168.8.50 | No | Debian 5.0 / WD firmware 02.43.10-048, Linux 2.6.32 | AMCC APM82181 PowerPC, 800 MHz, 1 core | 256 MB | 1 Gbps full duplex |

All three run on a portable power station, which acts as a UPS. AORUS is started on demand (wake-on-LAN). NAS6TB is powered by a smart plug only during backups.

The router's DHCP pool is 192.168.8.50 to 192.168.8.99, so .51, .59 and .60 are inside it. Reserve them in the router, or move to addresses outside the pool.

## AP34 (192.168.8.60) - Home Assistant OS

- **Board:** small Intel Apollo Lake box (USB 2 root hub with 8 ports, USB 3 root hub with 7 ports, Intel Bluetooth).
- **System disk:** 64 GB eMMC (`DF4064`), about 57 GB data partition, 17 GB used.
- **Software:** Home Assistant OS 19.0, Core and Supervisor 2026.12.4.
- **Add-ons:** ESPHome 2026.12.3, Samba 12.11.0 (shares `backup`, `config`, `media`, `share`), Tailscale 0.32.3 and [Transmission](transmission_ap34_storage.md) 1.3.0, all starting on boot. **Terminal & SSH** 10.6.0 (port 22, key-only) is manual start and normally stopped.
- **HA backups:** daily, to local storage and OneDrive, keeping 2 backups.

### USB storage

Only the Toshiba drive is attached: `/share/Ventoy` (ISO images and `TorrentFiles`). The Kingston drive is unplugged on purpose.

| Drive | Capacity | Enclosure | Filesystem | USB 3 port |
|---|---|---|---|---|
| Toshiba KSG60ZMV512G M.2 SATA SSD | 512 GB | JMicron USB-to-ATA (152d:0578) | exFAT, Ventoy layout | `usb 2-3` (side, near the back) |
| Kingston SNV2S2000G NVMe SSD (unplugged) | 2 TB | Realtek RTL9210B-CG (0bda:9210) | exFAT | `usb 2-2` (side, near the front) |

- `usb 2-1` (back) is free.
- A USB 3 enclosure on a bad cable silently falls back to USB 2 (37 MiB/s write on the Kingston). Check for `usb 2-x ... SuperSpeed` in the host log.
- Both enclosures use `usb-storage` (not UAS), which limits queue depth.
- exFAT has no journal. Stop or unmount before unplugging.

### eMMC benchmark

fio, 4 GB file, direct I/O, run while Home Assistant was active (random read partly cached): write 60 MiB/s, read 175 MiB/s, 4K random read ~5.5k IOPS, 4K random write ~2.1k IOPS.

## AORUS (192.168.8.51) - Proxmox VE

- **Board:** Gigabyte B550I AORUS PRO AX (mini-ITX), BIOS FCc (2023-09-20). Video comes from the Ryzen iGPU.
- **Host:** Proxmox VE 9.3.1 on the 1 TB NVMe. Wake-on-LAN is set on `nic0` (and must be enabled in BIOS).
- **Data disks:** NTFS, mounted at `/mnt/disk-y` and `/mnt/disk-z` (`ntfs3`, uid/gid 101000 = container uid/gid 1000).
- **Power tuning** (`power-tune.service`): CPU governor `powersave` with `balance_power`, PCIe ASPM `powersupersave`, SATA `med_power_with_dipm`, HDD spin-down after 30 minutes. USB autosuspend is off.

| Disk | Used | Free | SMART (2027-01-02) |
|---|---|---|---|
| Z: `/mnt/disk-z` (Seagate 3 TB, SMR) | 2.0 TB (72%) | 783 GB | Passed, 0 reallocated, 916 h |
| Y: `/mnt/disk-y` (WD Green 3 TB) | 2.1 TB (76%) | 698 GB | Passed, **14 reallocated** (unchanged), 4,414 h |
| Gigabyte 1 TB NVMe | root 6.9 of 94 GB; LVM-thin 26% | | Passed, 1% wear |
| Samsung 119 GB NVMe | unused | | Passed, 6% wear |

### Guests

| Guest | Address | Resources | Role |
|---|---|---|---|
| LXC 100 `nas` | 192.168.8.49 | Debian 13, 2 cores, 1 GB RAM | Samba 4.22 file server, starts on boot. See [Samba reference](adding_a_samba_share.md). |
| LXC 101 `apps` | 192.168.8.48 | Debian 13, 8 cores, 8 GB RAM, 2 GB swap, 220 GB disk | Docker 26.1.5, Compose 2.26.1, starts on boot |
| VM 200 `win11` | | Windows 11 Pro 22H2, 6 cores, 8 GB RAM, 128 GB disk | OneDrive. Does not start at boot; shutdown timeout 600 s. |

### Apps in LXC 101

All containers restart automatically.

| Container | Version | Address | Compose folder |
|---|---|---|---|
| `immich_server`, `immich_machine_learning` | 4.0.1 | `:2283` | `/opt/immich` |
| `immich_postgres` | PostgreSQL 19 (VectorChord 1.5.0) | internal | `/opt/immich` |
| `immich_redis` | Valkey 9 | internal | `/opt/immich` |
| `jellyfin` | 12.4.0 | `:8096` | `/opt/jellyfin` |
| [`immich-pet-tagger`](https://github.com/tedornitier/immich-pet-tagger) | 1.11.0 (CPU) | `:2287` | `/opt/pet-tagger` |

- **Immich storage:** `Immich` on Z: is mounted at `/media/immich` and used as the library. The database and thumbnails stay on the NVMe under `/opt/immich`. Secrets are in `/opt/immich/.env`.
- **Immich settings:** storage template `{{y}}/{{MM}}/{{dd}}/{{filename}}`, storage labels `baLong` (admin) and `taLong`. Immich's own database dump is off (the backup script takes it).
- **Jellyfin:** the `Videos` share is mounted read-only at `/media/videos`.
- **Hardware transcoding:** the iGPU (`/dev/dri/renderD128`, VA-API) is passed into the container for Immich and Jellyfin.
- **Pet tagger** has no login, so keep it LAN-only. Its API key is in `/opt/pet-tagger/.env`.
- **Large imports:** Immich stages uploads on the NVMe (`/opt/immich/library/upload`) before moving them to the HDD, so leave room on the root disk. `/tmp` in LXC 101 is memory-backed; stage large files in `/var/stage`.

### Drive health comparison (2026-12-30)

| Attribute | Z: Seagate ST3000DM007 (SMR, 5,425 rpm) | Y: WD WD30EZRS (Caviar Green) |
|---|---|---|
| Overall health | PASSED | PASSED |
| Power-on hours | 877 | 4,378 |
| Power cycles / start-stop | 379 / 504 | 854 / 2,879 |
| Reallocated sectors (5) | 0 | **14** (threshold 140, value 200) |
| Pending sectors (197) | 0 | 0 |
| Offline uncorrectable (198) | 0 | 0 |
| CRC errors (199) | 0 | 0 |
| Temperature | 35 C | 32 C |

Z: is faster and cleaner, so it holds the main data. Do not rely on Y: as the only copy of anything; a rising reallocated count means replace it.

### Local benchmarks

DiskSpd 2.2, 8 GB file, unbuffered, 25 s per test, one drive at a time (run under Windows before the Proxmox install).

| Drive | Seq write 1 MiB QD8 | Seq read 1 MiB QD8 | Random read 4K QD32 | Random write 4K QD32 |
|---|---|---|---|---|
| Y: WD30EZRS | 84 MiB/s | 87 MiB/s | 290 IOPS | 232 IOPS |
| Z: ST3000DM007 | 120 MiB/s | 123 MiB/s | 271 IOPS | **60 IOPS** |
| Samsung 119 GB NVMe (4 threads) | 148 MiB/s | 1,194 MiB/s | 260,541 IOPS | 37,720 IOPS |

- Z: is shingled (SMR): avoid databases, VM disks and many small writes on it. Large sequential writes are fine.
- The Samsung NVMe has slow sustained writes; use it for scratch or cache.
- The 1 TB NVMe was not benchmarked locally.

## NAS6TB (192.168.8.50) - backup target

- **Hardware:** WD My Book Live style NAS, AMCC APM82181 800 MHz, 256 MB RAM, 500 MB swap.
- **OS:** Debian 5.0, WD firmware 02.43.10-048. OpenSSH 5.1p1 needs `-o HostKeyAlgorithms=+ssh-rsa -o KexAlgorithms=+diffie-hellman-group14-sha1`.
- **SMB:** Samba 3.6.5, up to SMB 2.0. On Linux mount with `vers=2.0`. Keep it LAN-only.
- **Disk:** one WD Red 6 TB (WD60EFRX). `md0` (2 x 2 GB RAID1) holds the OS; `/DataVolume` is 5.5 TB ext4, 4.1 TB used (74%).
- **SMART (2027-01-02):** passed, 36,044 power-on hours, 0 reallocated, 0 pending, 37 C.
- **Services:** SSH, Apache (web UI), Samba, NFS, AFP, UPnP, mDNS.
- **Shares:** `CharlesFiles`, `Immich`, `LittleTortle`, `NSwitch`, `PCGames`, `Public`, `Videos`.

### Local benchmarks

`dd` with direct I/O on the NAS itself.

| Test | Result |
|---|---|
| Raw disk read (`hdparm -t --direct`) | 166 MB/s |
| Sequential write / read, 1 MiB blocks, 2 GiB | 82.6 / 155 MB/s |
| Sequential write, 128 KiB blocks, 1 GiB | 97.1 MB/s |
| 4 KiB synchronous writes | 304 kB/s (about 74 IOPS) |

Use it only as a secondary or cold backup: it is CPU-bound over the network and runs an old OS.

## Backup to NAS6TB

AORUS is backed up to NAS6TB with rsync by [`aorus-backup.sh`](aorus-backup/aorus-backup.sh), started and monitored by Home Assistant. Shares, retention, entities and automations are described in [AORUS backup](aorus_backup_ha_entities_and_automations.md).

## Network benchmarks

SMB over wired gigabit (ceiling about 112 MiB/s). DiskSpd 2.2, caching off (`-Sr`), single thread, 1 MiB QD4 sequential and 4K QD8 random, 4 GB file (2 GB on NAS6TB).

| Server | Drive | Seq write | Seq read | 4K rand read | 4K rand write | Client |
|---|---|---|---|---|---|---|
| AP34 | Kingston 2 TB NVMe (USB 3) | 112.4 MiB/s | 111.0 MiB/s | 2,996 IOPS | 2,969 IOPS | AORUS |
| AP34 | Toshiba 512 GB SATA (USB 3) | 112.3 MiB/s | 110.8 MiB/s | 2,947 IOPS | 3,330 IOPS | AORUS |
| NAS6TB | WD Red 6 TB | 28.3 MiB/s | 41.9 MiB/s | 122 IOPS | 96 IOPS | AORUS |
| AORUS (Windows) | Y: WD30EZRS | 98.0 MiB/s | 99.2 MiB/s | 6,758 IOPS | 2,630 IOPS | Wired PC |
| AORUS (Windows) | Z: ST3000DM007 | 67.9 MiB/s | 87.1 MiB/s | 5,263 IOPS | 3,810 IOPS | Wired PC |
| AORUS (Windows) | Gigabyte 1 TB NVMe | 109.5 MiB/s | 101.8 MiB/s | 6,782 IOPS | 6,491 IOPS | Wired PC |
| AORUS (Windows) | Samsung 119 GB NVMe | 96.1 MiB/s | 100.9 MiB/s | 6,341 IOPS | 6,114 IOPS | Wired PC |

AORUS random figures come from its RAM cache, so treat them as network limits, not disk speed.

### Proxmox Samba re-test (MB/s, sequential)

| Test | Result |
|---|---|
| iperf3 AP34 to AORUS | 932 Mbit/s send, 938 Mbit/s receive |
| AP34 to Samba on Y: | write about 102, read 64 |
| AP34 to Samba on Z: | write about 102, read 93 |
| AORUS pulling from AP34 | read 113, write 48 to 57 (limited by eMMC) |
| Local on AORUS, Y: | write 88, read 91 |
| Local on AORUS, Z: | write 113, read 119 |
| Wi-Fi PC to Samba, Y: | write 14, read 47 |
| Wi-Fi PC to Samba, Z: | write 9, read 44 |

Use a wired PC for bulk copies.

## Later: convert Y: and Z: to ext4

One drive at a time, Y: first. Wiping a drive leaves NAS6TB as the only copy until the data is back.

1. Verify the drive against NAS6TB (`rsync --dry-run --checksum`).
2. Reformat to ext4 and copy its shares back (about 14 to 20 hours for 2 TB).
3. Verify again before starting the other drive.

## Open items (2027-01-02)

- **AP34:** run `chkdsk` on the Ventoy exFAT volume (not properly unmounted).
- **VM 200:** Windows is not activated. The OneDrive copy in `CharlesFiles` is manual and incomplete; see the [rclone backup](onedrive_backup_with_rclone.md) plan (parked).
- **Y: (WD Green):** keep checking the reallocated sector count.
