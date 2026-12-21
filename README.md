# Homelab

My home network and self-hosted services. I use it to learn by doing: segmenting a network properly, writing my own firewall policies, running services in containers, and fixing things when they break.

I work in infrastructure and network operations during the day (Cisco ISE, Catalyst Center/SDA, Windows Server, vSphere). This is where I try things out on my own time.

> Public IPs, domain names, credentials and port forwards are deliberately left out of this repo.

---

## At a glance

| Area | What runs here |
|---|---|
| **Network** | UniFi Cloud Gateway Max, USW-Lite-8-PoE, U7 Pro + U7 Lite access points |
| **Segmentation** | 5 networks + VPN in 8 firewall zones, default-deny between zones |
| **Security** | IPS/IDS (notify and block), honeypot, region blocking, DNS-bypass blocking, Cloudflare-only inbound HTTPS |
| **Compute** | Unraid server (i5-14400, 32 GB) and a Raspberry Pi Docker host |
| **DNS** | Two AdGuard Home instances for filtering and local name resolution |
| **Remote access** | WireGuard VPN on the gateway, Tailscale, Cloudflare reverse proxy + Nginx Proxy Manager |
| **Backup** | Encrypted, verified offsite backups with rclone (+ Discord alerts), Cryptomator for personal files |

## Topology

```mermaid
flowchart TB
    internet((Internet))
    cf[Cloudflare<br/>DNS + proxy]
    gw[UniFi Cloud Gateway Max<br/>Zone-based firewall · IPS/IDS]
    sw[USW-Lite-8-PoE]
    ap[U7 Pro + U7 Lite APs]

    internet --- cf --- gw
    gw --- sw
    sw --- ap

    subgraph INT[Internal · VLAN 1 · 10.0.0.0/24]
        mgmt[Network management<br/>trusted devices]
    end
    subgraph DMZ[DMZ · VLAN 10 · 10.0.10.0/24]
        unraid[Unraid server<br/>Docker services]
        pi[Raspberry Pi<br/>Portainer · Vaultwarden]
        dns1[AdGuard Home #1]
        dns2[AdGuard Home #2]
    end
    subgraph IOT[IoT · VLAN 20 · 10.0.20.0/24]
        tv[TV · Hue · smart plugs]
    end
    subgraph GUEST[Guest · VLAN 30 · 10.0.30.0/24]
        guests[Guest devices<br/>portal + isolation]
    end
    subgraph CLI[Clients · VLAN 40]
        clients[Phones · tablets · laptops]
    end

    sw --- INT
    sw --- DMZ
    ap -.-> IOT
    ap -.-> GUEST
    ap -.-> CLI
```

Details: [docs/network.md](docs/network.md)

## Services

| Service | Host | Purpose |
|---|---|---|
| Plex | Unraid | Media server (Intel Quick Sync for transcoding) |
| Sonarr / Radarr / Prowlarr | Unraid | Media automation |
| Seerr | Unraid | Media requests for family |
| qBittorrent (VPN) | Unraid | Downloads, routed through a WireGuard VPN container |
| Nginx Proxy Manager | Unraid | Reverse proxy with TLS |
| Netdata | Unraid | Host and container monitoring |
| Tailscale | Unraid | Remote access without opening ports |
| AdGuard Home | Unraid + Pi | DNS filtering, two instances for redundancy |
| Opskrifter | Unraid | Self-built recipe app (FastAPI + SQLite), LAN/VPN only. [Code](docker/unraid/opskrifter) |
| Vaultwarden | Pi | Self-hosted password manager |
| Portainer CE | Pi | Container management |

More: [docs/services.md](docs/services.md)

## Design choices

- **Everything that is exposed sits in the DMZ.** Clients can reach services there, but the DMZ cannot initiate connections into Internal, Clients or VPN, and cannot reach the gateway itself.
- **IoT is blocked from everything by default.** Only two explicit holes: DNS to my resolvers, and the TV to Plex. IoT devices are isolated from each other too.
- **All DNS goes through my own resolvers.** Devices that try to use their own DNS servers (port 53/853) are blocked, so filtering cannot be bypassed.
- **Inbound HTTPS only from Cloudflare.** The WAN port forward only accepts Cloudflare's published IP ranges.
- **Narrow exceptions.** When the IPS blocked a legitimate service, I suppressed the single signature instead of excluding the host. See the write-up below.

## Troubleshooting write-ups

Real problems I have run into and how I found the cause:

- [UniFi IPS was blocking my own Plex server](docs/troubleshooting/unifi-ips-blocking-plex.md): intermittent remote access, five wrong suspects, and a single IPS signature
- [Unraid host could not reach its own DNS container](docs/troubleshooting/unraid-host-access-custom-networks.md): macvlan/ipvlan isolation between the host and containers

## Backup

Monthly encrypted offsite backups with rclone `crypt`, verified with `cryptcheck` before old backups are pruned, with Discord notifications. See [docs/backup.md](docs/backup.md) and [scripts/backup](scripts/backup).

## Roadmap

- [ ] Parity disk for the Unraid array
- [ ] Separate zone for work devices
- [ ] QoS so gaming traffic is prioritised over bulk downloads
- [ ] Home Assistant (energy prices, UniFi/Unraid/AdGuard integrations, notifications)
- [ ] Wazuh at home for log collection and detection rules
- [x] Second access point for better coverage (U7 Lite, ceiling-mounted, own Cat 6A run)
