#!/usr/bin/env python3
"""enrich.py - Enriquecimento dos dados do D1 (Imperatriz-MA).

Preenche phone/website/email/instagram/facebook/whatsapp em ImportedPlace.
Stages:

  schema  - ALTER TABLE das colunas de contato + cache GooglePlaceDetail
  osm     - Overpass API (1 query) - tags de contato do OSM
  google  - Google Places (pago) - phone/website/horarios; so consulta o que
            falta, e nunca re-consulta antes de GOOGLE_REFRESH_DAYS
  search  - DuckDuckGo HTML (1 query/local) - fallback: acha site/redes
  crawl   - 1 HTTP por site - extrai redes sociais/telefone/email/wa.me
  deep    - DuckDuckGo (1 query/local) - instagram p/ quem ainda nao tem social
  wa      - deriva https://wa.me/55DDDNUM de telefones BR moveis (sem HTTP)
  report  - cobertura por campo

GOOGLE_PLACES_API_KEY habilita o stage `google`; sem a chave ele e ignorado.

Uso: ./venv/bin/python enrich.py [schema|osm|google|search|crawl|deep|wa|report|all]
Estado/retomada em .enrich_state.json (nao reinicia o que ja foi feito).
"""
import json
import os
import re
import sys
import time
import random
import unicodedata
from urllib.parse import urlparse, parse_qs, unquote

import requests
from dotenv import load_dotenv

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
load_dotenv(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".env"))

from cloudflare_d1 import CloudflareD1Store  # noqa: E402

BASE = os.path.dirname(os.path.abspath(__file__))
STATE_PATH = os.path.join(BASE, ".enrich_state.json")
UA = ("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/124.0 Safari/537.36")

NEW_COLS = ["email", "instagram", "facebook", "whatsapp", "social", "enrichedAt",
            "googleEnrichedAt", "googleLookupStatus"]

# Cache de Place Details. Criada pelo proprio scraper (idempotente) para nao
# depender de migration aplicada no D1 antes da primeira execucao.
# sourceRefs fica em ImportedPlace; aqui guardamos o retorno cru do Google.
GOOGLE_DETAIL_DDL = '''CREATE TABLE IF NOT EXISTS "GooglePlaceDetail" (
  "placeId" TEXT PRIMARY KEY,
  "name" TEXT,
  "formattedAddress" TEXT,
  "formattedPhoneNumber" TEXT,
  "internationalPhoneNumber" TEXT,
  "website" TEXT,
  "googleMapsUri" TEXT,
  "rating" REAL,
  "userRatingsTotal" INTEGER,
  "primaryType" TEXT,
  "businessStatus" TEXT,
  "openingHours" TEXT,
  "weekdayText" TEXT,
  "priceLevel" INTEGER,
  "lat" REAL,
  "lng" REAL,
  "types" TEXT,
  "googleResponse" TEXT,
  "enrichedAt" TEXT,
  "updatedAt" TEXT
)'''
GOOGLE_DETAIL_COLS = {
    "googleMapsUri": "TEXT", "primaryType": "TEXT", "businessStatus": "TEXT",
    "enrichedAt": "TEXT",
}
# dominios que NAO sao site oficial; e dominios que SAO rede social
BAD_DOMAINS = ("ifood", "rappi", "tripadvisor", "google", "whatsapp", "olx",
               "imovelweb", "mundoimoveis", "zapimoveis", "yelp", "foursquare",
               "wikipedia", "mercadolivre", "amazon", "guia", "telelistas",
               "g1.globo", "youtube", "twitter", "x.com", "tiktok",
               "linkedin", "pinterest", "instagram", "facebook",
               "bing.com", "duckduckgo", "yahoo", "bingo")
SOCIAL_DOMAINS = ("instagram.com", "facebook.com", "tiktok.com", "youtube.com",
                  "twitter.com", "x.com", "linkedin.com")

GOOGLE_API = "https://places.googleapis.com/v1"
GOOGLE_KEY = (os.environ.get("GOOGLE_PLACES_API_KEY") or "").strip()

