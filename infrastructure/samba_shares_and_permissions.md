# AORUS Samba Shares and Permissions

Current reference for Samba in LXC 100 (`nas`) on AORUS. The server is
`192.168.8.49`; Windows clients connect with paths such as
`\\192.168.8.49\Videos`.

## Current share access

| Share | Users allowed | Effective access |
|---|---|---|
| `CharlesFiles` | `administrator` | Read/write |
| `PCGames` | `administrator` | Read/write |
| `NSwitch` | `administrator` | Read/write |
| `LittleTortle` | `administrator`, `pat` | Read/write |
| `Immich` | `administrator`, `pat` | Read/write |
| `Videos` | `administrator`, `pat`, `X75H` | `administrator` and `pat`: read/write; `X75H`: read-only |

Guest access is disabled. Share-root folders are owned by `nasdata:nasdata`
with mode `775`. Samba forces file operations to use `nasdata`, so files are
not owned separately by each SMB login.

**Important:** Samba is globally configured with `read only = no`. For a share
where only selected users or groups should write, set `read only = yes` in
that share's section, then list permitted writers with `write list`. The
`Videos` share uses this pattern.

## Add a Samba user

Run these commands from the Proxmox host shell, replacing `newuser` with the
login name:

```sh
pct exec 100 -- useradd -M -s /usr/sbin/nologin newuser
pct exec 100 -- smbpasswd -a newuser
```

The first command creates a local account without a home directory or shell
login. The second prompts for the user's SMB password. This password is
separate from any Linux password. List Samba users with:

```sh
pct exec 100 -- pdbedit -L
```

## Add a group and assign members

Create a Unix group, then add users to it. Create each group only once:

```sh
pct exec 100 -- groupadd family_users
pct exec 100 -- groupadd family_writers
pct exec 100 -- usermod -aG family_users alice
pct exec 100 -- usermod -aG family_writers alice
pct exec 100 -- usermod -aG family_users bob
```

In this example, `alice` is both a reader and writer, while `bob` is a reader.
Group membership controls share access; users still need Samba accounts and
passwords.

## Create a folder

For the simplest method, create the folder in Windows Explorer inside an
existing share where you have write access. For example, create `Family` in
`\\192.168.8.49\CharlesFiles`. The corresponding path inside LXC 100 is:

```text
/srv/disk-z/balong-NAS6TB/CharlesFiles/Family
```

For a new top-level folder, create it on the Proxmox host and assign it to
`nasdata`'s mapped host ID (`101000`). For example:

```sh
mkdir /mnt/disk-z/balong-NAS6TB/Family
chown 101000:101000 /mnt/disk-z/balong-NAS6TB/Family
chmod 0775 /mnt/disk-z/balong-NAS6TB/Family
```

Use this only for a new empty folder. Avoid creating folders as `root` inside
the unprivileged LXC or recursively changing ownership of existing data;
the storage is NTFS-backed and has special ownership mapping.

## Create a share and assign access

Back up the Samba configuration from the Proxmox host, then edit it inside
LXC 100:

```sh
pct exec 100 -- sh -c 'cp -a /etc/samba/smb.conf "/etc/samba/smb.conf.bak-$(date +%Y%m%d-%H%M%S)"'
pct exec 100 -- nano /etc/samba/smb.conf
```

Add a section like this at the end. Replace the share name and path as needed:

```ini
[Family]
   path = /srv/disk-z/balong-NAS6TB/CharlesFiles/Family
   browseable = yes
   guest ok = no
   valid users = administrator @family_users @family_writers
   read only = yes
   write list = administrator @family_writers
```

`valid users` controls who can connect. `read only = yes` makes the share
read-only by default; `write list` grants write access to the named users or
groups. In this example, members of `family_users` can read, and members of
`family_writers` can write. The `@` prefix marks a Unix group.

Validate the file and reload Samba:

```sh
pct exec 100 -- testparm -s
pct exec 100 -- smbcontrol all reload-config
```

If `testparm` reports an error, fix the configuration before reloading. The
new share is available to Windows clients at:

```text
\\192.168.8.49\Family
```

Reconnect an SMB client after changing its permissions so the new access
rules are applied to its session.

## Remove a share

Removing a Samba share means removing its section from `smb.conf`; it does not
delete the folder or its data. First check for clients using the share:

```sh
pct exec 100 -- smbstatus --shares
pct exec 100 -- smbstatus --locks
```

Back up the configuration, then edit it inside LXC 100 and remove only the
complete section for that share, from `[ShareName]` up to (but not including)
the next section header:

```sh
pct exec 100 -- sh -c 'cp -a /etc/samba/smb.conf "/etc/samba/smb.conf.bak-$(date +%Y%m%d-%H%M%S)"'
pct exec 100 -- nano /etc/samba/smb.conf
```

Validate the configuration and reload it without restarting Samba or
interrupting clients connected to other shares:

```sh
pct exec 100 -- testparm -s
pct exec 100 -- smbcontrol all reload-config
pct exec 100 -- smbcontrol smbd close-share ShareName
pct exec 100 -- testparm -s | grep -F '[ShareName]'
```

The final command should print nothing if the section was removed. Existing
clients may retain open handles after the reload. `close-share` asks Samba to
close connections to this share without disconnecting clients from other
shares. Check `smbstatus` again; if a client still appears, have it close the
share and reconnect. Avoid restarting Samba just to clear one share, since that
would interrupt every share. Remove the underlying folder separately only if
you also intend to delete its data.
