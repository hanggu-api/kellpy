#!/usr/bin/env python3
"""Importa datasets do Restaurant Guru para a tabela ImportedPlace do D1.

Uso:
    python import_restaurantguru_to_d1.py <arquivo...> [--dry-run] [--stats]
    python import_restaurantguru_to_d1.py ~/restaurantguru/dados/*.json

Aceita .json, .csv e .sqlite (o mesmo conjunto vem nos tres formatos).

Diferencas em relacao ao dataset do Google Places (ver import_dataset_to_d1.py):
- chave de dedup: `rg_id` -> placeId "rg:<id>" (nao colide com ChIJ... nem geo:...)
- `street_address` -> address; `neighborhood` -> bairro e cidade (Imperatriz)
- `type` ("Pizzeria, Restaurant") -> categoryName; o slug fica por conta de
  category_slug(), que ja casa com CATEGORY_SLUGS
- `same_as` -> website
- `opening_hours` ("Tu 18:00-22:00; We ...") -> openingHours[] no formato do Google,
  para o backend ler igual aos outros lugares
- lat/lng: o Restaurant Guru NAO traz coordenada na maioria dos registros. Sem
  coordenada o build_row() descarta o registro, entao usamos geocoding do Nominatim
  (OSM, gratuito) com throttle de 1 req/s e cache em arquivo. Ver --no-geocode.

Campos do Restaurant Guru sem coluna em ImportedPlace (descartados de proposito):
rating, votes, price_range, price_hint, cuisines, image, url, reviews_url, snippet,
menu_url, schedule, detail_rating, detail_review_count.
"""

from __future__ import annotations

import argparse
import csv
import json
import logging
import math
import os
import sqlite3
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Tuple


from urllib.parse import urlencode

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from dotenv import load_dotenv  # noqa: E402

load_dotenv()

from cloudflare_d1 import D1RequestError  # noqa: E402
from import_dataset_to_d1 import build_row, save_rows, spot_key  # noqa: E402

try:  # requests ja e dependencia do projeto (main.py)
    import requests
except ImportError:  # pragma: no cover
    requests = None  # type: ignore[assignment]

logger = logging.getLogger("import_restaurantguru")

SOURCE = "restaurantguru"

NOMINATIM_URL = os.getenv("OSM_NOMINATIM_URL", "https://nominatim.openstreetmap.org").rstrip("/")
USER_AGENT = os.getenv("OSM_USER_AGENT", "VeloDireto/1.0 (contato@velodireto.com.br)")
TIMEOUT_S = 8
# Politica do Nominatim: no maximo 1 req/s por cliente.
THROTTLE_S = 1.1
MAX_RETRIES = 3
GOOGLE_GEOCODE_URL = "https://maps.googleapis.com/maps/api/geocode/json"

# --------------------------------------------------------------------------- leitura


def _blank_to_none(row: Dict[str, Any]) -> Dict[str, Any]:
    """CSV entrega '' para coluna vazia; JSON/sqlite podem trazer None. Padroniza."""
    return {key: (None if value in ("", None) else value) for key, value in row.items()}


def _read_csv(path: Path) -> List[Dict[str, Any]]:
    # utf-8-sig: o export do Restaurant Guru comeca o header com BOM.
    with path.open(encoding="utf-8-sig", newline="") as handle:
        rows: List[Dict[str, Any]] = []
        for raw in csv.DictReader(handle):
            if raw.get("name"):
                rows.append(_blank_to_none(dict(raw)))
        return rows


def _read_json(path: Path) -> List[Dict[str, Any]]:
    with path.open(encoding="utf-8") as handle:
        data = json.load(handle)
    if isinstance(data, dict):
        data = data.get("data") or data.get("results") or data.get("places") or []
    if not isinstance(data, list):
        raise SystemExit(f"Formato inesperado em {path.name}: {type(data).__name__}")
    return [item for item in data if isinstance(item, dict) and item.get("name")]


def _read_sqlite(path: Path) -> List[Dict[str, Any]]:
    connection = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        connection.row_factory = sqlite3.Row
        tables = [
            row[0] for row in connection.execute(
                "SELECT name FROM sqlite_master WHERE type='table' "
                "AND name NOT LIKE 'sqlite_%' ORDER BY name"
            )
        ]
        rows: List[Dict[str, Any]] = []
        for table in tables:
            rows.extend(dict(item) for item in connection.execute(f'SELECT * FROM "{table}"'))
        return [row for row in rows if row.get("name")]
    finally:
        connection.close()


