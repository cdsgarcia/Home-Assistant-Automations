#!/bin/bash
# AORUS backup: AORUS -> NAS6TB SMB shares (SMB 2.0 only).
# Installed on AORUS as /usr/local/bin/aorus-backup.sh.
#
# Home Assistant calls it over SSH with a key restricted to this script
# (authorized_keys: command="/usr/local/bin/aorus-backup.sh",restrict ...).
# Over SSH only "status", "start", and guarded shutdown actions are accepted.
#
#   status  -> JSON for HA sensors (state, last_success, progress, nas_up ...)
#   start   -> launch a background run
#   run     -> back up every share, one after another (used internally)
#   preview -> local only: list what a run would copy and move, changing nothing
#
# Source-deleted files are retained on NAS6TB for 28 days; replaced files are not versioned.
# The NAS credentials are read from /root/.nas6tb_smb (root only, not in the repo).

SHARES=(Immich Videos CharlesFiles LittleTortle NSwitch PCGames)
DISK_Z=/mnt/disk-z
DISK_Y=/mnt/disk-y
NAS_IP=192.168.8.50
CRED=/root/.nas6tb_smb
MNT_PREFIX=/mnt/nas6tb-
DIR=/var/lib/aorus-backup
ENVF=$DIR/state.env
LOG=$DIR/last_run.log
SHARE_LOG=$DIR/share.log
LOCK=$DIR/run.lock
SELF=/usr/local/bin/aorus-backup.sh
EXCLUDES=(--exclude=/_db-backups --exclude=/_deleted-files --exclude='$RECYCLE.BIN'
  --exclude='System Volume Information' --exclude=Thumbs.db --exclude=.recycle)

mkdir -p "$DIR"

MODE="${SSH_ORIGINAL_COMMAND:-${1:-status}}"
case "$MODE" in
  status|start|shutdown-aorus|shutdown-nas) ;;
  run|preview) [ -n "${SSH_ORIGINAL_COMMAND:-}" ] && { echo "denied"; exit 1; } ;;
  *) echo "denied"; exit 1 ;;
esac

load_state() {
  STATE=idle STARTED=0 FINISHED=0 LAST_SUCCESS=0 RESULT=never MESSAGE="" FILES=0 BYTES=0 DURATION=0 CURRENT=""
  [ -f "$ENVF" ] && . "$ENVF"
}

save_state() {
  cat > "$ENVF.tmp" <<EOF
STATE=$STATE
STARTED=$STARTED
FINISHED=$FINISHED
LAST_SUCCESS=$LAST_SUCCESS
RESULT=$RESULT
MESSAGE="$MESSAGE"
FILES=$FILES
BYTES=$BYTES
DURATION=$DURATION
CURRENT="$CURRENT"
EOF
  mv "$ENVF.tmp" "$ENVF"
}

nas_up() { timeout 3 bash -c "</dev/tcp/$NAS_IP/445" 2>/dev/null; }

# True while one of our runs holds the lock, or a manual rsync to the NAS mount is active
busy() {
  ( flock -n 9 ) 9>"$LOCK" && ! pgrep -f "rsync.*$MNT_PREFIX" >/dev/null && return 1
  return 0
}

do_status() {
  load_state
  local running=false nas=false progress=0 pct
  nas_up && nas=true
  if busy; then
    running=true
    STATE=running
    pct=$(tail -c 400 "$SHARE_LOG" 2>/dev/null | tr '\r' '\n' | grep -o '[0-9]\+%' | tail -1)
    progress=${pct%\%}
  elif [ "$STATE" = running ]; then
    STATE=idle
    RESULT=failed; MESSAGE="run ended unexpectedly"
    # Saved with a new finish time so that the failure alert fires
    FINISHED=$(date +%s); DURATION=$((FINISHED - STARTED))
    save_state
  fi
  [ "$running" = true ] || CURRENT=""
  printf '{"state":"%s","running":%s,"nas_up":%s,"progress":%s,"current":"%s","started":%s,"finished":%s,"last_success":%s,"result":"%s","message":"%s","files":%s,"bytes":%s,"duration":%s}\n' \
    "$STATE" "$running" "$nas" "${progress:-0}" "$CURRENT" "$STARTED" "$FINISHED" "$LAST_SUCCESS" "$RESULT" "$MESSAGE" "$FILES" "$BYTES" "$DURATION"
}

do_start() {
  if busy; then echo "already running"; exit 0; fi
  env -u SSH_ORIGINAL_COMMAND nohup setsid "$SELF" run >/dev/null 2>&1 < /dev/null &
  echo "started"
}

do_shutdown_aorus() {
  if busy; then echo "refused: AORUS backup is running"; exit 1; fi
  echo "AORUS shutdown accepted"
  systemctl poweroff --no-block
}

do_shutdown_nas() {
  if busy; then echo "refused: AORUS backup is running"; exit 1; fi
  ssh -i /root/.ssh/ha_nas_shutdown \
    -o BatchMode=yes -o ConnectTimeout=10 \
    -o StrictHostKeyChecking=yes \
    -o UserKnownHostsFile=/root/.ssh/nas6tb_shutdown_known_hosts \
    -o HostKeyAlgorithms=+ssh-rsa \
    -o PubkeyAcceptedAlgorithms=+ssh-rsa \
    root@192.168.8.50 shutdown
}