# Cada requisicao cobra por Field Mask; pedir menos campos e o que mantem o
# custo baixo. bigOnly mapeia para colunas de ImportedPlace.
GOOGLE_DETAIL_FIELDS = [
    "id", "displayName", "formattedAddress", "location", "nationalPhoneNumber",
    "internationalPhoneNumber", "websiteUri", "googleMapsUri", "primaryType",
    "businessStatus", "currentOpeningHours.weekdayDescriptions", "rating",
    "userRatingCount", "priceLevel", "types",
]
GOOGLE_MAX_MATCH_M = 60.0     # acima disso e outro lugar da esquina
GOOGLE_LOOKUP_RADIUS_M = 100
GOOGLE_MAX_ATTEMPTS = 3
GOOGLE_REFRESH_DAYS = 30      # re-consulta cacheado so depois disso
GOOGLE_SLEEP = 0.25           # 4 req/s, folgado dentro da cota

store = CloudflareD1Store.from_env()


# ----------------------------------------------------------------- utilidades
def norm_name(s: str) -> str:
    s = unicodedata.normalize("NFKD", s or "").encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]", "", s.lower())


def host_of(url: str) -> str:
    try:
        h = urlparse(url).netloc.lower()
        return h[4:] if h.startswith("www.") else h
    except ValueError:
        return ""


def dist_m(lat1, lng1, lat2, lng2) -> float:
    from math import radians, sin, cos, sqrt, atan2
    R = 6371000.0
    p1, p2 = radians(lat1), radians(lat2)
    dp, dl = radians(lat2 - lat1), radians(lng2 - lng1)
    a = sin(dp / 2) ** 2 + cos(p1) * cos(p2) * sin(dl / 2) ** 2
    return 2 * R * atan2(sqrt(a), sqrt(1 - a))


def load_state() -> dict:
    try:
        with open(STATE_PATH, encoding="utf-8") as f:
            return json.load(f)
    except (FileNotFoundError, json.JSONDecodeError):
        return {}


def save_state(st: dict):
    tmp = STATE_PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(st, f)
    os.replace(tmp, STATE_PATH)


def fetch_rows(cols: str) -> list:
    return store.client.query(f'SELECT {cols} FROM "ImportedPlace"')[0]["results"]


def upd(col: str, value, row_id: str):
    """UPDATE so preenche campo vazio (idempotente, nunca sobrescreve)."""
    if value in (None, ""):
        return
    store.client.query(
        f'UPDATE "ImportedPlace" SET "{col}" = ?, "updatedAt" = ? '
        f'WHERE "id" = ? AND ("{col}" IS NULL OR "{col}" = \'\')',
        [value, _now(), row_id],
    )


def _now() -> str:
    from datetime import datetime, timezone
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def coverage() -> dict:
    out = {}
    total = store.client.scalar('SELECT COUNT(*) FROM "ImportedPlace"') or 0
    out["total"] = total
    for c in ["phone", "website", "email", "instagram", "facebook", "whatsapp"]:
        try:
            n = store.client.scalar(
                f'SELECT COUNT(*) FROM "ImportedPlace" WHERE coalesce("{c}", \'\') <> \'\'')
        except Exception:
            n = -1
        out[c] = n
    return out


# ------------------------------------------------------------------- stages
def stage_schema():
    cols = {c["name"] for c in store.client.query('PRAGMA table_info("ImportedPlace")')[0]["results"]}
    for c in NEW_COLS:
        if c in cols:
            print(f"  coluna {c}: ja existe")
        else:
            store.client.query(f'ALTER TABLE "ImportedPlace" ADD COLUMN "{c}" TEXT')
            print(f"  coluna {c}: criada")
    store.client.query(GOOGLE_DETAIL_DDL)
    print("  GooglePlaceDetail: pronta")
    print("schema OK")


