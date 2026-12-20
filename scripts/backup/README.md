# Backup scripts

## `unraid-appdata-offsite.sh`

Uploads the newest appdata backup from Unraid to encrypted cloud storage. It runs from the **User Scripts** plugin on the 1st of every month at 08:00, after the Appdata Backup plugin has finished its run at 05:30.

What it does:

1. **Finds the newest backup folder** (`ab_YYYYMMDD_HHMMSS`) and checks that it is:
   - not too old (warns if Appdata Backup didn't run),
   - finished (skips if files changed in the last 15 minutes),
   - complete, including a USB/flash backup.
2. **Uploads with rclone** to a `crypt` remote. Files are encrypted on the server before they leave, so the cloud provider only stores ciphertext.
3. **Verifies the upload** with `rclone cryptcheck`, comparing local files against the encrypted copies.
4. **Copies flash backups to a permanent folder** that retention never touches. Losing the Unraid USB stick is the worst-case scenario.
5. **Applies retention** (keeps the 2 newest), and **only if upload and verification succeeded**. A failed run never deletes a good backup.
6. **Sends a Discord notification** for success, warnings and errors, including the last errors from the log. An `ERR` trap catches anything unexpected.

The webhook URL is read from a file outside the repo, never stored in the script.

Comments in the script are in Danish.

## `pi-backup.sh`

Backs up the Raspberry Pi. It runs from root's crontab at 03:00 on the 1st of every month.

What it does:

1. **Checks cloud access first** (`rclone lsd`), so it doesn't spend time packing a backup it can't upload.
2. **Takes a lock** (`flock`), so two runs can never overlap.
3. **Backs up every Docker volume** with a throwaway Alpine container, plus compose files, Vaultwarden data and the home folder.
4. **Tolerates files changing during `tar`** (exit code 1) but fails on real errors.
5. **Uploads to an rclone `crypt` remote and verifies** with `cryptcheck`.
6. **Applies retention only after a verified upload:** 35 days locally, about 3 months in the cloud.
7. **Reports in two ways:** a Discord message, and a push to **Uptime Kuma**. If the push stops arriving, Kuma raises an alert, which also catches the case where the script never ran at all.

Secrets (webhook and push URL) live in `/etc/pi-backup.env`, never in the script. See [`pi-backup.env.example`](pi-backup.env.example).