finish() { # result message
  RESULT=$1; MESSAGE=$2; STATE=idle
  FINISHED=$(date +%s); DURATION=$((FINISHED - STARTED))
  [ "$RESULT" = ok ] && LAST_SUCCESS=$FINISHED
  save_state
}

share_config() { # share -> SOURCES (merged into the share) and REQUIRED (must be non-empty)
  local z=$DISK_Z/balong-NAS6TB/$1
  case "$1" in
    Immich)       SOURCES=("$z"); REQUIRED=("$z/baLong" "$z/taLong") ;;
    Videos)       SOURCES=("$z"); REQUIRED=("$z/Movies" "$z/TV shows") ;;
    CharlesFiles) SOURCES=("$z"); REQUIRED=("$z/Backup") ;;
    LittleTortle) SOURCES=("$z"); REQUIRED=("$z") ;;
    # Own shares on both hosts; on the AORUS disk they still sit under CharlesFiles
    NSwitch|PCGames) SOURCES=("$DISK_Y/balong-NAS6TB/CharlesFiles/$1"); REQUIRED=("${SOURCES[@]}") ;;
  esac
}

# Move destination files that no source has into the recovery folder (or just list them)
stage_obsolete() { # dry(0|1) recovery_dir destination source...
  python3 - "$@" <<'PY'
import os
import sys
from pathlib import Path

dry = sys.argv[1] == "1"
recovery_root, destination_root, *source_roots = map(Path, sys.argv[2:])
excluded_top = {"_db-backups", "_deleted-files"}
excluded_any = {"$RECYCLE.BIN", "System Volume Information", "Thumbs.db", ".recycle"}

def raise_walk_error(error):
    raise error

def file_paths(root):
    found = set()
    for current, directories, filenames in os.walk(
        root, topdown=True, followlinks=False, onerror=raise_walk_error
    ):
        current_path = Path(current)
        if current_path == root:
            directories[:] = [name for name in directories if name not in excluded_top]
        directories[:] = [name for name in directories if name not in excluded_any]
        for name in directories[:]:
            path = current_path / name
            if path.is_symlink():
                found.add(path.relative_to(root))
                directories.remove(name)
        for name in filenames:
            path = current_path / name
            if name not in excluded_any and (path.is_symlink() or path.is_file()):
                found.add(path.relative_to(root))
    return found

source_files = set().union(*(file_paths(root) for root in source_roots))
destination_files = file_paths(destination_root)
obsolete = sorted(destination_files - source_files, key=lambda path: path.as_posix())
if dry:
    print(f"Would move to recovery: {len(obsolete)}")
    for relative_path in obsolete[:25]:
        print(f"  {relative_path}")
else:
    for relative_path in obsolete:
        recovery_copy = recovery_root / relative_path
        recovery_copy.parent.mkdir(parents=True, exist_ok=True)
        os.replace(destination_root / relative_path, recovery_copy)
    # Remove folders emptied by the moves, unless a source still has them
    parents = {parent for path in obsolete for parent in path.parents if parent.parts}
    for folder in sorted(parents, key=lambda path: len(path.parts), reverse=True):
        target = destination_root / folder
        if not any((root / folder).is_dir() for root in source_roots) and not any(target.iterdir()):
            target.rmdir()
    print(f"Moved {len(obsolete)} source-deleted files to {recovery_root}")
PY
}

dump_immich_db() { # destination
  # Fresh database dump first (users, albums, faces, metadata); Immich's own schedule is off
  local dump="$1/_db-backups/immich-db-backup-$(date +%Y%m%dT%H%M%S).sql.gz"
  mkdir -p "$1/_db-backups"
  if ! { pct exec 101 -- docker exec immich_postgres pg_dumpall --clean --if-exists --username=postgres 2>>"$LOG" \
         | gzip > "$dump.tmp"; [ "${PIPESTATUS[0]}" -eq 0 ] && gzip -t "$dump.tmp" 2>>"$LOG"; }; then
    rm -f "$dump.tmp"
    return 1
  fi
  mv "$dump.tmp" "$dump"
  # Keep the newest dump of each of the last 14 days, so retries cannot push out older days
  ls -1 "$1"/_db-backups/immich-db-backup-*.sql.gz | sort -r \
    | awk -F'immich-db-backup-' '{ if (seen[substr($NF,1,8)]++ || ++days > 14) print }' | xargs -r -d '\n' rm -f
}

preview_share() { # destination, uses SOURCES
  local changes="$DIR/preview.txt"
  stage_obsolete 1 "$1/_deleted-files" "$1" "${SOURCES[@]}" || { ERR="could not compare files"; return 1; }
  rsync -rtn --no-perms --no-owner --no-group --modify-window=2 "${EXCLUDES[@]}" \
    --out-format='%i %n' "${SOURCES[@]/%//}" "$1/" >"$changes" || { ERR="rsync preview failed"; return 1; }
  echo "New files to copy: $(grep -c '^>f+++' "$changes")"
  echo "Existing files to overwrite: $(grep -c '^>f[^+]' "$changes")"
  grep '^>f[^+]' "$changes" | head -10
}

