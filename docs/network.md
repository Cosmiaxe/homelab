# Network

## Hardware

| Device | Role |
|---|---|
| UniFi Cloud Gateway Max | Router, zone-based firewall, IPS/IDS, DHCP |
| UniFi USW-Lite-8-PoE | Core switch, powers the access point |
| UniFi U7 Pro | Wi-Fi access point |

Switch ports: uplink to the gateway, PoE to the AP, and wired connections for the servers.

## Networks

| Network | VLAN | Subnet | What lives here |
|---|---|---|---|
| Internal | 1 | 10.0.0.0/24 | Network management and trusted devices |
| DMZ | 10 | 10.0.10.0/24 | Servers and everything reachable from outside |
| IoT | 20 | 10.0.20.0/24 | TV, smart lights, smart plugs |
| Guest | 30 | 10.0.30.0/24 | Visitors, behind a guest portal |
| Clients | 40 | 10.0.40.0/24 | Phones, tablets, personal laptops |

### Wireless

| SSID | Network | Bands |
|---|---|---|
| Main | Internal / Clients | 2.4 + 5 GHz |
| IoT | IoT | 2.4 GHz only (most IoT devices don't support 5 GHz) |
| Guest | Guest | Guest portal with password |

Tuning that fixed coverage issues in an old apartment with thick walls: 6 GHz off, minimum RSSI at -75 dBm, band steering off.

## Zone-based firewall

The gateway uses zones rather than per-VLAN rule lists. The default is to block, and everything else is an explicit policy.

| From \ To | Internal | DMZ | IoT | Guest | Clients | Internet |
|---|---|---|---|---|---|---|
| **Internal** | – | Allow | Allow | Block | Allow | Allow |
| **DMZ** | Block | – | Block | Block | Block | Allow |
| **IoT** | Block | Block¹ | – | Block | Block | Allow |
| **Guest** | Block | Block | Block | – | Block | Allow |
| **Clients** | Block | Allow² | Block | Block | – | Allow |

¹ Exception: the TV may reach Plex on its media port.
² Limited to the services clients actually use.

<!-- TODO Emil: check the matrix against your actual policies in UniFi before publishing -->

### Custom policies

- **Gateway basics:** a port group for DHCP (67), NTP (123) and mDNS (5353) so every zone can still use the gateway's basic services.
- **DNS enforcement:** DNS (53) and DNS-over-TLS (853) are only allowed towards my own AdGuard servers. Everything else on those ports is blocked, so devices with hardcoded DNS cannot bypass filtering.
- **Inbound HTTPS:** the WAN forward for 443 only accepts Cloudflare's IP ranges.

## Threat management

- IPS/IDS in **notify and block** mode on all networks
- Honeypot on the server network
- Region blocking
- Content filtering (basic + ad block) on IoT and Guest
- Syslog retained on the gateway

When a signature blocks legitimate traffic, I suppress **that specific signature** instead of whitelisting the host. See [the Plex write-up](troubleshooting/unifi-ips-blocking-plex.md).

## DNS

```mermaid
flowchart LR
    c[Clients / IoT / Guest] -->|53| a1[AdGuard Home #1<br/>Unraid]
    c -->|53| a2[AdGuard Home #2<br/>Raspberry Pi]
    a1 --> up[Upstream DNS]
    a2 --> up
    c -. blocked: other DNS servers .-x x[Hardcoded DNS<br/>8.8.8.8 etc.]
```

- Two AdGuard Home instances on different hardware. If the Unraid server goes down, DNS keeps working.
- Both run as containers with their own IP on the server network.
- Local DNS rewrites for internal services.
