# Network

## Hardware

| Device | Role |
|---|---|
| UniFi Cloud Gateway Max | Router, zone-based firewall, IPS/IDS, DHCP |
| UniFi USW-Lite-8-PoE | Core switch, powers the access point |
| UniFi U7 Pro | Wi-Fi access point (living room) |
| UniFi U7 Lite | Second access point, ceiling-mounted, PoE |

Switch ports: uplink to the gateway, PoE to the access points, and wired connections for the servers.

### Second access point

The original AP couldn't cover the whole apartment through old, thick walls. I ran a new **Cat 6A** cable through two walls, terminated both ends myself, and ceiling-mounted a **U7 Lite** powered over PoE.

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

The gateway uses zones rather than per-VLAN rule lists. Each zone pair has a default action, and custom policies add narrow exceptions on top.

| Zone | Networks |
|---|---|
| Internal | Management / trusted devices |
| DMZ | Servers |
| Clients | Phones, tablets, laptops |
| IoT | TV, smart home |
| Hotspot | Guest Wi-Fi |
| VPN | WireGuard remote access |
| External | Internet |
| Gateway | The gateway itself |

### Zone matrix

**Allow** = may open new connections · **Return** = only replies to connections started from the other side · **Block** = nothing

| From \ To | Internal | External | Gateway | VPN | Hotspot | DMZ | Clients | IoT |
|---|---|---|---|---|---|---|---|---|
| **Internal** | Allow | Allow | Allow | Allow | Block | Allow | Allow | Allow |
| **VPN** | Allow | Allow | Allow | Allow | Block | Allow | Allow | Allow |
| **Clients** | Return | Allow¹ | Block² | Return | Block | Allow | Block³ | Allow |
| **IoT** | Block | Allow¹ | Block² | Block | Block | Block⁴ | Return | Block³ |
| **DMZ** | Return | Allow | Block | Return | Block | Block | Return | Block |
| **Hotspot** | Block | Allow | Portal only | Block | Block | Block | Block | Block |
| **External** | Return | Return | Return | Return | Return | Return⁵ | Return | Return |

¹ Except DNS to anything other than my own resolvers (see below).
² Except the "GW basics" port group: DHCP, NTP and mDNS.
³ Devices in the same zone cannot talk to each other (client isolation).
⁴ Except two explicit holes: DNS to the two AdGuard servers, and the TV to Plex.
⁵ Except the published services: HTTPS from Cloudflare's IP ranges only, and Plex.

What this gives:

- **The DMZ can never start a connection** into Internal, Clients or the VPN. If a server is compromised, it can't reach my devices. It can't reach the gateway's own services either.
- **IoT is locked down.** It can reach the internet and exactly two internal services. Everything else, including other IoT devices, is blocked.
- **Clients are isolated from each other**, but can use the servers in the DMZ and control IoT devices (casting, smart home apps).
- **Guests only get internet**, after the guest portal.
- **Internal and VPN are the trusted zones.** Remote access over WireGuard is treated the same as being at home.

### Custom policies

| Policy | Zones | What it does |
|---|---|---|
| Block DNS bypass | Internal, Clients, IoT → External | Blocks DNS (53) and DNS-over-TLS (853) to anything on the internet, so devices with hardcoded DNS can't skip filtering |
| Allow GW basics | Clients, IoT → Gateway | DHCP (67), NTP (123), mDNS (5353) |
| Allow DNS to AdGuard | IoT → DMZ | DNS only, to the two AdGuard servers |
| Allow TV to Plex | IoT → DMZ | One device (matched by MAC), one port, one server |
| Published HTTPS | External → DMZ | Only from Cloudflare's IP ranges |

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
- The primary runs on Unraid with its own IP on the server network (`br0`). The secondary runs on the Raspberry Pi with published ports on the Pi's IP.
- Local DNS rewrites for internal services.