def load_records(path: Path) -> List[Dict[str, Any]]:
    """Le o dataset do Restaurant Guru em qualquer um dos tres formatos."""
    suffix = path.suffix.lower()
    if suffix == ".csv":
        return _read_csv(path)
    if suffix in (".sqlite", ".db", ".sqlite3"):
        return _read_sqlite(path)
    if suffix == ".json":
        return _read_json(path)
    raise SystemExit(f"Formato nao suportado para {path.name}: {suffix}")
# ---------------------------------------------------------------------- mapeamento


def to_float(value: Any) -> Optional[float]:
    try:
        number = float(str(value).strip())
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) else None


def coords_of(record: Dict[str, Any]) -> Tuple[Optional[float], Optional[float]]:
    lat = to_float(record.get("latitude"))
    lng = to_float(record.get("longitude"))
    if lat is None or lng is None:
        return None, None
    if not (-90 <= lat <= 90) or not (-180 <= lng <= 180):
        return None, None
    return lat, lng


def category_label(record: Dict[str, Any]) -> Optional[str]:
    """'Pizzeria, Restaurant' -> 'Pizzeria' (o 1o rotulo)."""
    raw = str(record.get("type") or record.get("cuisines") or "").strip()
    if not raw:
        return None
    for part in raw.split(","):
        label = part.strip()
        if label:
            return label
    return None


def parse_opening_hours(value: Any) -> List[Dict[str, str]]:
    """'Tu 18:00-22:00; We 18:00-22:00' -> [{'day': 'terça-feira', 'hours': ...}]."""
    if not value:
        return []
    hours: List[Dict[str, str]] = []
    for chunk in str(value).split(";"):
        chunk = chunk.strip()
        if not chunk:
            continue
        parts = chunk.split(" ", 1)
        code = parts[0].strip().lower().rstrip(".")
        day = DAY_MAP.get(code[:2], parts[0].strip())
        window = parts[1].strip() if len(parts) > 1 else ""
        if not window:
            continue
        hours.append({"day": day, "hours": window})
    return hours


def place_from_record(record: Dict[str, Any]) -> Dict[str, Any]:
    """Registro do Restaurant Guru -> dicionario no formato do crawler do Google."""
    lat, lng = coords_of(record)
    name = str(record.get("name") or "").strip()
    street = str(record.get("street_address") or "").strip()
    neighborhood = str(record.get("neighborhood") or "").strip()
    region = str(record.get("region") or "").strip()
    rg_id = str(record.get("rg_id") or record.get("id") or "").strip()
    website = str(record.get("same_as") or "").strip()

    place: Dict[str, Any] = {
        "title": name,
        # Prefixo rg: nunca colide com ChIJ... nem geo:...
        "placeId": f"rg:{rg_id}" if rg_id else None,
        "address": street or f"{neighborhood or DEFAULT_CITY} - {region or DEFAULT_STATE}, Brasil",
        "neighborhood": neighborhood or DEFAULT_CITY,
        "city": neighborhood or DEFAULT_CITY,
        "state": region or DEFAULT_STATE,
        "categoryName": category_label(record),
        "phone": str(record.get("phone") or "").strip(),
        "website": website or None,
        "openingHours": parse_opening_hours(record.get("opening_hours")),
        "permanentlyClosed": False,
    }
    if lat is not None and lng is not None:
        place["location"] = {"lat": lat, "lng": lng}
    return place


def dedup_places(places: Iterable[Dict[str, Any]]) -> Tuple[List[Dict[str, Any]], int]:
    """Os tres arquivos da pasta se sobrepoem. Mantem o primeiro registro de cada
    rg_id e completa a coordenada se algum deles a tiver."""
    unique: Dict[str, Dict[str, Any]] = {}
    duplicates = 0
    for place in places:
        key = place.get("placeId") or ""
        if not key:
            rg_id = str(place.get("rg_id") or place.get("id") or "").strip()
            key = f"rg:{rg_id}" if rg_id else str(place.get("title") or "")
        if key in unique:
            duplicates += 1
            # Completa a coordenada se o registro guardado nao tem e este tem
            existing = unique[key]
            if not existing.get("location") and place.get("location"):
                existing["location"] = place["location"]
            continue
        unique[key] = place
    return list(unique.values()), duplicates


