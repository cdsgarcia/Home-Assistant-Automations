# Home Server Inventory and Storage Benchmarks

Reference for planning self-hosted applications and backup routines.
Measured on **2026-12-30**. Serial numbers, MAC addresses and credentials are intentionally omitted.

## Summary

| Server | IP | Always on | OS | CPU | RAM | Network |
|---|---|---|---|---|---|---|
| **AP34** | 192.168.8.60 | Yes (Home Assistant host) | Home Assistant OS (Linux 6.18) | Intel Celeron N3450, 4 cores, 1.1 GHz (burst ~2.0 GHz) | 3.7 GB (+1.2 GB swap) | 1 x Ethernet |
| **AORUS** | 192.168.8.51 | No | Windows 11 Enterprise (10.0.26300) | AMD Ryzen 5 5600G, 6C/12T | 32 GB DDR4-3200 (2 x 16 GB Kingston) | Realtek 2.5GbE, linked at 1 Gbps |
| **NAS3TB** (hostname `NAS6TB`) | 192.168.8.50 | No | Debian 5.0 / WD firmware 02.43.10-048, Linux 2.6.32 (2012) | AMCC APM82181 PowerPC, 800 MHz, 1 core | 256 MB | 1 Gbps full duplex |

## AP34 (192.168.8.60) - Home Assistant OS, always on

- **Board:** small Intel Apollo Lake box (xHCI controller 8086:5aca; USB 2 root hub with 8 ports and a separate USB 3 root hub with 7 ports; Intel Bluetooth 8087:0a2a).
- **System disk:** 64 GB eMMC (`DF4064`, `mmcblk1`), 8 partitions. About 57 GB data partition, 17 GB used. Holds the OS, HA config, add-ons, backups and `/share`.
- **Add-ons:** ESPHome and Samba (Samba shares `/share`, which includes the two USB drives below).

### Attached USB storage

| Device | Drive | Capacity | Enclosure | Link | Filesystem | Mounted as |
|---|---|---|---|---|---|---|
| `sda` | Toshiba KSG60ZMV512G M.2 2280 SATA SSD | 512 GB (477 GB usable) | JMicron USB-to-ATA bridge (152d:0578) | USB 3 SuperSpeed (5000 Mbps) | exFAT, Ventoy layout (data + 32 MB `VTOYEFI`) | `/share/Ventoy`, 12 GB used |
| `sdb` | Kingston SNV2S2000G M.2 NVMe SSD | 2 TB (1.8 TiB) | Realtek RTL9210B-CG (0bda:9210) | **USB 2 high-speed (480 Mbps)** | exFAT | `/share/NSwitch`, 546 GB used |

Notes:
- Both enclosures use the `usb-storage` driver (not UAS), which limits throughput and queue depth.
- The 2 TB enclosure fell back to USB 2 because the USB 3 lane on port 3 fails to enable
  (`usb usb2-port3: Cannot enable. Maybe the USB cable is bad?`). Re-plug it into the USB 3 port the 512 GB drive uses, or use a different USB 3 cable, to get full NVMe speed.
- exFAT has no journal. The 2 TB volume was flagged "not properly unmounted" after being unplugged. Always stop or unmount before unplugging.
- A 500 GB USB enclosure that failed to link on the same port works on AORUS, so the fault was the port or cable, not the drive.

### Benchmarks

The two USB drives could not be benchmarked directly. The Terminal and SSH add-on cannot mount them or open the raw devices, and Samba from AORUS needs credentials AORUS does not have. Over a wired gigabit link, network speed (about 110 MB/s) would cap results anyway.

| Test | Result | Notes |
|---|---|---|
| Kingston 2 TB, theoretical limit | ~40 MB/s | USB 2 link (480 Mbps) |
| Toshiba 512 GB, theoretical limit | ~400+ MB/s | SATA over USB 3; real speed unmeasured |
| eMMC system disk (fio, 4 GB file, direct I/O) | write 60 MiB/s, read 175 MiB/s, 4K random read ~5.5k IOPS, 4K random write ~2.1k IOPS | Approximate: run while Home Assistant was active; random read partly cached |

To measure the USB drives properly, run `fio` on the host (SSH on port 22222 with a key on a `CONFIG`-labelled USB stick), or copy a large file over SMB from a wired PC.

## AORUS (192.168.8.51) - Windows 11 desktop, not always on

- **Board:** Gigabyte B550I AORUS PRO AX, BIOS FCc (2023-09-20).
- **GPU:** AMD Radeon Graphics (integrated, Ryzen 5 5600G).
- **Power plan:** Balanced.
- **Services:** WSL installed. Docker is not installed. SSH is key-only (admin key). Shares exposed: `Temp`, `V$`, `Y$`, `Z$`, plus the admin shares.

| Disk | Model | Type | Capacity | Volume | Free | Health |
|---|---|---|---|---|---|---|
| 3 | Gigabyte AG450E1024-G | NVMe SSD | 954 GB | C: (boot, 800 GB NTFS) | 672 GB | Healthy |
| 2 | Samsung MZFLV128HCGR | NVMe SSD | 119 GB | none (has a Home Assistant OS layout, unused) | - | Healthy |
| 0 | Seagate ST3000DM007 | SATA HDD, SMR | 3 TB (2795 GB) | Z: `HDD2` NTFS | 862 GB | Healthy, 870 power-on hours |
| 1 | WD WD30EZRS (WD Green) | SATA HDD | 3 TB (2795 GB) | Y: `HDD1` NTFS | 698 GB | Healthy, 4,371 power-on hours, **14 read errors logged** |