def stage_osm():
    with open(os.path.join(BASE, ".bounds_cache.json"), encoding="utf-8") as f:
        b = json.load(f)["imperatriz-MA"]
    bbox = f'{b["min_lat"]},{b["min_lng"]},{b["max_lat"]},{b["max_lng"]}'
    q = f'''[out:json][timeout:60];
(
  nwr["phone"]({bbox}); nwr["contact:phone"]({bbox}); nwr["contact:mobile"]({bbox});
  nwr["website"]({bbox}); nwr["contact:instagram"]({bbox}); nwr["contact:facebook"]({bbox});
  nwr["contact:whatsapp"]({bbox}); nwr["contact:email"]({bbox});
);
out center tags;'''
    print(f"Overpass bbox={bbox} ...")
    endpoints = ("https://overpass.openstreetmap.fr/api/interpreter",
                 "https://overpass-api.de/api/interpreter",
                 "https://overpass.kumi.systems/api/interpreter")
    elems = None
    for attempt in range(3):
        for url in endpoints:
            try:
                r = requests.post(url, data={"data": q}, timeout=90,
                                  headers={"User-Agent": UA})
                if r.status_code != 200:
                    raise requests.HTTPError(f"HTTP {r.status_code}", response=r)
                elems = r.json().get("elements", [])
                print(f"  {url} -> {len(elems)} elementos")
                break
            except (requests.RequestException, ValueError) as exc:
                print(f"  {url} falhou ({exc}); proximo endpoint")
                time.sleep(10)
        if elems is not None:
            break
        print(f"  rodada {attempt + 1} sem sucesso; nova tentativa em 30s")
        time.sleep(30)
    if elems is None:
        print("todos os endpoints Overpass falharam")
        return

    rows = fetch_rows('"id","name","lat","lng"')
    by_name = {}
    for row in rows:
        by_name.setdefault(norm_name(row["name"]), []).append(row)

    pairs, filled = {}, 0
    for el in elems:
        tags = el.get("tags") or {}
        name = tags.get("name")
        if not name:
            continue
        geo = el.get("center") or el
        lat, lng = geo.get("lat"), geo.get("lon")
        if lat is None:
            continue
        cands = by_name.get(norm_name(name), [])
        best, bd = None, 200.0
        for c in cands:
            d = dist_m(lat, lng, c["lat"], c["lng"])
            if d < bd:
                best, bd = c, d
        if not best:
            continue
        fields = pairs.setdefault(best["id"], {})
        for src, dst in (("phone", "phone"), ("contact:phone", "phone"),
                         ("contact:mobile", "phone"), ("website", "website"),
                         ("contact:instagram", "instagram"),
                         ("contact:facebook", "facebook"),
                         ("contact:whatsapp", "whatsapp"),
                         ("contact:email", "email")):
            v = tags.get(src)
            if v and not fields.get(dst):
                if dst in ("instagram", "facebook") and not v.startswith("http"):
                    v = f"https://www.{dst}/{v.strip('/')}/"
                if dst == "whatsapp" and v.isdigit():
                    v = f"https://wa.me/{v}"
                fields[dst] = v
    for row_id, fields in pairs.items():
        for col, val in fields.items():
            upd(col, val, row_id)
            filled += 1
    st = load_state()
    st["osm_elems"] = len(elems)
    save_state(st)
    print(f"osm OK: {len(pairs)} locais atualizados, {filled} campos preenchidos")


# ----------------------------------------------------- DuckDuckGo (gratis)
def dom_in(host: str, doms) -> bool:
    return any(host == d or host.endswith("." + d) for d in doms)


