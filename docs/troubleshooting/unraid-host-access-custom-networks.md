# Unraid host could not reach its own DNS container

**Symptom:** Every device on the network could use AdGuard Home for DNS, except the Unraid server it was running on. Things that depended on name resolution from the host side broke, for example metadata lookups in the media request app and parts of Plex remote access.

**Root cause:** AdGuard runs as a container with its own IP on a custom network (`br0`, macvlan/ipvlan). By design, those drivers isolate the host from its own containers: traffic from the host's IP to a container IP on the same parent interface never arrives.

**Fix:** enable **Settings → Docker → "Host access to custom networks"** in Unraid (Docker has to be stopped to change it). Unraid then creates a shim interface so the host can talk to containers on `br0`.

## Why it is easy to miss

- Every other client on the LAN works, so DNS looks healthy.
- The host's own DNS settings point at an IP that answers `ping` from everywhere else.
- Errors show up in other containers or services, not in AdGuard itself.

## Takeaway

When a container has its own IP on macvlan/ipvlan, **the host is the one client that can't reach it** unless you explicitly allow it. If a service on the same box suddenly can't resolve names, check this first.
