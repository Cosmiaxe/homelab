#!/usr/bin/env bash
# Offsite backup of container appdata with rclone.
# Template version; my real job runs monthly from the Unraid User Scripts plugin.
#
# Prerequisites: an rclone remote configured with `rclone config` (name set in RCLONE_REMOTE).
# Settings can be overridden with environment variables, so nothing personal lives in the script.

set -euo pipefail

SOURCE_DIR="${SOURCE_DIR:-/mnt/user/appdata}"
RCLONE_REMOTE="${RCLONE_REMOTE:-offsite}"
REMOTE_PATH="${REMOTE_PATH:-backups/appdata}"
ARCHIVE_DIR="${ARCHIVE_DIR:-/mnt/user/backup/staging}"
KEEP_REMOTE="${KEEP_REMOTE:-6}"          # number of archives to keep offsite
LOG_FILE="${LOG_FILE:-/var/log/appdata-backup.log}"

# Containers to stop during the backup so databases are consistent
STOP_CONTAINERS=(${STOP_CONTAINERS:-vaultwarden})

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG_FILE"; }

restart_containers() {
  for c in "${STOP_CONTAINERS[@]}"; do
    docker start "$c" >/dev/null 2>&1 && log "Started $c" || true
  done
}
trap restart_containers EXIT

stamp="$(date +%Y-%m-%d)"
archive="$ARCHIVE_DIR/appdata-$stamp.tar.gz"
mkdir -p "$ARCHIVE_DIR"

log "=== Backup started ==="

for c in "${STOP_CONTAINERS[@]}"; do
  docker stop "$c" >/dev/null 2>&1 && log "Stopped $c" || log "Could not stop $c (not running?)"
done

log "Creating archive $archive"
tar --exclude='*/cache/*' --exclude='*/Cache/*' --exclude='*/transcode/*' \
    -czf "$archive" -C "$(dirname "$SOURCE_DIR")" "$(basename "$SOURCE_DIR")"

restart_containers
trap - EXIT

log "Uploading to $RCLONE_REMOTE:$REMOTE_PATH"
rclone copy "$archive" "$RCLONE_REMOTE:$REMOTE_PATH" --log-file "$LOG_FILE" --log-level INFO

log "Pruning offsite archives (keeping $KEEP_REMOTE)"
rclone lsf "$RCLONE_REMOTE:$REMOTE_PATH" --files-only | sort | head -n -"$KEEP_REMOTE" | while read -r old; do
  rclone deletefile "$RCLONE_REMOTE:$REMOTE_PATH/$old" && log "Deleted $old"
done

rm -f "$archive"
log "=== Backup finished ==="