def ddg_links(query: str):
    """1 consulta DuckDuckGo -> lista de links. (links, erro|None)."""
    headers = {"User-Agent": UA, "Accept-Language": "pt-BR,pt;q=0.9"}
    html = ""
    try:
        r = requests.get("https://html.duckduckgo.com/html/",
                         params={"q": query}, headers=headers, timeout=20)
        html = r.text
        links = re.findall(r'class="result__a"[^>]*href="([^"]+)"', html)
        links += re.findall(r'href="([^"]+)"[^>]*class="result__a"', html)
        if not links:
            r = requests.post("https://lite.duckduckgo.com/lite/",
                              data={"q": query}, headers=headers, timeout=20)
            html = r.text
            links = re.findall(r'<a[^>]+rel="nofollow"[^>]+href="(https?://[^"]+)"', html)
            links += re.findall(r'<a[^>]+href="(https?://[^"]+)"[^>]+rel="nofollow"', html)
    except requests.RequestException as exc:
        return [], f"http:{exc}"
    out = []
    for l in links:
        l = l.replace("&amp;", "&")
        if "duckduckgo.com/l/" in l:
            u = parse_qs(urlparse(l).query).get("uddg")
            l = u[0] if u else ""
        if l.startswith("http"):
            out.append(l)
    if not out:
        low = html.lower()
        if "anomaly" in low or "unusual traffic" in low or "verification" in low:
            return [], "anomaly"
        return [], "empty"
    return out, None


def web_search(query: str):
    """1 consulta web gratis -> links. Motor principal: Bing RSS; fallback DDG."""
    h = {"User-Agent": UA, "Accept-Language": "pt-BR,pt;q=0.9"}
    try:
        r = requests.get("https://www.bing.com/search",
                         params={"q": query, "format": "rss", "count": 10},
                         headers=h, timeout=20)
        if r.status_code == 200:
            links = [l.replace("&amp;", "&")
                     for l in re.findall(r"<link>(https?://[^<]+)</link>", r.text)
                     if "bing.com" not in l]
            return links, None  # [] = sem resultados (valido)
        err = f"bing HTTP {r.status_code}"
    except requests.RequestException as exc:
        err = f"bing:{exc}"
    links, derr = ddg_links(query)  # fallback DuckDuckGo (pode estar bloqueado)
    if links:
        return links, None
    return [], err if derr in (None, "empty") else f"{err}; ddg:{derr}"


def ddg_with_retry(query: str, miss: set, row_id: str):
    """Ate 3 tentativas com backoff (so para bloqueio/erro); 'empty' e valido."""
    for attempt in range(3):
        links, err = web_search(query)
        if err in (None, "empty"):
            return links, None
        wait = 30 * (attempt + 1) + random.uniform(0, 10)
        print(f"    busca {err}; backoff {wait:.0f}s")
        time.sleep(wait)
    miss.add(row_id)
    return [], "giveup"


# ------------------------------------------------------------------ search
def stage_search(deep: bool = False):
    st = load_state()
    key = "deep_miss" if deep else "search_miss"
    miss = set(st.get(key, []))
    if deep:
        rows = fetch_rows('"id","name","instagram","facebook"')
        todo = [r for r in rows if not (r["instagram"] or r["facebook"])
                and r["id"] not in miss]
        label = "deep(instagram)"
    else:
        rows = fetch_rows('"id","name","website"')
        todo = [r for r in rows if not r["website"] and r["id"] not in miss]
        label = "search(site)"
    print(f"{label}: {len(todo)} locais na fila")
    hits = 0
    for i, row in enumerate(todo, 1):
        name = row["name"]
        if deep:
            query = f'site:instagram.com "{name}" Imperatriz'
        else:
            query = f'"{name}" Imperatriz MA'
        links, err = ddg_with_retry(query, miss, row["id"])
        if err == "giveup":
            continue
        website = social = None
        for l in links:
            h = host_of(l)
            if dom_in(h, SOCIAL_DOMAINS):
                social = social or l
            elif not any(b in h for b in BAD_DOMAINS):
                website = website or l
            if website and social:
                break
        if not deep:
            if website:
                upd("website", website, row["id"])
                hits += 1
        if social:
            h = host_of(social)
            col = ("instagram" if "instagram" in h else
                   "facebook" if "facebook" in h else
                   "youtube" if "youtube" in h else
                   "tiktok" if "tiktok" in h else "instagram")
            upd(col if col in ("instagram", "facebook") else "social",
                social, row["id"])
            hits += 1
        if i % 25 == 0:
            print(f"  {i}/{len(todo)} (hits={hits}, miss={len(miss)})")
            st[key] = sorted(miss)
            save_state(st)
        time.sleep(1.5 + random.uniform(0, 0.7))
    st[key] = sorted(miss)
    save_state(st)
    print(f"{label} OK: {hits} campos preenchidos, {len(miss)} pulados")


