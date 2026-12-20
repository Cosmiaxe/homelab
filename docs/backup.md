# Backup

## Strategy

| What | How | When | Where |
|---|---|---|---|
| Container appdata (Unraid) | Appdata Backup plugin → local backup share | Monthly, 1st at 05:30 | Unraid array |
| Offsite copy of appdata | [`unraid-appdata-offsite.sh`](../scripts/backup/unraid-appdata-offsite.sh) with rclone `crypt` | Monthly, 1st at 08:00 | Encrypted cloud storage, 2 newest kept |
| Unraid USB/flash drive | Included in the appdata backup, copied to its own folder | Monthly | Encrypted cloud storage, kept permanently |
| Raspberry Pi (Docker volumes, Vaultwarden, compose files, home) | [`pi-backup.sh`](../scripts/backup/pi-backup.sh) with rclone `crypt` | Monthly, 1st at 03:00 | 35 days locally, ~3 months encrypted in the cloud |
| Sensitive personal files | Cryptomator vault | Continuous | Cloud storage, client-side encrypted |

```mermaid
flowchart LR
    ab[Appdata Backup plugin<br/>05:30] --> local[(Local backup share)]
    local --> script[Offsite script<br/>08:00]
    script --> check{Fresh, complete<br/>and finished?}
    check -- no --> warn[Discord warning]
    check -- yes --> up[rclone copy<br/>to crypt remote]
    up --> verify[rclone cryptcheck]
    verify -- fail --> err[Discord error<br/>no retention]
    verify -- ok --> flash[Flash backups<br/>to permanent folder]
    flash --> ret[Retention:<br/>keep 2 newest]
    ret --> ok[Discord success]
```

## Principles

- **Offsite.** A backup sitting in the same apartment as the server isn't a real backup.
- **Encrypted before upload.** The cloud provider only ever sees ciphertext.
- **Verify, then delete.** Old backups are only removed after the new one has been uploaded and verified.
- **Protect the boot drive separately.** Unraid's configuration lives on the USB stick, so those backups are never pruned.
- **Loud failures, and loud silence.** Every run reports to Discord. The Pi also pushes to Uptime Kuma, so a backup that never ran raises an alert too.
