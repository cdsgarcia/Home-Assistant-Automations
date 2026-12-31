#!/bin/bash
# Immich backup: AORUS -> NAS6TB (\\192.168.8.50\Immich, SMB 2.0 only).
# Installed on AORUS as /usr/local/bin/immich-backup.sh.
#
# Home Assistant calls it over SSH with a key restricted to this script
# (authorized_keys: command="/usr/local/bin/immich-backup.sh",restrict ...).
# Over SSH only "status", "start", and guarded shutdown actions are accepted.
# "run" is used internally.
#
#   status -> JSON for HA sensors (state, last_success, progress, nas_up ...)
#   start  -> launch a background run
#   run    -> do the backup (fresh Immich DB dump, then rsync photos)
#
# Source-deleted files are retained on NAS6TB for 28 days; replaced files are not versioned.
# The NAS credentials are read from /root/.nas6tb_smb (root only, not in the repo).

SRC=/mnt/disk-z/balong-NAS6TB/Immich
MNT=/mnt/nas6tb-immich
NAS=//192.168.8.50/Immich
NAS_IP=192.168.8.50
CRED=/root/.nas6tb_smb
DIR=/var/lib/immich-backup
ENVF=$DIR/state.env
LOG=$DIR/last_run.log
LOCK=$DIR/run.lock
SELF=/usr/local/bin/immich-backup.sh

mkdir -p "$DIR"

MODE="${SSH_ORIGINAL_COMMAND:-${1:-status}}"
case "$MODE" in
  status|start|shutdown-aorus|shutdown-nas) ;;
  run) [ -n "${SSH_ORIGINAL_COMMAND:-}" ] && { echo "denied"; exit 1; } ;;
  *) echo "denied"; exit 1 ;;
esac

load_state() {
  STATE=idle STARTED=0 FINISHED=0 LAST_SUCCESS=0 RESULT=never MESSAGE="" FILES=0 BYTES=0 DURATION=0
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
EOF
  mv "$ENVF.tmp" "$ENVF"
}

nas_up() { timeout 3 bash -c "</dev/tcp/$NAS_IP/445" 2>/dev/null; }

# True while one of our runs holds the lock, or a manual rsync to the NAS mount is active
busy() {
  ( flock -n 9 ) 9>"$LOCK" && ! pgrep -f "rsync.*$MNT" >/dev/null && return 1
  return 0
}

do_status() {
  load_state
  local running=false nas=false progress=0 pct
  nas_up && nas=true
  if busy; then
    running=true
    STATE=running
    pct=$(tail -c 400 "$LOG" 2>/dev/null | tr '\r' '\n' | grep -o '[0-9]\+%' | tail -1)
    progress=${pct%\%}
  elif [ "$STATE" = running ]; then
    STATE=idle
    RESULT=failed; MESSAGE="run ended unexpectedly"
  fi
  printf '{"state":"%s","running":%s,"nas_up":%s,"progress":%s,"started":%s,"finished":%s,"last_success":%s,"result":"%s","message":"%s","files":%s,"bytes":%s,"duration":%s}\n' \
    "$STATE" "$running" "$nas" "${progress:-0}" "$STARTED" "$FINISHED" "$LAST_SUCCESS" "$RESULT" "$MESSAGE" "$FILES" "$BYTES" "$DURATION"
}

do_start() {
  if busy; then echo "already running"; exit 0; fi
  env -u SSH_ORIGINAL_COMMAND nohup setsid "$SELF" run >/dev/null 2>&1 < /dev/null &
  echo "started"
}

do_shutdown_aorus() {
  if busy; then echo "refused: Immich backup is running"; exit 1; fi
  echo "AORUS shutdown accepted"
  systemctl poweroff --no-block
}