# ------------------------------------------------------------------- crawl
IG_SKIP = {"p", "reels", "stories", "explore", "accounts"}
FB_SKIP = {"people", "photo", "photos", "posts", "videos", "watch", "login",
           "share", "groups", "pages"}


def crawl_site(url: str) -> dict:
    """1 GET na homepage -> dict de campos novos (regex, sem bs4)."""
    r = requests.get(url, headers={"User-Agent": UA}, timeout=12,
                     allow_redirects=True)
    html = r.text[:600_000]
    found = {}
    m = re.search(r'https?://(?:www\.)?instagram\.com/([A-Za-z0-9_.]+)/?', html)
    if m and m.group(1).lower() not in IG_SKIP:
        found["instagram"] = f"https://www.instagram.com/{m.group(1)}/"
    m = re.search(r'https?://(?:www\.|m\.|web\.)?facebook\.com/([A-Za-z0-9_.\-]+)/?', html)
    if m and m.group(1).lower() not in FB_SKIP:
        found["facebook"] = f"https://www.facebook.com/{m.group(1)}/"
    m = re.search(r'(?:wa\.me|api\.whatsapp\.com/send\?phone=|whatsapp://send\?phone=)(\d{10,15})', html)
    if m:
        found["whatsapp"] = f"https://wa.me/{m.group(1)}"
    m = re.search(r'mailto:([A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,})', html)
    if m:
        found["email"] = m.group(1)
    m = re.search(r'tel:\s*\+?55?\s*([\d()\s\-]{10,16})', html)
    digits = re.sub(r"\D", "", m.group(1)) if m else ""
    if len(digits) < 10:
        m = re.search(r'\(?\b(\d{2})\)?\s?\d{4,5}-\d{4}\b', html)
        digits = re.sub(r"\D", "", m.group(0)) if m else ""
    if len(digits) in (10, 11):
        found["phone"] = f"+55{digits}"
    return found


def stage_crawl():
    st = load_state()
    miss = set(st.get("crawl_miss", []))
    rows = fetch_rows('"id","name","website","phone","email","instagram",'
                      '"facebook","whatsapp"')
    todo = [r for r in rows if r["website"]
            and not all(r.get(c) for c in ("phone", "email", "instagram",
                                           "facebook", "whatsapp"))
            and r["id"] not in miss]
    print(f"crawl: {len(todo)} sites na fila")
    hits = 0
    for i, row in enumerate(todo, 1):
        try:
            found = crawl_site(row["website"])
            for col, val in found.items():
                upd(col, val, row["id"])
                hits += 1
        except (requests.RequestException, ValueError) as exc:
            miss.add(row["id"])
            print(f"  miss {row['name'][:40]!r}: {type(exc).__name__}")
        if i % 25 == 0:
            print(f"  {i}/{len(todo)} (hits={hits}, miss={len(miss)})")
            st["crawl_miss"] = sorted(miss)
            save_state(st)
        time.sleep(1.0 + random.uniform(0, 0.5))
    st["crawl_miss"] = sorted(miss)
    save_state(st)
    print(f"crawl OK: {hits} campos preenchidos, {len(miss)} sites com falha")


# ------------------------------------------------------------ whatsapp gratis
def stage_wa():
    rows = fetch_rows('"id","phone","whatsapp"')
    todo = [r for r in rows if r["phone"] and not r["whatsapp"]]
    n = 0
    for row in todo:
        digits = re.sub(r"\D", "", row["phone"])
        if digits.startswith("55") and len(digits) in (12, 13):
            local = digits[2:]
        elif len(digits) in (10, 11):
            local = digits
        else:
            continue
        num = local[2:]
        # so celular BR (9 digitos com 9 na frente): wa.me em fixo costuma falhar
        if len(num) == 9 and num[0] == "9":
            upd("whatsapp", f"https://wa.me/55{local}", row["id"])
            n += 1
    print(f"wa OK: {n} links wa.me derivados de telefones moveis")


