# Adding a Samba share on AORUS: step by step

Samba runs in LXC 100 (`nas`) on AORUS at `192.168.8.49`. Do the steps in order.
Unless a step says otherwise, run commands in the **Proxmox host shell**
(`pct exec 100 --` runs the command inside the container).

The examples add a top-level share named `Family` on disk Z, writable by a user
named `alice`. Replace these names with your own.

## Step 1: Decide

- Share name.
- Disk: `/mnt/disk-z` or `/mnt/disk-y` on the host (`/srv/disk-z` or
  `/srv/disk-y` inside LXC 100).
- Who can write, and who can only read.
- Whether it needs a backup to NAS6TB (step 10).

## Step 2: Create the folder

```sh
mkdir /mnt/disk-z/balong-NAS6TB/Family
```

Creates the folder. At this point it belongs to `root`, and Samba users cannot
write to it.

```sh
chown 101000:101000 /mnt/disk-z/balong-NAS6TB/Family
```

Gives it to `nasdata`, the account Samba uses (`101000` is its ID on the host).

```sh
chmod 0775 /mnt/disk-z/balong-NAS6TB/Family
```

Lets the owner and group read and write, and others only read.

```sh
pct exec 100 -- stat -c '%a %U:%G' /srv/disk-z/balong-NAS6TB/Family
```

Checks the result from inside the container. Expected: `775 nasdata:nasdata`.

`-c` sets what `stat` prints. The space and `:` appear as typed.

| Code | Shows | Example |
|---|---|---|
| `%a` | Permissions in octal | `775` |
| `%U` | Owner's user name | `nasdata` |
| `%G` | Group name | `nasdata` |

In `775`, the digits are for owner, group and others: `7` is read, write and
open; `5` is read and open only.

Run these on a new, empty folder only. Do not change ownership of existing data
recursively.

## Step 3: Create users

Skip this step if the users already exist.

```sh
pct exec 100 -- pdbedit -L
```

Lists the existing Samba users.

```sh
pct exec 100 -- useradd -M -s /usr/sbin/nologin alice
```

Creates a Linux account with no home folder and no shell login.

```sh
pct exec 100 -- smbpasswd -a alice
```

Adds the account to Samba and asks for its password twice. Nothing is shown
while typing.

## Step 4: Create groups (optional)

Groups help when several people need the same access. Without groups, list user
names in step 6 instead.

```sh
pct exec 100 -- groupadd family_users
pct exec 100 -- groupadd family_writers
```

Creates a group for readers and one for writers. Create each group only once.

```sh
pct exec 100 -- usermod -aG family_writers alice
```

Adds `alice` to the writers. Add read-only users to `family_users` the same way.
Each user must exist first (step 3).

## Step 5: Back up the Samba configuration

```sh
pct exec 100 -- sh -c 'cp -a /etc/samba/smb.conf "/etc/samba/smb.conf.bak-$(date +%Y%m%d-%H%M%S)"'
```

Saves a dated copy of `smb.conf` to restore if something goes wrong.

## Step 6: Add the share

```sh
pct exec 100 -- nano /etc/samba/smb.conf
```

Opens the configuration. Add this section at the end, then press `Ctrl+O`,
`Enter` to save and `Ctrl+X` to exit:

```ini
[Family]
   path = /srv/disk-z/balong-NAS6TB/Family
   guest ok = no
   valid users = administrator @family_users @family_writers
   read only = yes
   write list = administrator @family_writers
```

| Setting | Meaning |
|---|---|
| `path` | Folder to share, as seen inside LXC 100 |
| `guest ok = no` | A login is required |
| `valid users` | Who can connect; `@` means a group |
| `read only = yes` | Read-only unless listed in `write list` |
| `write list` | Who can write |

Always set `read only = yes` when some users must only read. The global setting
is `read only = no`.

## Step 7: Check the configuration

```sh
pct exec 100 -- testparm -s
```

Checks the syntax and prints the settings Samba will use. Confirm `[Family]` is
listed and fix any error before continuing.

## Step 8: Reload Samba

```sh
pct exec 100 -- smbcontrol all reload-config
```

