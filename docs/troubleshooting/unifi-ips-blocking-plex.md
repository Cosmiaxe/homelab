# UniFi IPS was blocking my own Plex server

**Symptom:** Plex remote access worked only some of the time. On the local network everything was fine. From outside, the app would load the library and then show "No content", throw a playback error, or buffer forever.

**Root cause:** the gateway's IPS flagged Plex's normal HTTP 403 responses as an attack and blocked them.

**Fix:** suppress that one signature. The server was not excluded from IPS.

---

## Ruling things out

I changed one thing at a time and tested from outside after each change.

| Suspect | Test | Result |
|---|---|---|
| DNS (AdGuard Home) | Disabled AdGuard | Worked briefly, then failed again → not the cause |
| MAC/IP conflict | UniFi showed the same MAC on two IPs (expected with ipvlan: containers share the host's MAC). Checked the ARP table and lookups | Clean → not the cause |
| Cable / switch | Plugged the server directly into the gateway | Same failure |
| Mobile carrier | Tested on two different carriers (4G and 5G) at the same time | Both failed → not the carrier |
| ISP NAT / session limits | Paused the download client to lower the number of sessions | No change |

Two things stood out:

- **Other remote access kept working** (the Unraid and UniFi remote consoles) while only Plex failed. So the internet connection was fine, and something was specific to Plex's traffic.
- **The failures came and went.** That pointed towards something actively blocking traffic, not something broken.

## Finding it

The answer was in the gateway's threat management log. The IPS was blocking traffic **from** the Plex server on port 32400, matching:

```
GPL WEB_SERVER 403 Forbidden   (signature ID 2101201)
```

Plex sends ordinary 403 responses as part of normal operation. The signature is meant to catch web servers leaking "forbidden" responses during probing, so with IPS in *notify and block* mode those responses were dropped and the session broke.

## Fix

In UniFi → Threat Management I added a **suppression for signature 2101201** instead of:

- turning IPS off, or
- excluding the server's IP from inspection.

Every other signature still applies to the server.

## What I took away

1. **"Works sometimes" usually means something is actively blocking**, not that something is broken. Look at security tooling early.
2. **Check whether other services on the same host work.** It narrows the problem from "the network" to "this traffic".
3. **Make the exception as narrow as possible.** One signature, not one host, and definitely not turning the IPS off.
