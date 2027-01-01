# Transmission Torrent Storage on AP34

This note documents the AP34 Transmission app's torrent metadata directory,
the shared storage paths, and the symlink that makes the `.torrent` files
accessible on the Ventoy share.

## Storage locations

| Purpose | Path |
|---|---|
| Share root on AP34 | `/share/Ventoy/TorrentFiles` |
| Windows path to the share | `\\192.168.8.60\share\Ventoy\TorrentFiles` |
| Downloaded payloads | `/share/Ventoy/TorrentFiles/TR-Downloads` |
| Incomplete payloads | `/share/Ventoy/TorrentFiles/TR-Incomplete` |
| Shared `.torrent` files | `/share/Ventoy/TorrentFiles/torrents` |
| Transmission app config in core-ssh | `/root/app_configs/92e558db_transmission` |
| Transmission's internal torrent directory | `/root/app_configs/92e558db_transmission/torrents` |
| Same directory inside the Transmission app | `/config/torrents` |
| Transmission settings file | `/root/app_configs/92e558db_transmission/settings.json` |

The add-on maps its app config to `/config` and the Home Assistant share to
`/share`, both read/write. In core-ssh, `/root/app_configs` points to
`/app_configs`.

The `torrents` directory stores Transmission's `.torrent` metadata files.
Downloaded files are separate and use `TR-Downloads` and `TR-Incomplete`.
Transmission's watch directory is disabled, so linking the metadata directory
does not automatically add every `.torrent` file from the share.

## Link the metadata directory to the share

Run these commands in the AP34 **core-ssh** shell. Stop Transmission before
changing its app-config directory:

```sh
ha apps stop 92e558db_transmission
```

If the existing app-config `torrents` directory contains `.torrent` files,
copy them to the share and verify them before removing the originals. The
commands below assume the app-config directory is empty. If correcting the
nested-link mistake, first check that the inner path is a symlink with
`ls -l`; remove only that link:

```sh
rm /root/app_configs/92e558db_transmission/torrents/torrents
```

This removes the nested symlink, not its target or the files on the share.
`rmdir` is intentionally used below: it only removes an empty directory.

```sh
rmdir /root/app_configs/92e558db_transmission/torrents
ln -s /share/Ventoy/TorrentFiles/torrents /root/app_configs/92e558db_transmission/torrents
ls -ld /root/app_configs/92e558db_transmission/torrents
```

The `ls -ld` output should show the app-config path as a symbolic link to
`/share/Ventoy/TorrentFiles/torrents`. The order for `ln -s` is **target,
then link path**; do not add a trailing slash to the link path.

Start Transmission again:

```sh
ha apps start 92e558db_transmission
```

Confirm both paths show the same `.torrent` files:

```sh
ls -lah /root/app_configs/92e558db_transmission/torrents/
ls -lah /share/Ventoy/TorrentFiles/torrents/
```

The link must be created in app config, not on the Ventoy share. The share is
exFAT and does not support creating Linux symbolic links. In core-ssh, commands
run as `root`, so `sudo` is not needed.

If an accidental nested link such as
`/root/app_configs/92e558db_transmission/torrents/torrents` was created, stop
Transmission, remove only that nested link, remove the now-empty outer
directory, and create the link with the command above. Removing the nested
symlink does not remove files from the share.

## Verification

On 2027-01-01, the link resolved to the shared `torrents` directory; both
directory listings showed the same files, and Transmission displayed two
transfers. The AP34 TorrentFiles copy was also checked against the NAS source:
all 78 files matched by relative path and SHA-256 before the source was
considered for deletion.

## References

- [Transmission app documentation](https://github.com/maorcc/hassio-addon-transmission/blob/main/transmission/DOCS.md)
- [Transmission app configuration](https://github.com/maorcc/hassio-addon-transmission/blob/main/transmission/config.yaml)
