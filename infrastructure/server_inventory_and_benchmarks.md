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

## AORUS (192.168.8.51) - Windows 11 desktop, not always on

- **Board:** Gigabyte B550I AORUS PRO AX, BIOS FCc (2023-09-20).
- **GPU:** AMD Radeon Graphics (integrated, Ryzen 5 5600G).
- **Power plan:** Balanced.
- **Services:** WSL installed. Docker is not installed. SSH is key-only (admin key). Shares exposed: `Temp`, `V$`, `Y$`, `Z$`, plus the admin shares.

| Disk | Model | Type | Capacity | Volume | Free | Health |
|---|---|---|---|---|---|---|
| 3 | Gigabyte AG450E1024-G | NVMe SSD | 954 GB | C: (boot, 800 GB NTFS) | 672 GB | Healthy |
| 2 | Samsung MZFLV128HCGR (OEM) | NVMe SSD | 119 GB (128 GB) | D: NTFS, 119 GB | 119 GB (empty) | Healthy, 40 C, wear 0% |
| 0 | Seagate ST3000DM007 | SATA HDD, SMR | 3 TB (2795 GB) | Z: `HDD2` NTFS | 862 GB | Healthy, 870 power-on hours |
| 1 | WD WD30EZRS (WD Green) | SATA HDD | 3 TB (2795 GB) | Y: `HDD1` NTFS | 698 GB | Healthy, 4,371 power-on hours, **14 read errors logged** |

Watch item: the WD Green (Y:) is old and has logged 14 read errors. Do not rely on it as the only copy of anything.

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

## Network read/write benchmarks (SMB over wired gigabit)

Client: AORUS (wired, 1 Gbps), DiskSpd 2.2 over SMB3, remote caching off (`-Sr`), single thread, one target at a time. Ceiling for 1 Gbps is about 112 MiB/s.

| Target (server / drive) | Seq write 1 MiB QD4 | Seq read 1 MiB QD4 | Random read 4K QD8 | Random write 4K QD8 |
|---|---|---|---|---|
| **AP34 / Kingston 2 TB NVMe (USB 3)** | 112.4 MiB/s | 111.0 MiB/s | 2,996 IOPS (11.7 MiB/s) | 2,969 IOPS (11.6 MiB/s) |
| **AP34 / Toshiba 512 GB SATA (USB 3)** | 112.3 MiB/s | 110.8 MiB/s | 2,947 IOPS (11.5 MiB/s) | 3,330 IOPS (13.0 MiB/s) |
| AP34 / Kingston 2 TB on bad cable (USB 2) | 37.1 MiB/s | 28.6 to 51.9 MiB/s | 2,650 to 2,701 IOPS | 2,954 to 3,274 IOPS |
| **NAS3TB / WD Red 6 TB** | 28.3 MiB/s | 41.9 MiB/s | 122 IOPS (0.5 MiB/s) | 96 IOPS (0.4 MiB/s) |
| AORUS D: Samsung NVMe (from a Wi-Fi PC) | 48.2 MiB/s | 53.6 MiB/s | 1,551 IOPS (6.1 MiB/s) | 1,304 IOPS (5.1 MiB/s) |

### AORUS drives over the network (client: AP34, wired)

Client: AP34 (`smbclient`, SMB3, one 3 GiB sequential stream, 4 drives tested one at a time) against temporary shares on each AORUS drive. Sequential only; `smbclient` cannot do random I/O.

| AORUS drive | Network write | Network read |
|---|---|---|
| Y: WD30EZRS (HDD) | 93.3 MiB/s | 110.9 MiB/s |
| Z: ST3000DM007 (HDD, SMR) | 91.8 MiB/s | 110.5 MiB/s |
| C: Gigabyte NVMe | 94.8 MiB/s | 110.7 MiB/s |
| D: Samsung NVMe | 96.2 MiB/s | 110.8 MiB/s |

- Reads hit the gigabit limit on every drive, including the HDDs.
- All four writes are about 92 to 96 MiB/s regardless of drive. That means the limit is the AP34 client (single `smbclient` stream on a Celeron) and Windows write caching (3 GiB goes into AORUS's 32 GB RAM), not the drives. Sustained writes larger than RAM, or random writes, will be slower on the HDDs (see the local DiskSpd table).

Notes:
- Both AP34 USB drives saturate the gigabit link, so the network, not the drive, is the limit. Use them freely as backup targets.
- The AP34 4K random figures (about 3,000 IOPS) are limited by SMB round-trip latency, not the drives.
- NAS3TB is CPU-bound (800 MHz): 28 to 42 MiB/s over the network against 83 to 155 MB/s locally. Random 4K is very slow (about 100 IOPS), so use it only for large sequential backups.
- The AORUS D: Wi-Fi row above is a Wi-Fi limit only. Use the wired AP34 table below it for D:.
- The tables above use AORUS as the client; AORUS's own drives were tested with AP34 as the client.

## Planning takeaways

| Role | Best fit | Why |
|---|---|---|
| Always-on services, HA | AP34 eMMC | Always on, but only 3.7 GB RAM and a slow eMMC. Keep heavy apps off it. |
| Fast storage / scratch | AORUS NVMe (C:) | Not benchmarked here, but far faster than every other disk |
| Bulk backups, media | AORUS Z: (sequential only), NAS3TB, AP34 2 TB USB | Large capacity. Avoid random-write workloads on Z: (SMR) |
| Off-site style backup copy | NAS3TB | Separate device with a healthy 6 TB drive, 1.5 TB free |
| Do not rely on as only copy | AORUS Y: (WD Green) | Old, logged read errors |

The AP34 2 TB drive now runs at USB 3 (about 3 times faster than before the cable change). Both AP34 USB drives are good, network-limited backup targets.

## How the tests were run

- **AP34:** fio inside a temporary Terminal and SSH add-on for the eMMC. Direct access to the USB devices is blocked there, so they were tested over SMB from AORUS (DiskSpd).
- **AORUS:** DiskSpd 2.2 over SSH, with `-Su` (unbuffered) and 25 s runs per test. The test file was removed afterwards.
- **NAS3TB:** `dd` and `hdparm` over SSH, with `oflag=direct` / `iflag=direct` after dropping the page cache. The test file was removed afterwards.
- **Network tests:** DiskSpd from AORUS to temporary SMB logins and shares (4 GB files on AP34, 2 GB on the NAS), run one target at a time. The temporary accounts, shares and test files were removed afterwards.
- Drives were tested one at a time with no other benchmark running. AP34 and NAS3TB may still have had light background activity.