# Constantes de geocoding (Imperatriz/MA)
DEFAULT_CITY = "Imperatriz"
DEFAULT_STATE = "MA"
CITY_CENTER = (-5.51896, -47.47779)  # centro da grade 2km do scraper_bulk.py
MAX_DISTANCE_KM = 120.0  # homonimos em outras cidades sao descartados

# Mapeia os codigos de dia do opening_hours do Restaurant Guru (2 letras minusculas)
DAY_MAP = {
    "se": "segunda-feira",
    "tu": "terça-feira",
    "we": "quarta-feira",
    "qa": "quinta-feira",
    "qi": "sexta-feira",
    "sx": "sábado",
    "sa": "domingo",
    "do": "domingo",
}


def haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    radius = 6371.0
    d_lat = math.radians(lat2 - lat1)
    d_lng = math.radians(lng2 - lng1)
    a = (
        math.sin(d_lat / 2) ** 2
        + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(d_lng / 2) ** 2
    )
    return 2 * radius * math.asin(math.sqrt(a))


def _google_key() -> str:
    return os.getenv("GOOGLE_PLACES_API_KEY", "").strip()


def _google_geocode(query: str) -> Optional[Dict[str, float]]:
    """Geocoding via Google (mesmo key do Places API) - fallback do Nominatim.
    Retorna {'lat':..., 'lng':...} ou None. Nenhum custo se o key nao estiver
    disponivel (chamada apply somente quando a variavel existe)."""
    key = _google_key()
    if not key:
        return None
    params = {
        "address": query,
        "components": "country:br",
        "key": key,
    }
    url = f"{GOOGLE_GEOCODE_URL}?{urlencode(params)}"
    for attempt in range(MAX_RETRIES):
        try:
            response = requests.get(url, timeout=TIMEOUT_S, headers={"User-Agent": USER_AGENT})
            if response.status_code in (429, 502, 503, 504):
                time.sleep(2 ** attempt * 2)
                continue
            response.raise_for_status()
            data = response.json()
            if not data.get("results"):
                return None
            location = data["results"][0].get("geometry", {}).get("location")
            if not location:
                return None
            return {"lat": to_float(location.get("lat")), "lng": to_float(location.get("lng"))}
        except Exception as exc:
            logger.debug("Google Geocoding erro (%s/%s): %s", attempt + 1, MAX_RETRIES, exc)
            time.sleep(2 ** attempt)
    raise D1RequestError(f"Google Geocoding indisponivel para: {query}")


def geocode_query(place: Dict[str, Any]) -> str:
    """Nome + endereco, sempre ancorado em Imperatriz/MA."""
    name = str(place.get("title") or "").strip()
    street = str(place.get("address") or "").strip()
    # O endereco do RG as vezes ja vem com bairro/cidade/UF; nao repetir a query.
    if street.count(" - ") > 2:
        street = street.split(" - ")[0].strip()
    query = f"{name}, {street}" if street else name
    return f"{query}, {DEFAULT_CITY}, {DEFAULT_STATE}, Brasil"


def load_cache(path: Path) -> Dict[str, Any]:
    if not path.is_file():
        return {}
    try:
        with path.open(encoding="utf-8") as handle:
            data = json.load(handle)
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        logger.warning("Cache de geocoding ilegivel, recomecando: %s", path)
        return {}


def save_cache(path: Path, cache: Dict[str, Any]) -> None:
    """Persiste o cache de geocoding num arquivo JSON, mesmo contendo falhas."""
    tmp = path.with_name(path.name + ".tmp")
    with tmp.open("w", encoding="utf-8") as handle:
        json.dump(cache, handle, ensure_ascii=False, indent=2)
    tmp.replace(path)


