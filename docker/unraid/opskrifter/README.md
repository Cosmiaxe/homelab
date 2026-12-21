# Opskrifter – self-built recipe app

A small recipe collection I built for myself instead of running Mealie or Tandoor: I wanted my own layout, Danish units everywhere, and a portion scaler that actually rescales the amounts.

The UI is in Danish. It runs as a single container on Unraid, reachable on the LAN and over VPN only.

## What it does

- Recipe cards with categories, search, favourites and sorting
- Recipe view with ingredients and numbered steps, a **portion scaler** (`200 g` → `100 g`, `1 1/2 tsk` → `¾ tsk`) and tick-off checkboxes while cooking
- **Import from a link** without AI: the server fetches the page and reads its schema.org recipe data with [`recipe-scrapers`](https://github.com/hhursev/recipe-scrapers)
- **Optional AI import** with the Anthropic API: PDFs, screenshots, photos of handwritten notes, pasted text, and English recipes translated to Danish with cups/°F converted to dl, g and °C
- Optional HTTP Basic login, JSON export at `/api/export`

## Stack

| Part | Choice |
|---|---|
| Backend | Python 3.12, FastAPI, Uvicorn |
| Storage | SQLite (one file, `/data/opskrifter.db`) |
| Frontend | One static HTML file, no build step |
| Import | `recipe-scrapers` (link), Anthropic API (files/text, optional) |
| Image | `python:3.12-slim`, runs as `99:100` (Unraid's nobody:users), healthcheck on `/healthz` |

```
opskrifter/
├── Dockerfile
├── docker-compose.yml
├── .env.example
├── requirements.txt
└── app/
    ├── main.py              # API, import, auth, SQLite
    ├── static/index.html    # the whole UI
    └── seed/                # recipes.json is loaded on first start if present (not committed)
```

## API

| Method | Path | |
|---|---|---|
| GET | `/api/recipes` | All recipes |
| PUT | `/api/recipes/{id}` | Create or replace |
| PATCH | `/api/recipes/{id}` | Update fields (e.g. `{"fav": true}`) |
| DELETE | `/api/recipes/{id}` | Delete |
| POST | `/api/import` | Form fields `url`, `text` or `file` → recipe JSON for the form |
| GET | `/api/config` | `{"ai": true/false}` |
| GET | `/api/export` | Download everything as JSON |
| GET | `/healthz` | Health check (no auth) |

## Deploy on Unraid

1. Copy this folder to `/mnt/user/appdata/opskrifter-src/opskrifter`.
2. Build the image:
   ```bash
   cd /mnt/user/appdata/opskrifter-src/opskrifter
   docker build -t opskrifter:latest .
   ```
3. Create the data folder with the container's owner:
   ```bash
   mkdir -p /mnt/user/appdata/opskrifter && chown 99:100 /mnt/user/appdata/opskrifter
   ```
4. Optional: `cp .env.example .env` and fill in an API key and/or login.
5. Compose Manager → **Add New Stack** → Compose Source: **External folder** → this directory → **Compose Up**.
6. Check: `curl -s http://localhost:8085/healthz` → `{"ok":true}`.

To start with your own recipes, put a `recipes.json` (same format as `app/seed/recipes.example.json`) in `app/seed/` before the first start. It is only loaded into an empty database.

## Security choices

- **Not exposed to the internet.** No port forward and no public proxy host; I use the WireGuard VPN when I'm away. The app has no user management, so anyone who can reach it can edit recipes.
- **The API key never reaches the browser.** It only lives in the container's environment, but anyone on the page could still *spend* it, which is another reason to keep it internal. If I enable it, the key goes in its own Anthropic workspace with a monthly spend limit. For now it runs without AI; link import covers almost everything.
- **Link import fetches URLs from the server.** On an exposed instance that would let outsiders make the server request internal addresses (SSRF). Fine on the LAN, but put a login in front before ever exposing it.
- Values from imports and the database are escaped before they are rendered; only `https://` links are made clickable.

## Backup

The whole collection is `/mnt/user/appdata/opskrifter/opskrifter.db`, which is covered by the monthly appdata backup and offsite upload. `/api/export` gives a JSON copy.
