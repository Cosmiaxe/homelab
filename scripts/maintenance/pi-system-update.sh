#!/bin/bash
set -Eeuo pipefail

exec >> /var/log/pi-system-update.log 2>&1

echo "===== Update started: $(date) ====="

apt-get update
apt-get upgrade -y

echo "===== Update finished: $(date) ====="
