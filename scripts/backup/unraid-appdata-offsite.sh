#!/bin/bash
# Upload af nyeste Appdata Backup til pCloud (via Crypt-offsite)
# Schedule i User Scripts (custom cron): 0 8 1 * *   -> kl. 08:00 den 1. i måneden,
# efter Appdata Backup (05:30) er færdig.
set -euo pipefail

SOURCE_DIR="/mnt/user/Backups/Emil_appdata"
DEST="Crypt-offsite:Unraid/Emil_appdata"
KEEP_BACKUPS=2
MAX_AGE_DAYS=2
# USB/flash-backups gemmes permanent her (rammes IKKE af retention)
FLASH_DEST="Crypt-offsite:Unraid/Flash"

# Discord-webhook til notifikationer. Ligger i en fil uden for repoet (aldrig i scriptet):
#   echo 'https://discord.com/api/webhooks/...' > /boot/config/secrets/discord_webhook && chmod 600 $_
DISCORD_WEBHOOK="${DISCORD_WEBHOOK:-$(cat /boot/config/secrets/discord_webhook 2>/dev/null || true)}"

LOG_FILE="/mnt/user/logs/appdata_upload_$(date +%Y-%m).log"
mkdir -p /mnt/user/logs

log() { echo "[$(date)] $*" | tee -a "$LOG_FILE"; }

notify() {
  local msg="$1"
  [ -n "$DISCORD_WEBHOOK" ] || return 0
  curl -sS -H "Content-Type: application/json" \
    -X POST \
    -d "{\"content\": \"$msg\"}" \
    "$DISCORD_WEBHOOK" >/dev/null || true
}

on_error() {
  local exit_code="$?"
  local line_no="${BASH_LINENO[0]}"
  notify "❌ Appdata upload fejlede (exit $exit_code) på linje $line_no – $(date)"
}
trap on_error ERR

last_errors() {
  grep -E 'ERROR' "$LOG_FILE" | tail -n 3 | cut -c1-250 | tr -d '"\\' | tr '\n' ' '
}

log "Starter upload af nyeste appdata-backup (mappe)..."
log "SOURCE_DIR: $SOURCE_DIR"
log "DEST: $DEST"

[ -d "$SOURCE_DIR" ] || { log "FEJL: SOURCE_DIR findes ikke: $SOURCE_DIR"; exit 1; }

LATEST_DIR="$(find "$SOURCE_DIR" -maxdepth 1 -type d -name "ab_*" -printf '%T@ %p\n' \
  | sort -nr | head -n 1 | cut -d' ' -f2-)"

[ -n "${LATEST_DIR:-}" ] || { log "FEJL: Fandt ingen backup-mapper der matcher ab_*"; exit 1; }

BASENAME="$(basename "$LATEST_DIR")"
REMOTE_PATH="${DEST}/${BASENAME}"

log "Nyeste backup-mappe fundet: $LATEST_DIR"
log "Uploader til: $REMOTE_PATH"

# --- Alders-check: advar hvis nyeste backup er gammel (dato fra navnet ab_YYYYMMDD_HHMMSS)
AGE_WARNING=""
BACKUP_DATE="${BASENAME:3:8}"
if AGE_SECS=$(date -d "$BACKUP_DATE" +%s 2>/dev/null); then
  AGE_DAYS=$(( ( $(date +%s) - AGE_SECS ) / 86400 ))
  if [ "$AGE_DAYS" -gt "$MAX_AGE_DAYS" ]; then
    AGE_WARNING=" ⚠️ (backup er ${AGE_DAYS} dage gammel)"
    log "ADVARSEL: Nyeste backup ${BASENAME} er ${AGE_DAYS} dage gammel"
    notify "⚠️ Nyeste appdata-backup (${BASENAME}) er ${AGE_DAYS} dage gammel – har Appdata Backup kørt?"
  fi
else
  log "ADVARSEL: Kunne ikke læse dato fra mappenavn: $BASENAME"
fi

