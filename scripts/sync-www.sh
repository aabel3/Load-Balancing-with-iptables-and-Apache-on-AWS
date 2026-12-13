#!/bin/bash
# sync-www.sh
# Purpose: Keep /var/www/html on a slave in sync with www (pull, then push) over SSH
#          Run it from cron on each slave, for example every 5 minutes:
#          */5 * * * * /home/<user>/sync-www.sh
#
# Usage: ./sync-www.sh
#
# Written by: Avraham Abel

# Settings (override with environment variables)
SYNC_USER="${SYNC_USER:-$USER}"
SYNC_KEY="${SYNC_KEY:-$HOME/.ssh/id_rsa_wwwsync}"
WWW="${WWW:-10.3.45.11}"
WEB_DIR="${WEB_DIR:-/var/www/html}"
LOG_FILE="${LOG_FILE:-$HOME/sync-www.log}"

# Only one copy at a time (cron could start a second run while the first is still going)
exec 9> "/tmp/sync-www.lock"
if ! flock -n 9
then
 echo "$(date '+%F %T') another sync is still running, skipping" >> "$LOG_FILE"
 exit 0
fi

# Pull: files from www to this slave (-a archive, -u skip files that are newer here)
rsync -e "ssh -i ${SYNC_KEY}" -au --exclude="nextcloud" "${SYNC_USER}@${WWW}:${WEB_DIR}/" "${WEB_DIR}/" >> "$LOG_FILE" 2>&1
pull=$?

# Push: files from this slave to www
rsync -e "ssh -i ${SYNC_KEY}" -au --exclude="nextcloud" "${WEB_DIR}/" "${SYNC_USER}@${WWW}:${WEB_DIR}/" >> "$LOG_FILE" 2>&1
push=$?

echo "$(date '+%F %T') pull=${pull} push=${push}" >> "$LOG_FILE"
[ "$pull" -eq 0 ] && [ "$push" -eq 0 ]
