# Uploading a folder of pictures to Immich for a user (AORUS)

How the `FancyPictures` folder was loaded into the Immich account "Fancy Garcia" on 2026-12-31. The same steps work for any folder on the AORUS disks and any Immich user.

## Why it is done this way

- Immich runs inside CT 101 (`apps`, 192.168.8.48), and its upload tool (`immich-cli`) is a Docker image that also runs in CT 101.
- CT 101 only sees two folders from the host (`/media/videos` and `/media/immich`), so other folders such as `FancyPictures` are not visible to it.
- Rather than change the container mounts (which needs a reboot), the folder is copied into CT 101 temporarily, uploaded, and the copy deleted. The originals are never touched.

## What you need

- A shell on AORUS (the Proxmox host, 192.168.8.51), as root.
- An Immich API key for the **target user**, created while logged in as that user: Account Settings > API Keys > New, with **All** permissions. Assets are uploaded to the account that owns the key, so use the right user's key.
- Free space in CT 101 for the staging copy (`df -h /` inside CT 101; it has about 180 GB free). Check the folder size first with `du -sh`.

## Steps

All commands are run on AORUS. Replace the folder name as needed.

1. Put the key in a shell variable (do not save it in a file or the repo):

   ```sh
   FANCY_KEY='paste-the-users-api-key-here'
   ```

2. Copy the folder into CT 101, on its disk (`/var/stage`), not in `/tmp`, which is memory-backed and caused an out-of-memory kill once:

   ```sh
   tar -C /mnt/disk-z/balong-NAS6TB -cf - FancyPictures | pct exec 101 -- bash -c 'mkdir -p /var/stage && tar -C /var/stage --no-same-owner -xf -'
   ```

   Without `--no-same-owner`, tar prints many `Cannot change ownership to uid 101000 ... Invalid argument` warnings. They are harmless (the files are still copied), but noisy.

3. Check the copy is complete. Compare with the source:

   ```sh
   find /mnt/disk-z/balong-NAS6TB/FancyPictures -type f | wc -l
   pct exec 101 -- bash -c 'find /var/stage/FancyPictures -type f | wc -l; du -sh /var/stage/FancyPictures'
   ```

4. Upload with the Immich CLI (the image is already pulled on CT 101):

   ```sh
   pct exec 101 -- docker run --rm --network host -v /var/stage/FancyPictures:/import \
     -e IMMICH_INSTANCE_URL=http://192.168.8.48:2283/api -e IMMICH_API_KEY="$FANCY_KEY" \
     ghcr.io/immich-app/immich-cli:latest upload --recursive --concurrency 2 /import
   ```

   - `--recursive` includes subfolders. `--concurrency 2` keeps the load modest.
   - Files whose SHA-1 already exists **for that user** are skipped, so the command is safe to re-run.
   - To also put the pictures in an album, add `--album-name 'Some album'`. To create an album per folder, add `--album`.

5. Remove the temporary copy once the CLI reports no errors:

   ```sh
   pct exec 101 -- rm -rf /var/stage/FancyPictures
   unset FANCY_KEY
   ```

## Result for FancyPictures (2026-12-31)

| Item | Value |
|---|---|
| Source | `/mnt/disk-z/balong-NAS6TB/FancyPictures` (7.5 GB, 2,292 JPEG files) |
| Uploaded | 2,205 new assets (7.6 GB) |
| Skipped | 87 duplicates (386 MB), files identical to others in the same set |
| Storage label | `Fancy`, so the files live under `Fancy/<year>/<month>/<day>/` in the Immich folder, following the storage template |

## Afterwards

- Immich generates thumbnails, metadata and face/smart-search data in the background after an upload. This takes a while and competes for CPU with the NAS6TB backup, if one is running. Progress is visible under Administration > Job Queues.
- The new files are part of the Immich folder, so the next HA-started backup copies them to NAS6TB (`\\192.168.8.50\Immich`) automatically.
- Revoke the API key (Account Settings > API Keys) when it is no longer needed.
- The original `FancyPictures` folder is left in place. Delete it only after checking the photos in Immich.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Cannot change ownership to uid 101000` from tar | Harmless. Use `--no-same-owner` on the extracting tar. |
| `401` or `Invalid API key` from the CLI | Wrong or revoked key, or a key without permissions. Create a new key with All permissions. |
| Container killed or CT 101 stops | Staged in `/tmp` (RAM). Stage in `/var/stage` instead. |
| Files appear under the wrong user | The key belongs to another account. Delete the wrongly uploaded assets and re-run with the right key. |
| Some files are missing in Immich | Re-run the same command. Already-uploaded files are skipped. Unsupported types are ignored by the CLI. |