sync_share() { # share destination
  local recovery_root="$2/_deleted-files" rc files bytes
  mkdir -p "$recovery_root"
  find "$recovery_root" -mindepth 1 -maxdepth 1 -type d -name 'deleted-*' -mtime +27 \
    -exec rm -rf -- {} + >>"$LOG" 2>&1 || { ERR="recovery retention cleanup failed"; return 1; }

  if [ "$1" = Immich ]; then
    dump_immich_db "$2" || { ERR="database dump failed"; return 1; }
  fi

  stage_obsolete 0 "$recovery_root/deleted-$(date -u +%Y%m%dT%H%M%SZ)-$$" "$2" "${SOURCES[@]}" >>"$LOG" 2>&1 \
    || { ERR="could not stage source-deleted files in recovery"; return 1; }

  # No --delete: a file removed from the source mid-run is staged to recovery by the next run
  rsync -rt --no-perms --no-owner --no-group --modify-window=2 --partial \
    "${EXCLUDES[@]}" \
    --info=stats2,progress2 "${SOURCES[@]/%//}" "$2/" >"$SHARE_LOG" 2>&1
  rc=$?
  cat "$SHARE_LOG" >>"$LOG"
  files=$(grep -o 'Number of regular files transferred: [0-9,]*' "$SHARE_LOG" | grep -o '[0-9,]*$' | tr -d ,)
  bytes=$(grep -o 'Total transferred file size: [0-9,]*' "$SHARE_LOG" | grep -o '[0-9,]*$' | tr -d ,)
  FILES=$((FILES + ${files:-0})); BYTES=$((BYTES + ${bytes:-0}))
  [ $rc -eq 0 ] || [ $rc -eq 24 ] || { ERR="rsync exit code $rc"; return 1; }
}

backup_share() { # share run|preview
  local share=$1 nas="//$NAS_IP/$1" mnt="$MNT_PREFIX${1,,}" access=rw mounted_here=0 path rc
  [ "$2" = preview ] && access=ro
  ERR=""
  share_config "$share"
  mountpoint -q "$DISK_Z" && mountpoint -q "$DISK_Y" || { ERR="source disks not mounted"; return 1; }
  # An empty or missing source would otherwise push the whole NAS copy into recovery
  for path in "${REQUIRED[@]}"; do
    [ -n "$(ls -A "$path" 2>/dev/null)" ] || { ERR="source missing or empty: ${path##*/}"; return 1; }
  done

  if ! mountpoint -q "$mnt"; then
    mkdir -p "$mnt"
    mount -t cifs "$nas" "$mnt" -o "$access,vers=2.0,credentials=$CRED" >>"$LOG" 2>&1 \
      || { ERR="mount failed"; return 1; }
    mounted_here=1
  fi

  if [ "$(findmnt -rn -T "$mnt" -o SOURCE)" != "$nas" ] || [ "$(findmnt -rn -T "$mnt" -o FSTYPE)" != cifs ]; then
    ERR="SMB mount verification failed"; rc=1
  elif [ "$2" = preview ]; then
    preview_share "$mnt"; rc=$?
  else
    sync_share "$share" "$mnt"; rc=$?
  fi

  [ $mounted_here -eq 1 ] && umount "$mnt"
  return $rc
}

do_run() {
  exec 9>"$LOCK"
  flock -w 10 9 || exit 0 # a status poll holds the lock for a moment
  pgrep -f "rsync.*$MNT_PREFIX" >/dev/null && exit 0

  load_state
  STATE=running; STARTED=$(date +%s); MESSAGE=""; FILES=0; BYTES=0; CURRENT=""
  save_state
  : > "$LOG"

  nas_up || { finish failed "NAS6TB not reachable"; exit 1; }

  local share failures=""
  for share in "${SHARES[@]}"; do
    CURRENT=$share
    : > "$SHARE_LOG"
    save_state
    echo "=== $share $(date)" >>"$LOG"
    # One failed share does not stop the others, but the run counts as failed
    backup_share "$share" run || failures+="${failures:+; }$share: $ERR"
  done

  CURRENT=""
  [ -z "$failures" ] || { finish failed "$failures"; exit 1; }
  finish ok "ok"
}

do_preview() {
  exec 9>"$LOCK"
  flock -n 9 || { echo "refused: AORUS backup is running"; exit 1; }
  local share
  for share in "${SHARES[@]}"; do
    echo "=== $share"
    backup_share "$share" preview || echo "FAILED: $ERR"
  done
}

case "$MODE" in
  status) do_status ;;
  start)  do_start ;;
  shutdown-aorus) do_shutdown_aorus ;;
  shutdown-nas) do_shutdown_nas ;;
  run)    do_run ;;
  preview) do_preview ;;
esac