Watch item: the WD Green (Y:) is old and has logged 14 read errors. Do not rely on it as the only copy of anything.

### Benchmarks (DiskSpd 2.2, 8 GB file, unbuffered, 25 s per test, one drive at a time)

| Drive | Seq write 1 MiB QD8 | Seq read 1 MiB QD8 | Random read 4K QD32 | Random write 4K QD32 |
|---|---|---|---|---|
| **Y: WD30EZRS** | 84 MiB/s | 87 MiB/s | 290 IOPS (1.1 MiB/s) | 232 IOPS (0.9 MiB/s) |
| **Z: ST3000DM007** | 120 MiB/s | 123 MiB/s | 271 IOPS (1.1 MiB/s) | **60 IOPS (0.2 MiB/s)** |

Notes:
- The Seagate ST3000DM007 is a shingled (SMR) drive. Its random-write collapse (60 IOPS, 544 ms average latency) is the SMR signature. Avoid it for databases, VM disks and many small writes. It is fine for large sequential backups.
- The WD Green was about 75% full during the test, so it was running on slower inner tracks.
- The NVMe drives were not benchmarked (not requested).

## NAS3TB (192.168.8.50) - WD My Book Live style NAS, not always on

- **Hostname:** `NAS6TB`. The name says 3TB, but the drive is 6 TB.
- **Hardware:** AMCC APM82181 (PowerPC 44x, "apollo3g"), 800 MHz, 256 MB RAM, 500 MB swap. Very little free memory.
- **OS:** Debian 5.0 with WD firmware 02.43.10-048 (2012 kernel 2.6.32). OpenSSH 5.1p1 (accepts only `ssh-rsa` / `ssh-dss` host keys, so modern SSH clients need `-o HostKeyAlgorithms=+ssh-rsa -o KexAlgorithms=+diffie-hellman-group14-sha1`). Samba (`smbd`) installed.
- **Network:** 1 Gbps full duplex.
- **Disk:** one WDC WD60EFRX-68L0BN1 (WD Red 6 TB, 5700 rpm, SATA 3 Gb/s).
  - `sda1`/`sda2`: 2 GB each, software RAID1 (`md0`, root, ext3).
  - `sda3`: 500 MB swap.
  - `sda4`: 5.5 TB ext4 mounted at `/DataVolume`, 4.0 TB used, 1.5 TB free (74% full).
- **SMART:** passed. 36,013 power-on hours (about 4.1 years), 0 reallocated sectors, 0 pending sectors, 0 CRC errors, no logged errors, 37 C. Power cycles 3,103 and load cycles 14,482.

### Benchmarks (local to the NAS, `dd` with direct I/O, no network involved, 1.5 TB free)

| Test | Result |
|---|---|
| Raw disk read (`hdparm -t --direct`, 500 MB) | 166 MB/s |
| Sequential write, 1 MiB blocks, 2 GiB | 82.6 MB/s |
| Sequential read, 1 MiB blocks, 2 GiB | 155 MB/s |
| Sequential write, 128 KiB blocks, 1 GiB | 97.1 MB/s |
| 4 KiB synchronous writes | 304 kB/s (about 74 IOPS) |

Notes:
- Over the network the NAS is limited by its 800 MHz CPU and 256 MB RAM, not by the disk. Expect roughly 30 to 60 MB/s over SMB, well below the 1 Gbps link.
- The drive is healthy but nearly 75% full. Plan capacity before adding new backup jobs.
- The NAS does not run Docker and cannot host modern self-hosted applications. Use it as a backup target only.

## Planning takeaways

| Role | Best fit | Why |
|---|---|---|
| Always-on services, HA | AP34 eMMC | Always on, but only 3.7 GB RAM and a slow eMMC. Keep heavy apps off it. |
| Fast storage / scratch | AORUS NVMe (C:) | Not benchmarked here, but far faster than every other disk |
| Bulk backups, media | AORUS Z: (sequential only), NAS3TB, AP34 2 TB USB | Large capacity. Avoid random-write workloads on Z: (SMR) |
| Off-site style backup copy | NAS3TB | Separate device with a healthy 6 TB drive, 1.5 TB free |
| Do not rely on as only copy | AORUS Y: (WD Green) | Old, logged read errors |

Fastest wins to get: move the AP34 2 TB drive to a USB 3 port (4 to 10 times faster), and benchmark both AP34 USB drives from the host once SSH on port 22222 is set up.

## How the tests were run

- **AP34:** fio inside a temporary Terminal and SSH add-on. Direct access to the USB devices is blocked there, so only the eMMC could be tested.
- **AORUS:** DiskSpd 2.2 over SSH, with `-Su` (unbuffered) and 25 s runs per test. The test file was removed afterwards.
- **NAS3TB:** `dd` and `hdparm` over SSH, with `oflag=direct` / `iflag=direct` after dropping the page cache. The test file was removed afterwards.
- Drives were tested one at a time with no other benchmark running. AP34 and NAS3TB may still have had light background activity.
