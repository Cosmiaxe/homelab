"""Mine opskrifter – lille selvhostet opskriftsside.

FastAPI + SQLite. Server index.html og et JSON-API.
Link-import med recipe-scrapers (uden AI). Valgfri AI-import (PDF, billeder,
tekst, omregning til danske mål) med Anthropic API, når ANTHROPIC_API_KEY er sat.
"""
from __future__ import annotations

import base64
import json
import os
import re
import secrets
import sqlite3
import threading
import time
from pathlib import Path
from urllib.parse import urlparse

import httpx
from fastapi import FastAPI, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse, JSONResponse, Response

BASE = Path(__file__).parent
DATA_DIR = Path(os.getenv("DATA_DIR", "/data"))
DB_PATH = DATA_DIR / "opskrifter.db"
SEED = BASE / "seed" / "recipes.json"

API_KEY = os.getenv("ANTHROPIC_API_KEY", "").strip()
AI_MODEL = os.getenv("ANTHROPIC_MODEL", "claude-sonnet-5-5")
AUTH_USER = os.getenv("AUTH_USER", "")
AUTH_PASS = os.getenv("AUTH_PASS", "")
MAX_UPLOAD = int(os.getenv("MAX_UPLOAD_MB", "20")) * 1024 * 1024

app = FastAPI(title="Mine opskrifter", docs_url=None, redoc_url=None)
_lock = threading.Lock()


# ---------- database ----------
def db() -> sqlite3.Connection:
    con = sqlite3.connect(DB_PATH)
    con.row_factory = sqlite3.Row
    return con


def init_db() -> None:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    with _lock, db() as con:
        con.execute("PRAGMA journal_mode=WAL")
        con.execute("CREATE TABLE IF NOT EXISTS recipes (id TEXT PRIMARY KEY, data TEXT NOT NULL, updated REAL NOT NULL)")
        n = con.execute("SELECT COUNT(*) FROM recipes").fetchone()[0]
        if n == 0 and SEED.exists():
            for r in json.loads(SEED.read_text(encoding="utf-8")):
                rid = r.pop("id")
                con.execute("INSERT INTO recipes VALUES (?,?,?)", (rid, json.dumps(r, ensure_ascii=False), time.time()))


init_db()


# ---------- valgfrit login (HTTP Basic) ----------
@app.middleware("http")
async def basic_auth(request: Request, call_next):
    if AUTH_USER and AUTH_PASS and request.url.path != "/healthz":
        h = request.headers.get("authorization", "")
        ok = False
        if h.startswith("Basic "):
            try:
                u, _, p = base64.b64decode(h[6:]).decode().partition(":")
                ok = secrets.compare_digest(u, AUTH_USER) and secrets.compare_digest(p, AUTH_PASS)
            except Exception:
                ok = False
        if not ok:
            return Response(status_code=401, headers={"WWW-Authenticate": 'Basic realm="Opskrifter"'})
    return await call_next(request)


# ---------- sider ----------
@app.get("/")
def index():
    return FileResponse(BASE / "static" / "index.html", headers={"Cache-Control": "no-cache"})


@app.get("/healthz")
def healthz():
    return {"ok": True}


@app.get("/api/config")
def config():
    return {"ai": bool(API_KEY)}


# ---------- opskrifter ----------
ALLOWED = {"title", "url", "site", "category", "note", "fav", "added", "servings", "prep", "cook", "total",
           "timeNote", "ingredients", "steps"}


def clean(d: dict) -> dict:
    out = {k: v for k, v in d.items() if k in ALLOWED}
    out["title"] = str(out.get("title") or "").strip()[:200]
    if not out["title"]:
        raise HTTPException(400, "Opskriften mangler et navn")
    for g in ("ingredients", "steps"):
        groups = out.get(g) or []
        out[g] = [{"group": str(x.get("group") or "")[:120], "items": [str(i)[:500] for i in (x.get("items") or []) if str(i).strip()]}
                  for x in groups if isinstance(x, dict)]
        out[g] = [x for x in out[g] if x["items"]]
    return out


