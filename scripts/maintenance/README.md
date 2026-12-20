# Maintenance

## `pi-system-update.sh`

Nightly OS updates on the Raspberry Pi (`apt-get update && apt-get upgrade -y`), run from root's crontab at 04:00 and logged to `/var/log/pi-system-update.log`.

Container images are updated separately.