class Geocoder:
    """Nominatim (OSM): 1 req/s, cache em disco, retries com backoff."""

    def __init__(self, cache_path: Path):
        self.cache_path = cache_path
        self.cache = load_cache(cache_path)
        self._last_call = 0.0
        self._session = requests.Session() if requests else None
        self.stats = {"cache": 0, "ok": 0, "fora_raio": 0, "sem_resultado": 0, "erro": 0}

    def _throttle(self) -> None:
        wait = THROTTLE_S - (time.monotonic() - self._last_call)
        if wait > 0:
            time.sleep(wait)
        self._last_call = time.monotonic()

    def _fetch(self, query: str) -> List[Dict[str, Any]]:
        params = {
            "q": query,
            "format": "jsonv2",
            "addressdetails": "1",
            "limit": "1",
            "countrycodes": "br",
            "accept-language": "pt-BR",
        }
        for attempt in range(MAX_RETRIES):
            self._throttle()
            try:
                response = self._session.get(
                    f"{NOMINATIM_URL}/search",
                    params=params,
                    timeout=TIMEOUT_S,
                    headers={"User-Agent": USER_AGENT, "Accept": "application/json"},
                )
                if response.status_code in (429, 502, 503, 504):
                    time.sleep(2 ** attempt * 2)
                    continue
                response.raise_for_status()
                data = response.json()
                return data if isinstance(data, list) else []
            except Exception as exc:
                logger.debug("Falha (%s/%s): %s", attempt + 1, MAX_RETRIES, exc)
                time.sleep(2 ** attempt)
        raise D1RequestError(f"Nominatim indisponivel para: {query}")

    def geocode(self, place: Dict[str, Any]) -> Optional[Dict[str, float]]:
        query = geocode_query(place)
        if query in self.cache:
            self.stats["cache"] += 1
            hit = self.cache[query]
            return hit if isinstance(hit, dict) else None

        hit: Optional[Dict[str, float]] = None
        # 1) Nominatim (OSM, gratuito) - cacheado sempre
        results = self._fetch(query)
        if not results:
            self.stats["sem_resultado"] += 1
        else:
            lat = to_float(results[0].get("lat"))
            lng = to_float(results[0].get("lon"))
            if lat is None or lng is None:
                self.stats["erro"] += 1
            elif haversine_km(CITY_CENTER[0], CITY_CENTER[1], lat, lng) > MAX_DISTANCE_KM:
                # homonimo em outra cidade: melhor sem coordenada do que com a errada
                logger.info("Descartado (fora do raio de %.0f km): %s", MAX_DISTANCE_KM, query)
                self.stats["fora_raio"] += 1
            else:
                hit = {"lat": lat, "lng": lng}
                self.stats["ok"] += 1

        # 2) Google Geocoding (mesmo key do Places API, pago) - se o OSM nao achou
        if hit is None and _google_key():
            try:
                google_hit = _google_geocode(query)
                if google_hit is not None and haversine_km(
                    CITY_CENTER[0], CITY_CENTER[1], google_hit["lat"], google_hit["lng"]
                ) <= MAX_DISTANCE_KM:
                    hit = google_hit
                    self.stats["ok"] += 1
                    logger.info("Google aceito para: %s", query)
                elif google_hit is None:
                    self.stats["erro"] += 1
            except D1RequestError:
                logger.error("Google Geocoding indisponivel para: %s", query)
                self.stats["erro"] += 1

        # Guarda acerto e erro: reexecucao nao gasta taxa do Nominatim de novo.
        self.cache[query] = hit
        return hit


def apply_geocoding(places: List[Dict[str, Any]], cache_path: Path) -> Geocoder:
    """Preenche location dos lugares sem coordenada. Grava o cache a cada 50 consultas."""
    geocoder = Geocoder(cache_path)
    pending = [place for place in places if not place.get("location")]
    total = len(pending)
    if not total:
        return geocoder
    logger.info(
        "Geocoding de %d lugares sem coordenada (Nominatim, ~%.1fs cada)", total, THROTTLE_S
    )
    for index, place in enumerate(pending, 1):
        try:
            hit = geocoder.geocode(place)
        except D1RequestError as exc:
            logger.error("%s (parando o geocoding)", exc)
            break
        if hit:
            place["location"] = hit
        if index % 50 == 0:
            save_cache(cache_path, geocoder.cache)
            logger.info("geocode %d/%d | %s", index, total, geocoder.stats)
    save_cache(cache_path, geocoder.cache)
    return geocoder


# ------------------------------------------------------------------------------- cli


