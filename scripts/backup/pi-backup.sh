#!/bin/bash
# =============================================================================
#  Orion-Pi – backup af Docker-volumes, Vaultwarden og /home/cosmiaxe
#  Krypteret upload til pCloud via rclone crypt (Crypt-offsite:CryptPI)
#
#  Hemmeligheder (Discord-webhook, Uptime Kuma push-URL) ligger i
#  /etc/pi-backup.env – IKKE i dette script.
# =============================================================================
set -Eeuo pipefail

# --- Indstillinger -----------------------------------------------------------
ENV_FILE="/etc/pi-backup.env"
export RCLONE_CONFIG="/home/cosmiaxe/.config/rclone/rclone.conf"

BACKUP_ROOT="/mnt/backup"
DATE="$(date +%Y-%m-%d)"
BACKUP_DIR="${BACKUP_ROOT}/${DATE}"
CLOUD_BASE="Crypt-offsite:CryptPI"

KEEP_LOCAL_DAYS=35     # lokale backups på Pi'en
KEEP_CLOUD_DAYS=95     # ca. 3 måneders historik i skyen

LOG="/var/log/pi-backup.log"
LOCK="/var/lock/pi-backup.lock"

DISCORD_WEBHOOK=""
KUMA_PUSH_URL=""
[ -f "$ENV_FILE" ] && source "$ENV_FILE"

# --- Log alt (både manuelt og fra cron) --------------------------------------
exec > >(tee -a "$LOG") 2>&1
echo
echo "===== $(date '+%F %T') – Pi-backup starter ====="

# --- Kun én kørsel ad gangen -------------------------------------------------
exec 9>"$LOCK"
if ! flock -n 9; then
  echo "En backup kører allerede – stopper."
  exit 1
fi

# --- Notifikationer ----------------------------------------------------------
notify() {
  [ -n "$DISCORD_WEBHOOK" ] || return 0
  local json
  json=$(printf '{"content": "%s"}' "$1")
  curl -fsS -m 15 -H "Content-Type: application/json" -X POST -d "$json" "$DISCORD_WEBHOOK" >/dev/null || true
}

kuma() {   # $1 = up|down, $2 = besked
  [ -n "$KUMA_PUSH_URL" ] || return 0
  curl -fsS -m 15 --get --data-urlencode "status=$1" --data-urlencode "msg=$2" \
       "$KUMA_PUSH_URL" >/dev/null || true
}

on_error() {
  local rc=$? line=$1
  echo "FEJL: linje ${line}, exit-kode ${rc}"
  notify "❌ Pi-backup FEJLEDE på $(hostname) – linje ${line}, exit ${rc}. Se ${LOG}"
  kuma down "Fejl linje ${line} (exit ${rc})"
  exit "$rc"
}
trap 'on_error $LINENO' ERR

# tar giver exit 1 hvis en fil ændrer sig undervejs – det er ok, kun >1 er fejl
safe_tar() {
  local rc=0
  tar --warning=no-file-changed -czf "$@" || rc=$?
  [ "$rc" -le 1 ] || return "$rc"
}

WARNINGS=()

# --- 0) Tjek at cloud-adgangen virker FØR vi går i gang ----------------------
echo "Tjekker forbindelse til ${CLOUD_BASE}..."
rclone lsd "$CLOUD_BASE" >/dev/null

mkdir -p "$BACKUP_DIR"

# --- 1) Docker-volumes -------------------------------------------------------
for VOL in $(docker volume ls -q); do
  echo "Volume: $VOL"
  if ! docker run --rm -v "$VOL":/volume -v "$BACKUP_DIR":/backup \
         alpine tar czf "/backup/${VOL}.tar.gz" -C /volume . ; then
    WARNINGS+=("volume $VOL")
  fi
done

# --- 2) docker-compose-filer -------------------------------------------------
if [ -d /home/cosmiaxe/docker ]; then
  cp -r /home/cosmiaxe/docker "$BACKUP_DIR/docker-compose"
fi

# --- 3) Vaultwarden ----------------------------------------------------------
if [ -d /home/docker/vaultwarden ]; then
  echo "Vaultwarden..."
  safe_tar "$BACKUP_DIR/vaultwarden.tar.gz" -C /home/docker vaultwarden
fi

# --- 4) Brugerfiler ----------------------------------------------------------
if [ -d /home/cosmiaxe ]; then
  echo "Brugerfiler (/home/cosmiaxe)..."
  safe_tar "$BACKUP_DIR/home-cosmiaxe.tar.gz" -C /home/cosmiaxe .
fi

SIZE="$(du -sh "$BACKUP_DIR" | cut -f1)"
echo "Lokal backup færdig: $BACKUP_DIR ($SIZE)"

# --- 5) Upload + verificér ---------------------------------------------------
DEST="${CLOUD_BASE}/${DATE}"
echo "Uploader til ${DEST}..."
rclone copy "$BACKUP_DIR" "$DEST" --fast-list --retries 3
echo "Verificerer upload (cryptcheck)..."
rclone cryptcheck "$BACKUP_DIR" "$DEST" --one-way

# --- 6) Retention – kører KUN hvis upload lykkedes ---------------------------
purge_old() {  # $1 = antal dage, $2 = "local"|"cloud"
  local cutoff d
  cutoff="$(date -d "-$1 days" +%s)"
  if [ "$2" = local ]; then
    for d in "$BACKUP_ROOT"/20??-??-??; do
      [ -d "$d" ] || continue
      if [ "$(date -d "$(basename "$d")" +%s)" -lt "$cutoff" ]; then
        echo "Sletter lokal: $d"; rm -rf -- "$d"
      fi
    done
  else
    rclone lsf "$CLOUD_BASE" --dirs-only | sed 's#/$##' \
      | grep -E '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' \
      | while read -r d; do
          if [ "$(date -d "$d" +%s)" -lt "$cutoff" ]; then
            echo "Sletter i skyen: ${CLOUD_BASE}/${d}"
            rclone purge "${CLOUD_BASE}/${d}"
          fi
        done
  fi
}
purge_old "$KEEP_LOCAL_DAYS" local
purge_old "$KEEP_CLOUD_DAYS" cloud

# --- 7) Færdig ---------------------------------------------------------------
if [ ${#WARNINGS[@]} -gt 0 ]; then
  notify "⚠️ Pi-backup færdig med advarsler ($SIZE): ${WARNINGS[*]}"
  kuma up "OK med advarsler: ${WARNINGS[*]}"
else
  notify "✅ Pi-backup OK – ${DATE} ($SIZE)"
  kuma up "OK ${DATE} (${SIZE})"
fi
echo "===== $(date '+%F %T') – færdig ====="