@app.get("/api/recipes")
def list_recipes():
    with db() as con:
        rows = con.execute("SELECT id, data FROM recipes").fetchall()
    return [{**json.loads(r["data"]), "id": r["id"]} for r in rows]


@app.put("/api/recipes/{rid}")
async def put_recipe(rid: str, request: Request):
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", rid):
        raise HTTPException(400, "Ugyldigt id")
    data = clean(await request.json())
    with _lock, db() as con:
        con.execute("INSERT INTO recipes VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data, updated=excluded.updated",
                    (rid, json.dumps(data, ensure_ascii=False), time.time()))
    return {**data, "id": rid}


@app.patch("/api/recipes/{rid}")
async def patch_recipe(rid: str, request: Request):
    patch = await request.json()
    with _lock, db() as con:
        row = con.execute("SELECT data FROM recipes WHERE id=?", (rid,)).fetchone()
        if not row:
            raise HTTPException(404, "Findes ikke")
        data = clean({**json.loads(row["data"]), **patch})
        con.execute("UPDATE recipes SET data=?, updated=? WHERE id=?", (json.dumps(data, ensure_ascii=False), time.time(), rid))
    return {**data, "id": rid}


@app.delete("/api/recipes/{rid}")
def delete_recipe(rid: str):
    with _lock, db() as con:
        con.execute("DELETE FROM recipes WHERE id=?", (rid,))
    return {"ok": True}


@app.get("/api/export")
def export():
    return JSONResponse(list_recipes(), headers={"Content-Disposition": 'attachment; filename="opskrifter.json"'})


# ---------- import ----------
UA = {"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131 Safari/537.36",
      "Accept-Language": "da,en;q=0.8"}


def _try(f, default=None):
    try:
        v = f()
        return v if v not in ("", None, []) else default
    except Exception:
        return default


def _num(s):
    m = re.search(r"\d+", str(s or ""))
    return int(m.group()) if m else None


def scrape_url(url: str) -> tuple[dict | None, str]:
    """Hent siden og læs opskriftsdata (schema.org). Returnerer (opskrift, sidetekst)."""
    from recipe_scrapers import scrape_html

    try:
        r = httpx.get(url, headers=UA, follow_redirects=True, timeout=20)
        r.raise_for_status()
    except Exception as e:
        raise HTTPException(400, f"Kunne ikke hente siden: {e}")
    html = r.text
    page_text = re.sub(r"\s+", " ", re.sub(r"<(script|style)[^>]*>.*?</\1>|<[^>]+>", " ", html, flags=re.S | re.I))[:40000]
    try:
        s = scrape_html(html, org_url=str(r.url), supported_only=False)
    except Exception:
        return None, page_text
    groups = _try(lambda: [{"group": g.purpose or "", "items": list(g.ingredients)} for g in s.ingredient_groups()])
    if not groups:
        ing = _try(s.ingredients, [])
        groups = [{"group": "", "items": ing}] if ing else []
    steps = _try(s.instructions_list, [])
    rec = {
        "title": _try(s.title, ""),
        "servings": _num(_try(s.yields)),
        "prep": _try(s.prep_time),
        "cook": _try(s.cook_time),
        "total": _try(s.total_time),
        "ingredients": groups,
        "steps": [{"group": "", "items": steps}] if steps else [],
        "language": _try(s.language, ""),
    }
    if not rec["title"] or not (groups or steps):
        return None, page_text
    return rec, page_text