def build_rows_from_places(
    places: List[Dict[str, Any]], city_context: str
) -> Tuple[List[Dict[str, Any]], int]:
    """Equivalente ao build_rows() do Google, ja com o spot_key do dedup geografico
    (o registro precisa de location para isso)."""
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
    rows: List[Dict[str, Any]] = []
    seen_ids: set = set()
    seen_spots: set = set()
    skipped = 0
    for place in places:
        row = build_row(place, city_context, now)
        if row is None:
            skipped += 1
            continue
        place_id = str(row["params"][1])
        spot = spot_key(str(row["params"][2]), float(row["params"][8]), float(row["params"][9]))
        row["spot"] = spot
        if place_id in seen_ids or spot in seen_spots:
            skipped += 1
            continue
        seen_ids.add(place_id)
        seen_spots.add(spot)
        rows.append(row)
    return rows, skipped
def main() -> int:
    parser = argparse.ArgumentParser(
        description="Importa datasets do Restaurant Guru para o D1 (ImportedPlace)"
    )
    parser.add_argument("datasets", nargs="+", help="arquivos .json/.csv/.sqlite do Restaurant Guru")
    parser.add_argument("--city-context", default=f"{DEFAULT_CITY}-{DEFAULT_STATE}")
    parser.add_argument("--dry-run", action="store_true", help="so mostra o resumo, nao grava")
    parser.add_argument("--stats", action="store_true", help="detalha o que foi descartado")
    parser.add_argument("--limit", type=int, default=0, help="maximo de registros a processar")
    parser.add_argument("--no-geocode", action="store_true", help="ignora quem nao tem coordenada")
    parser.add_argument("--cache", default=".rg_geocode_cache.json", help="cache do geocoding")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")

    records: List[Dict[str, Any]] = []
    for raw_path in args.datasets:
        path = Path(raw_path).expanduser()
        if not path.is_file():
            raise SystemExit(f"Arquivo nao encontrado: {path}")
        loaded = load_records(path)
        print(f"{path.name}: {len(loaded)} registros")
        records.extend(loaded)

    places, duplicates = dedup_places(place_from_record(record) for record in records)
    print(
        f"\nTotal lido: {len(records)} | duplicados entre arquivos: {duplicates} "
        f"| unicos: {len(places)}"
    )

    if args.limit:
        places = places[: args.limit]

    with_coords = sum(1 for place in places if place.get("location"))
    print(
        f"Com coordenada no proprio dataset: {with_coords} | sem: {len(places) - with_coords}"
    )

    if args.no_geocode:
        places = [place for place in places if place.get("location")]
        print(f"--no-geocode: {len(places)} lugares segues")
    elif with_coords < len(places):
        if requests is None:
            raise SystemExit("requests nao instalado: rode com ./venv/bin/python")
        geocoder = apply_geocoding(places, Path(args.cache).expanduser())
        asked = geocoder.stats["ok"] + geocoder.stats["sem_resultado"] + geocoder.stats["fora_raio"]
        rate = (geocoder.stats["ok"] / asked * 100) if asked else 0.0
        print(f"Geocoding: {geocoder.stats}")
        print(f"Acerto: {rate:.1f}%")
        places = [place for place in places if place.get("location")]

    rows, skipped = build_rows_from_places(places, args.city_context)

    by_category: Dict[str, int] = {}
    for row in rows:
        category = str(row["params"][10])
        by_category[category] = by_category.get(category, 0) + 1

    print(f"\nProntos para gravar: {len(rows)} | invalidos/duplicados: {skipped}")
    print("Top categorias:")
    for category, count in sorted(by_category.items(), key=lambda item: -item[1])[:15]:
        print(f"  {category}: {count}")

    if args.stats:
        print("\nAmostra (5 primeiras linhas):")
        for row in rows[:5]:
            params = row["params"]
            print(f"  {params[2]} | {params[10]} | {params[3]} | {params[8]},{params[9]} | {params[1]}")
        print(f"\nCom categoria nao reconhecida ('imported'): {by_category.get('imported', 0)}")

    if args.dry_run:
        print("\n(dry-run: nada foi gravado)")
        return 0

    try:
        inserted, updated, unchanged, errors, total = save_rows(rows)
    except D1RequestError as exc:
        print(f"Falha ao gravar no D1: {exc}", file=sys.stderr)
        return 1
    print(
        f"\nNovos: {inserted} | atualizados: {updated} | ja existentes: {unchanged} "
        f"| erros: {errors}"
    )
    print(f"Total em ImportedPlace: {total}")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