# --- Tjek at der er en USB/flash-backup i nyeste mappe
FLASH_WARNING=""
if ! find "$LATEST_DIR" -maxdepth 1 -iname '*backup*.zip' | grep -q .; then
  FLASH_WARNING=" ⚠️ (ingen USB-backup i mappen)"
  log "ADVARSEL: Ingen USB/flash-backup fundet i ${BASENAME}"
  notify "⚠️ Ingen USB/flash-backup i ${BASENAME} – lav en manuel: cd /boot && zip -rq <sti>.zip ."
fi

# --- Spring over hvis backup-mappen stadig ændres (skrevet inden for 15 min)
if [ -n "$(find "$LATEST_DIR" -newermt '-15 minutes' -print -quit)" ]; then
  log "Backup-mappen ændres stadig – springer over"
  notify "⚠️ Appdata upload sprunget over – ${BASENAME} er ikke færdig endnu"
  exit 0
fi

# --- Upload
rc=0
rclone copy "$LATEST_DIR" "$REMOTE_PATH" \
  --fast-list \
  --retries 5 --low-level-retries 20 --retries-sleep 30s \
  --log-file "$LOG_FILE" --log-level INFO || rc=$?

if [ "$rc" -ne 0 ]; then
  err="$(last_errors)"
  log "rclone copy fejlede (exit $rc): $err"
  trap - ERR
  notify "❌ rclone copy fejlede (exit $rc) – ${BASENAME}: ${err}"
  exit "$rc"
fi

log "Upload færdig ✅"

# --- Verifikation: cryptcheck sammenligner lokale filer med de krypterede i pCloud
log "Verificerer upload med cryptcheck..."
rc=0
rclone cryptcheck "$LATEST_DIR" "$REMOTE_PATH" --one-way \
  --log-file "$LOG_FILE" --log-level INFO || rc=$?

if [ "$rc" -ne 0 ]; then
  err="$(last_errors)"
  log "cryptcheck fejlede (exit $rc): $err"
  trap - ERR
  notify "❌ Verifikation fejlede (exit $rc) – ${BASENAME}: ${err} – retention IKKE kørt"
  exit "$rc"
fi

log "Verifikation OK ✅"

# --- USB/flash: kopiér alle flash-zips til permanent mappe (copy sletter aldrig noget i pCloud)
log "Kopierer USB/flash-backups til $FLASH_DEST (permanent)"
rc=0
rclone copy "$SOURCE_DIR" "$FLASH_DEST" \
  --max-depth 1 --include "*backup*.zip" \
  --retries 5 --low-level-retries 20 --retries-sleep 30s \
  --log-file "$LOG_FILE" --log-level INFO || rc=$?
rclone copy "$LATEST_DIR" "$FLASH_DEST" \
  --max-depth 1 --include "*backup*.zip" \
  --retries 5 --low-level-retries 20 --retries-sleep 30s \
  --log-file "$LOG_FILE" --log-level INFO || rc=$?

if [ "$rc" -ne 0 ]; then
  err="$(last_errors)"
  log "USB-upload fejlede (exit $rc): $err"
  notify "⚠️ USB/flash-upload fejlede (exit $rc): ${err} – appdata-upload er OK"
else
  log "USB/flash-upload færdig ✅"
fi

# --- Retention (kører kun når upload + verifikation er OK)
log "Retention: beholder nyeste ${KEEP_BACKUPS} backups i cloud under $DEST"
rclone lsf "$DEST" --dirs-only 2>/dev/null \
  | grep -E '^ab_[0-9]{8}_[0-9]{6}/$' \
  | sed 's#/$##' \
  | sort -r \
  | tail -n +$((KEEP_BACKUPS+1)) \
  | while read -r old; do
      log "Sletter gammel cloud-backup: ${DEST}/${old}"
      rclone purge "${DEST}/${old}" --log-file "$LOG_FILE" --log-level INFO
    done

log "Retention færdig ✅"

notify "✅ Appdata upload færdig og verificeret – ${BASENAME}${AGE_WARNING}${FLASH_WARNING} (beholder ${KEEP_BACKUPS} backups) – $(date)"