#!/bin/sh
# Installed on NAS6TB as /root/ha-nas-shutdown.sh (mode 700).
# The HA key in /root/.ssh/authorized_keys is forced to this script:
#   command="/root/ha-nas-shutdown.sh",no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty ssh-rsa <public key>
case "$SSH_ORIGINAL_COMMAND" in
  probe) echo "nas-shutdown-key-ok" ;;
  shutdown)
    sync
    SHUTDOWN=$(command -v shutdown) || exit 1
    exec "$SHUTDOWN" -h now
    ;;
  *) echo "denied"; exit 1 ;;
esac