do_shutdown_nas() {
  if busy; then echo "refused: Immich backup is running"; exit 1; fi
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

do_run() {
  exec 9>"$LOCK"
  flock -n 9 || exit 0
  pgrep -f "rsync.*$MNT" >/dev/null && exit 0

  load_state
  STATE=running; STARTED=$(date +%s); MESSAGE=""; FILES=0; BYTES=0
  save_state
  : > "$LOG"

  nas_up || { finish failed "NAS6TB not reachable"; exit 1; }
  if ! mountpoint -q /mnt/disk-z || [ ! -d "$SRC/baLong" ] || [ ! -d "$SRC/taLong" ]; then
    finish failed "Immich source mount or library directories unavailable"; exit 1
  fi

  local mounted_here=0
  if ! mountpoint -q "$MNT"; then
    mkdir -p "$MNT"
    mount -t cifs "$NAS" "$MNT" -o rw,vers=2.0,credentials="$CRED" >>"$LOG" 2>&1 \
      || { finish failed "mount of $NAS failed"; exit 1; }
    mounted_here=1
  fi

  local mounted_source mounted_type
  mounted_source=$(findmnt -rn -T "$MNT" -o SOURCE)
  mounted_type=$(findmnt -rn -T "$MNT" -o FSTYPE)
  if [ "$mounted_source" != "$NAS" ] || [ "$mounted_type" != "cifs" ]; then
    [ "$mounted_here" -eq 1 ] && umount "$MNT"
    finish failed "NAS6TB SMB mount verification failed"; exit 1
  fi

  local recovery_root="$MNT/_deleted-files"
  mkdir -p "$recovery_root"
  if ! find "$recovery_root" -mindepth 1 -maxdepth 1 -type d -name 'deleted-*' -mtime +27 \
      -exec rm -rf -- {} + >>"$LOG" 2>&1; then
    [ "$mounted_here" -eq 1 ] && umount "$MNT"
    finish failed "recovery retention cleanup failed"; exit 1
  fi

  # Fresh database dump first (users, albums, faces, metadata); Immich's own schedule is off
  local dump="$MNT/_db-backups/immich-db-backup-$(date +%Y%m%dT%H%M%S).sql.gz"
  mkdir -p "$MNT/_db-backups"
  if ! { pct exec 101 -- docker exec immich_postgres pg_dumpall --clean --if-exists --username=postgres 2>>"$LOG" \
         | gzip > "$dump.tmp"; [ "${PIPESTATUS[0]}" -eq 0 ] && gzip -t "$dump.tmp" 2>>"$LOG"; }; then
    rm -f "$dump.tmp"
    [ $mounted_here -eq 1 ] && umount "$MNT"
    finish failed "database dump failed"; exit 1
  fi
  mv "$dump.tmp" "$dump"
  ls -1t "$MNT"/_db-backups/immich-db-backup-*.sql.gz | tail -n +15 | xargs -r rm -f # keep the newest 14

  local recovery_run="$recovery_root/deleted-$(date -u +%Y%m%dT%H%M%SZ)-$$"
  if ! python3 - "$SRC" "$MNT" "$recovery_run" >>"$LOG" 2>&1 <<'PY'
import os
import sys
from pathlib import Path

source_root, destination_root, recovery_root = map(Path, sys.argv[1:])
excluded = {"_db-backups", "_deleted-files"}

def raise_walk_error(error):
    raise error

def file_paths(root):
    found = set()
    for current, directories, filenames in os.walk(
        root, topdown=True, followlinks=False, onerror=raise_walk_error
    ):
        current_path = Path(current)
        if current_path == root:
            directories[:] = [name for name in directories if name not in excluded]
        for name in directories[:]:
            path = current_path / name
            if path.is_symlink():
                found.add(path.relative_to(root))
                directories.remove(name)
        for name in filenames:
            path = current_path / name
            if path.is_symlink() or path.is_file():
                found.add(path.relative_to(root))
    return found

source_files = file_paths(source_root)
destination_files = file_paths(destination_root)
obsolete = sorted(destination_files - source_files, key=lambda path: path.as_posix())
for relative_path in obsolete:
    original = destination_root / relative_path
    recovery_copy = recovery_root / relative_path
    recovery_copy.parent.mkdir(parents=True, exist_ok=True)
    os.replace(original, recovery_copy)

print(f"Moved {len(obsolete)} source-deleted files to {recovery_root}")
PY
  then
    [ "$mounted_here" -eq 1 ] && umount "$MNT"
    finish failed "could not stage source-deleted files in recovery"; exit 1
  fi

  rsync -rt --no-perms --no-owner --no-group --modify-window=2 --partial \
    --delete-delay \
    --exclude=/_db-backups --exclude=/_deleted-files \
    --info=stats2,progress2 "$SRC/" "$MNT/" >>"$LOG" 2>&1
  local rc=$?
  FILES=$(grep -o 'Number of regular files transferred: [0-9,]*' "$LOG" | tail -1 | grep -o '[0-9,]*$' | tr -d ,)
  BYTES=$(grep -o 'Total transferred file size: [0-9,]*' "$LOG" | tail -1 | grep -o '[0-9,]*$' | tr -d ,)
  FILES=${FILES:-0}; BYTES=${BYTES:-0}

  if [ $rc -ne 0 ] && [ $rc -ne 24 ]; then
    [ $mounted_here -eq 1 ] && umount "$MNT"
    finish failed "rsync exit code $rc"; exit 1
  fi

  [ $mounted_here -eq 1 ] && umount "$MNT"
  finish ok "ok"
}

case "$MODE" in
  status) do_status ;;
  start)  do_start ;;
  shutdown-aorus) do_shutdown_aorus ;;
  shutdown-nas) do_shutdown_nas ;;
  run)    do_run ;;
esac