def ai_recipe(*, text: str = "", files: list[tuple[str, bytes]] = (), categories: list[str] = (), prefilled: dict | None = None) -> dict:
    import anthropic

    if not API_KEY:
        raise HTTPException(400, "AI er ikke slået til (ANTHROPIC_API_KEY mangler)")
    content = []
    for mime, data in files:
        b64 = base64.standard_b64encode(data).decode()
        if mime == "application/pdf":
            content.append({"type": "document", "source": {"type": "base64", "media_type": mime, "data": b64}})
        else:
            content.append({"type": "image", "source": {"type": "base64", "media_type": mime, "data": b64}})
    src = ""
    if prefilled:
        src += "Opskrift læst fra en hjemmeside (JSON):\n" + json.dumps(prefilled, ensure_ascii=False) + "\n\n"
    if text:
        src += 'Tekst fra opskriften (kan indeholde menuer og reklamer – ignorér dem):\n"""\n' + text[:40000] + '\n"""\n\n'
    cats = ", ".join(categories) or "Aftensmad, Bagværk & dessert, Pizza, Tilbehør & saucer"
    content.append({"type": "text", "text": src + f"""Lav opskriften om til dansk og returnér KUN gyldig JSON:
{{"title":"kort dansk navn","category":"en af: {cats} – eller en ny kort kategori hvis ingen passer","servings":tal|null,"prep":minutter|null,"cook":minutter|null,"total":minutter|null,"timeNote":"fx marineringstid, ellers tom","ingredients":[{{"group":"underoverskrift eller tom","items":["mængde enhed ingrediens"]}}],"steps":[{{"group":"underoverskrift eller tom","items":["trin"]}}]}}

Regler:
- Alt på dansk. Ingredienser: tallet først, danske mål (g, kg, dl, l, spsk, tsk, stk., fed, cm). Omregn cups, ounces, pounds, sticks, inches og °F. Bagværk (mel, sukker, smør, chokolade) i gram, væsker i dl. Decimalkomma, fx 1,5 dl.
- Medtag alle ingredienser og alle trin. Hvert trin kort og klart, med alle temperaturer i °C, tider og mængder.
- Håndskrift: læs så præcist som muligt; spring overstreget tekst over.
- Ingen tekst uden for JSON."""})
    client = anthropic.Anthropic(api_key=API_KEY)
    try:
        msg = client.messages.create(model=AI_MODEL, max_tokens=4000, messages=[{"role": "user", "content": content}])
    except Exception as e:
        raise HTTPException(502, f"AI-fejl: {e}")
    raw = "".join(b.text for b in msg.content if getattr(b, "type", "") == "text")
    m = re.search(r"\{.*\}", raw, re.S)
    if not m:
        raise HTTPException(502, "AI returnerede ikke en opskrift")
    return json.loads(m.group())


def looks_danish(rec: dict) -> bool:
    lang = (rec.get("language") or "").lower()
    if lang.startswith("da"):
        return True
    if lang.startswith("en"):
        return False
    words = " ".join(i for g in rec.get("ingredients", []) for i in g["items"]).lower()
    return bool(re.search(r"\b(spsk|tsk|dl|æg|smør|løg|hvidløg|salt og peber)\b", words)) and not re.search(r"\b(cups?|tablespoons?|teaspoons?|oz)\b", words)


@app.post("/api/import")
async def import_recipe(url: str = Form(""), text: str = Form(""), categories: str = Form(""),
                        file: UploadFile | None = File(None)):
    cats = [c for c in categories.split("|") if c]
    url = url.strip()
    if url and not re.match(r"^https?://", url):
        url = "https://" + url
    files = []
    if file is not None and file.filename:
        data = await file.read()
        if len(data) > MAX_UPLOAD:
            raise HTTPException(413, "Filen er for stor")
        mime = file.content_type or ""
        if mime == "application/pdf" or file.filename.lower().endswith(".pdf"):
            files.append(("application/pdf", data))
        elif mime in ("image/jpeg", "image/png", "image/webp", "image/gif"):
            files.append((mime, data))
        else:
            text = (data.decode("utf-8", "ignore") + "\n" + text).strip()

    out: dict = {}
    if url and not files and not text:
        rec, page_text = scrape_url(url)
        if rec and (looks_danish(rec) or not API_KEY):
            out = rec
        elif API_KEY:
            out = ai_recipe(text="" if rec else page_text, prefilled=rec, categories=cats)
        else:
            raise HTTPException(422, "Fandt ingen opskriftsdata på siden. Gem den som PDF og brug AI-import, eller udfyld i hånden.")
    elif files or text:
        out = ai_recipe(text=text, files=files, categories=cats)
    else:
        raise HTTPException(400, "Angiv et link, en fil eller tekst")

    if url:
        out["url"] = url
        out["site"] = urlparse(url).netloc.removeprefix("www.")
    out.pop("language", None)
    return out
