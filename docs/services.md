# Services

## Unraid server

| | |
|---|---|
| CPU | Intel Core i5-14400 (Quick Sync for Plex transcoding) |
| Board | Gigabyte B760 Gaming X DDR4 |
| RAM | 32 GB DDR4 |
| Storage | XFS array plus NVMe cache |
| HBA | LSI 9207-8i in IT mode |

Upgraded in December 2026 from an i7-8700K with a dedicated Nvidia Tesla P4 for transcoding. The new CPU's Quick Sync makes the separate GPU unnecessary and lowers power draw (measured with smart plugs).

### Containers

| Container | Purpose | Notes |
|---|---|---|
| Plex | Media server | Hardware transcoding through the iGPU |
| Sonarr, Radarr, Prowlarr | Media automation | |
| Seerr | Media requests | Used by family members |
| qBittorrent | Downloads | Traffic forced through a WireGuard VPN inside the container |
| Unpackerr | Extracts downloads | |
| Nginx Proxy Manager | Reverse proxy, TLS | |
| Netdata | Monitoring | |
| Tailscale | Remote access | |
| AdGuard Home | DNS | Own IP on the server network |
| Opskrifter | Recipe collection | Built by me: FastAPI + SQLite, import from links, portion scaling. LAN/VPN only. [Code](../docker/unraid/opskrifter) |

### Storage layout: hardlinks instead of copies

Downloads and the media library live on the same share, and every container maps it to the same path (`/data`). This lets Sonarr/Radarr import with **hardlinks**: instant, and no extra disk space, instead of copying every file.

```
/mnt/user/<share>/  ->  /data   (qBittorrent, Sonarr, Radarr, Plex, Unpackerr)
    downloads/
    movies/
    series/
```

## Raspberry Pi

A small, always-on Docker host managed with Portainer CE.

| Stack | Purpose |
|---|---|
| Vaultwarden | Self-hosted password manager (Bitwarden-compatible) |
| AdGuard Home | Secondary DNS, on the Pi's own IP |

Wired only. Wi-Fi is disabled so the Pi can't end up on two networks at once.

Example compose files: [../docker/orion-pi](../docker/orion-pi)

## External access

```mermaid
flowchart LR
    u[User] --> cf[Cloudflare<br/>proxy + TLS]
    cf -->|443, Cloudflare IPs only| gw[Gateway]
    gw --> npm[Nginx Proxy Manager]
    npm --> s1[Seerr]
    npm --> s2[Vaultwarden]
    admin[Me] -->|Tailscale| lan[Internal services]
```

- Public services go through Cloudflare's proxy, so the home IP is hidden and only Cloudflare can reach port 443.
- Admin interfaces are **not** exposed. I reach them over Tailscale.