# --------------------------------------------------------- google places (pago)
def google_get(path: str, params: dict | None = None) -> dict | None:
    """GET com backoff. None = erro recuperavel/nao encontrado."""
    url = f"{GOOGLE_API}/{path}"
    for attempt in range(GOOGLE_MAX_ATTEMPTS):
        try:
            r = requests.get(url, params=params, timeout=20, headers={
                "X-Goog-Api-Key": GOOGLE_KEY,
                "X-Goog-FieldMask": ",".join(GOOGLE_DETAIL_FIELDS),
                "Accept-Language": "pt-BR",
            })
            if r.status_code == 200:
                return r.json()
            # 404/403 nao melhoram com nova tentativa; 429/5xx sim.
            if r.status_code in (400, 403, 404):
                return None
            raise requests.HTTPError(f"HTTP {r.status_code}", response=r)
        except (requests.RequestException, ValueError) as exc:
            if attempt == GOOGLE_MAX_ATTEMPTS - 1:
                print(f"    google falhou: {exc}")
                return None
            time.sleep(2 * (attempt + 1) + random.uniform(0, 1))
    return None


def google_post(path: str, body: dict) -> dict | None:
    """POST com backoff. None = erro recuperavel."""
    for attempt in range(GOOGLE_MAX_ATTEMPTS):
        try:
            r = requests.post(f"{GOOGLE_API}/{path}", json=body, timeout=20, headers={
                "X-Goog-Api-Key": GOOGLE_KEY,
                "Content-Type": "application/json",
                "Accept-Language": "pt-BR",
            })
            if r.status_code == 200:
                return r.json()
            if r.status_code in (400, 403, 404):
                return None
            raise requests.HTTPError(f"HTTP {r.status_code}", response=r)
        except (requests.RequestException, ValueError) as exc:
            if attempt == GOOGLE_MAX_ATTEMPTS - 1:
                print(f"    google falhou: {exc}")
                return None
            time.sleep(2 * (attempt + 1) + random.uniform(0, 1))
    return None


def google_lookup_place_id(name: str, lat: float, lng: float) -> str | None:
    """1 searchText com locationBias -> placeId, so se o match for proximo."""
    data = google_post("places:searchText", {
        "textQuery": name, "languageCode": "pt-BR", "regionCode": "BR",
        "pageSize": 1,
        "locationBias": {
            "circle": {"center": {"latitude": lat, "longitude": lng},
                       "radius": GOOGLE_LOOKUP_RADIUS_M},
        },
    })
    for place in (data or {}).get("places", []):
        loc = place.get("location") or {}
        plat, plng = loc.get("latitude"), loc.get("longitude")
        if plat is None or plng is None:
            continue
        d = dist_m(lat, lng, plat, plng)
        if d <= GOOGLE_MAX_MATCH_M:
            return place.get("id")
        print(f"    descartado {place.get('id')}: {d:.0f}m do ponto OSM")
    return None


