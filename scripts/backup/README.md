# Backup scripts

`appdata-offsite-backup.sh` archives container appdata and copies it offsite with rclone.

What it does:

1. Stops containers with databases (e.g. Vaultwarden), so the backup is consistent
2. Creates a dated `tar.gz` without cache and transcode folders
3. Starts the containers again, even if something fails along the way (`trap`)
4. Uploads to an rclone remote
5. Keeps the last N archives offsite

Example:

```bash
RCLONE_REMOTE=offsite KEEP_REMOTE=6 STOP_CONTAINERS="vaultwarden" ./appdata-offsite-backup.sh
```

On Unraid it runs monthly through the **User Scripts** plugin.