Applies the change without restarting Samba or disconnecting other users.

## Step 9: Test from Windows

In PowerShell on a PC:

```powershell
net use
```

Lists current connections. Windows allows one login per server, so disconnect
any existing `\\192.168.8.49` connection first if it uses a different user.

```powershell
net use \\192.168.8.49\Family * /user:alice
```

Connects as `alice` and asks for the password. Then open
`\\192.168.8.49\Family` in Explorer and create and delete a test file. Also
check that a read-only user cannot create one.

## Step 10: Add the backup (optional)

A folder **inside** an already backed-up share needs no changes. A new
top-level share does:

1. On NAS6TB (`http://192.168.8.50`, **Shares**), create a share named
   `Family`. Give write access to the user in this command's output:

   ```sh
   grep '^username' /root/.nas6tb_smb
   ```

   Shows the backup user name without showing the password.

2. Put at least one file in the new folder. An empty source folder makes the
   whole backup run fail.

3. In the repository, edit `infrastructure/aorus-backup/aorus-backup.sh`: add
   `Family` to `SHARES`, and add this line to `share_config` (use `$DISK_Y` for
   a share on disk Y):

   ```sh
   Family) SOURCES=("$z"); REQUIRED=("$z") ;;
   ```

4. From the repository folder on your PC, copy the script to AORUS:

   ```powershell
   scp -i <AORUS SSH key> infrastructure\aorus-backup\aorus-backup.sh root@192.168.8.51:/root/aorus-backup.new
   ```

5. In the Proxmox host shell, while no backup is running:

   ```sh
   sed -i 's/\r$//' /root/aorus-backup.new
   ```

   Removes Windows line endings, which would break the script.

   ```sh
   bash -n /root/aorus-backup.new
   ```

   Checks the syntax. No output means it passed; stop if there is an error.

   ```sh
   cp -a /usr/local/bin/aorus-backup.sh /root/aorus-backup.sh.bak
   install -m 755 /root/aorus-backup.new /usr/local/bin/aorus-backup.sh
   ```

   Saves the old script, then installs the new one.

   ```sh
   aorus-backup.sh preview
   ```

   Shows what would be copied or moved without changing NAS files. Check that
   `Family` shows no `FAILED` line.

6. Start a backup from the HA **NAS Backup** dashboard.

## Step 11: Update the documents

- Add the share to [Current share access](#current-share-access) below.
- If backed up, add it to "What is backed up" in the
  [backup document](aorus_backup_ha_entities_and_automations.md).
- Commit the changes through a pull request.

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

Inside `Immich`, the `baLong`, `taLong` and `Fancy` folders have mode `755` and
`_Duplicates` has `775`. Because every SMB login acts as `nasdata`, these modes
do not separate users: `pat` can edit or delete all users' files in the
`Immich` share.

## Reset a user's password

```sh
pct exec 100 -- smbpasswd pat
```

Sets a new Samba password for `pat`; type it twice. Then update it on the
user's devices. On Windows, remove the saved entry under **Credential Manager >
Windows Credentials** and reconnect.

This does not change the Immich password. Reset that in Immich under
**Administration > Users**; the user gets a temporary password to change at the
next login.

## Remove a share

This removes the share, not the folder or its files.

1. Check who is using it:

   ```sh
   pct exec 100 -- smbstatus --shares
   pct exec 100 -- smbstatus --locks
   ```

   Lists connected clients and open files.

2. Back up the configuration (step 5).

3. Open the configuration and delete the whole section, from `[Family]` up to
   the next section header:

   ```sh
   pct exec 100 -- nano /etc/samba/smb.conf
   ```

4. Check and apply the change:

   ```sh
   pct exec 100 -- testparm -s
   pct exec 100 -- smbcontrol all reload-config
   pct exec 100 -- smbcontrol smbd close-share Family
   ```

   Validates, reloads, and disconnects clients from this share only.

5. If the share was backed up, remove it from `SHARES` and `share_config`, and
   reinstall the script (step 10). The copy on NAS6TB stays until you delete it.

Delete the folder separately only if you also want to delete its files.
