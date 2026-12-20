# Backup

## Strategy

| What | How | Where |
|---|---|---|
| Container appdata and configs | Scheduled rclone job, monthly | Offsite cloud storage |
| Sensitive personal files | Cryptomator vault (client-side encrypted) | Cloud storage |
| Vaultwarden | Included in the appdata backup | Offsite |

Principles:

- **Offsite.** A backup sitting in the same apartment as the server isn't a real backup.
- **Encrypted before upload** for anything sensitive. The cloud provider only ever sees ciphertext.
- **Test restores.** A backup you haven't restored from is only a hope.

## Script

A template version of the backup job is in [../scripts/backup](../scripts/backup).

<!-- TODO Emil: add schedule details and a note about how often you test a restore -->