def cache_is_fresh(row: dict) -> bool:
    """True quando a ultima consulta ja respondeu (mesmo vazia) na janela."""
    if row.get("googleLookupStatus") not in ("ok", "empty", "not_found"):
        return False
    seen = row.get("googleEnrichedAt")
    if not seen:
        return False
    from datetime import datetime, timezone
    try:
        seen_at = datetime.strptime(seen[:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)
    except ValueError:
        return False
    return (datetime.now(timezone.utc) - seen_at).days < GOOGLE_REFRESH_DAYS


def store_detail(place_id: str, detail: dict) -> None:
    """Cache do Place Details: evita consultar de novo o mesmo lugar."""
    loc = detail.get("location") or {}
    weekday = (detail.get("currentOpeningHours") or {}).get("weekdayDescriptions") or []
    store.client.query(
        'INSERT INTO "GooglePlaceDetail" ("placeId","name","formattedAddress",'
        '"formattedPhoneNumber","internationalPhoneNumber","website","googleMapsUri",'
        '"rating","userRatingsTotal","primaryType","businessStatus","openingHours",'
        '"weekdayText","priceLevel","lat","lng","types","googleResponse","enrichedAt","updatedAt") '
        'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) '
        'ON CONFLICT("placeId") DO UPDATE SET '
        '"name"=excluded."name","formattedAddress"=excluded."formattedAddress",'
        '"formattedPhoneNumber"=excluded."formattedPhoneNumber",'
        '"internationalPhoneNumber"=excluded."internationalPhoneNumber",'
        '"website"=excluded."website","googleMapsUri"=excluded."googleMapsUri",'
        '"rating"=excluded."rating","userRatingsTotal"=excluded."userRatingsTotal",'
        '"primaryType"=excluded."primaryType","businessStatus"=excluded."businessStatus",'
        '"openingHours"=excluded."openingHours","weekdayText"=excluded."weekdayText",'
        '"priceLevel"=excluded."priceLevel","lat"=excluded."lat","lng"=excluded."lng",'
        '"types"=excluded."types","googleResponse"=excluded."googleResponse",'
        '"enrichedAt"=excluded."enrichedAt","updatedAt"=excluded."updatedAt"',
        [place_id,
         (detail.get("displayName") or {}).get("text"),
         detail.get("formattedAddress"),
         detail.get("nationalPhoneNumber"),
         detail.get("internationalPhoneNumber"),
         detail.get("websiteUri"),
         detail.get("googleMapsUri"),
         detail.get("rating"),
         detail.get("userRatingCount"),
         detail.get("primaryType"),
         detail.get("businessStatus"),
         "; ".join(weekday) or None,
         json.dumps(weekday, ensure_ascii=False) if weekday else None,
         detail.get("priceLevel"),
         loc.get("latitude"), loc.get("longitude"),
         json.dumps(detail.get("types") or [], ensure_ascii=False),
         json.dumps(detail, ensure_ascii=False)[:100000],
         _now(), _now()],
    )


def mark_lookup(row_id: str, status: str) -> None:
    """Grava o desfecho. 'not_found' e terminal ate o refresh."""
    store.client.query(
        'UPDATE "ImportedPlace" SET "googleLookupStatus" = ?, "googleEnrichedAt" = ?, '
        '"updatedAt" = ? WHERE "id" = ?',
        [status, _now(), _now(), row_id],
    )


def normalize_br_phone(raw: str | None) -> str | None:
    """'(98) 9 8888-7777' -> '+559888887777'. None se nao parecer telefone BR."""
    if not raw:
        return None
    d = re.sub(r"\D", "", raw)
    if d.startswith("55") and len(d) in (12, 13):
        d = d[2:]
    if len(d) in (10, 11):
        return f"+55{d}"
    return None


def stage_google():
    """Preenche phone/website/horarios via Google Places (pago).

    Consulta so o que falta: lugar ja completo, ou com consulta recente (ate
    GOOGLE_REFRESH_DAYS), nao gasta credito.
    """
    if not GOOGLE_KEY:
        print("google: GOOGLE_PLACES_API_KEY ausente - stage ignorado")
        return
    rows = fetch_rows('"id","name","lat","lng","phone","website",'
                      '"googlePlaceId","googleEnrichedAt","googleLookupStatus"')
    todo = [r for r in rows
            if not (r.get("phone") and r.get("website")) and not cache_is_fresh(r)]
    print(f"google: {len(todo)} locais na fila "
          f"({len(rows) - len(todo)} ja completos ou em cache)")
    if not todo:
        return

    resolved = filled = cached = 0
    for i, row in enumerate(todo, 1):
        pid = row.get("googlePlaceId")
        if not pid:
            pid = google_lookup_place_id(row["name"], row["lat"], row["lng"])
            if not pid:
                mark_lookup(row["id"], "not_found")
                continue
            store.client.query(
                'UPDATE "ImportedPlace" SET "googlePlaceId" = ?, "updatedAt" = ? '
                'WHERE "id" = ?', [pid, _now(), row["id"]])
            resolved += 1
            time.sleep(GOOGLE_SLEEP)

        detail = google_get(f"places/{pid}")
        if detail is None:
            mark_lookup(row["id"], "not_found")
            continue
        store_detail(pid, detail)
        cached += 1

        phone = normalize_br_phone(detail.get("nationalPhoneNumber")
                                   or detail.get("internationalPhoneNumber"))
        if phone:
            upd("phone", phone, row["id"])
            filled += 1
        site = detail.get("websiteUri")
        host = host_of(site) if site else ""
        # Mesma regra de stage_crawl: substring, porque BAD_DOMAINS traz o
        # dominio sem TLD ("ifood") e dom_in exigiria "ifood.com.br".
        if host and not any(b in host for b in BAD_DOMAINS):
            upd("website", site, row["id"])
            filled += 1
        weekday = (detail.get("currentOpeningHours") or {}).get("weekdayDescriptions")
        if weekday:
            upd("openingHours", "; ".join(weekday)[:300], row["id"])
            filled += 1

        mark_lookup(row["id"], "ok" if (phone or site) else "empty")
        if i % 25 == 0:
            print(f"  {i}/{len(todo)} (ids={resolved} details={cached} campos={filled})")
        time.sleep(GOOGLE_SLEEP)

    st = load_state()
    st.update({"google_ran_at": _now(), "google_resolved_ids": resolved,
               "google_details": cached, "google_fields": filled})
    save_state(st)
    print(f"google OK: {resolved} placeIds resolvidos, {cached} detalhes em cache, "
          f"{filled} campos preenchidos")


# ------------------------------------------------------------------ report
def stage_report():
    cov = coverage()
    total = cov["total"] or 1
    print(f"TOTAL: {cov['total']}")
    for k in ("phone", "website", "email", "instagram", "facebook", "whatsapp"):
        v = cov[k]
        print(f"  {k:10s}: {v:5d}  ({100.0 * v / total:.1f}%)")
    rows = fetch_rows('"name","phone","website","email","instagram","facebook",'
                      '"whatsapp","category"')
    full = [r for r in rows
            if all(r.get(c) for c in ("phone", "website", "instagram", "whatsapp"))]
    print(f"\nCompletos (phone+site+instagram+whatsapp): {len(full)}")
    for r in full[:10]:
        print(f"  [{r['category']}] {r['name']}")
        print(f"      {r['phone']} | {r['website']}")
        print(f"      {r['instagram']} | {r['whatsapp']}")

    # Quanto o Google ainda custaria na proxima execucao (mesma regra do gate).
    try:
        pending = store.client.scalar(
            'SELECT COUNT(*) FROM "ImportedPlace" WHERE NOT ('
            '(coalesce("phone", \'\') <> \'\' AND coalesce("website", \'\') <> \'\')'
            ' AND coalesce("googleEnrichedAt", \'\') = \'\')')
        cached = store.client.scalar('SELECT COUNT(*) FROM "GooglePlaceDetail"')
    except Exception:
        return
    print(f"\nGoogle: {pending or 0} locais consultariam a API | "
          f"{cached or 0} em cache (nao custam de novo)")


# --------------------------------------------------------------------- main
STAGES = {"schema": stage_schema, "osm": stage_osm,
          "google": stage_google,
          "search": lambda: stage_search(False), "crawl": stage_crawl,
          "deep": lambda: stage_search(True), "wa": stage_wa,
          "report": stage_report}
# google vem antes de search/crawl: o dado pago e mais confiavel e evita a raspagem.
ALL = ["schema", "osm", "google", "search", "crawl", "deep", "wa", "report"]


def main():
    arg = sys.argv[1] if len(sys.argv) > 1 else "all"
    names = ALL if arg == "all" else [arg]
    if any(n not in STAGES for n in names):
        print(__doc__)
        sys.exit(2)
    if not store.connect():
        sys.exit(1)
    try:
        for n in names:
            print(f"=== stage: {n} ===")
            STAGES[n]()
    except KeyboardInterrupt:
        print("\ninterrompido (estado salvo; rode de novo para retomar)")
        sys.exit(130)
    store.disconnect()


if __name__ == "__main__":
    main()
