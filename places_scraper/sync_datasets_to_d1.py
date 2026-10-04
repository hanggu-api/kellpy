#!/usr/bin/env python3
"""Sincroniza TODOS os datasets do Google Maps/Maps Extractor da pasta de downloads
com a tabela `ImportedPlace` do Cloudflare D1.

O que ele faz:
1. Varre a pasta (padrao `~/Downloads`) pelos arquivos `dataset_*.json`
   (qualquer data/horario, inclusive nomes com "(1)"), em ordem cronologica;
2. Le todos os registros e une os campos existentes em qualquer um deles;
3. Compara os campos com o esquema real da tabela no D1 (`PRAGMA table_info`)
   e cria as colunas que faltarem (`ALTER TABLE ... ADD COLUMN`) — campos
   desconhecidos viram coluna nova automaticamente, sem editar migration;
4. Faz UPSERT por `googlePlaceId`: lugar ja salvo e ATUALIZADO (com os dados
   novos/mais completos), lugar novo e INSERIDO. Nada duplica:
   - dedup por `googlePlaceId`;
   - dedup por (nome sem acento, lat, lng) — quando o mesmo lugar volta com
     outro `googlePlaceId`, a linha existente e atualizada em vez de duplicada;
   - dedup dentro dos proprios arquivos.

Tipos: lat/lng/totalScore = REAL; contagens/flags = INTEGER; o resto = TEXT
(listas e objetos sao gravados como JSON compacto).

Uso:
    python sync_datasets_to_d1.py                       # ~/Downloads, aplica
    python sync_datasets_to_d1.py --dry-run             # so o relatorio
    python sync_datasets_to_d1.py --dir /caminho        # outra pasta
    python sync_datasets_to_d1.py --pattern 'dataset_google-maps-extractor_*.json'
    python sync_datasets_to_d1.py arquivo1.json arquivo2.json
"""

from __future__ import annotations

import argparse
import hashlib
import json
import logging
import os
import re
import sys
import unicodedata
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from dotenv import load_dotenv  # noqa: E402

load_dotenv()

from cloudflare_d1 import CloudflareD1Store, D1RequestError  # noqa: E402
from import_dataset_to_d1 import (  # noqa: E402
    STATE_SLUGS,
    category_slug,
    clean,
    opening_hours_text,
    state_slug,
    strip_accents,
)

logger = logging.getLogger("sync_datasets_to_d1")

TABLE = "ImportedPlace"
SOURCE = "google_maps_sync"
MAX_PARAMS_PER_STATEMENT = 100  # limite do D1

# Campos que o backend ja consome -> colunas atuais da tabela.
# (apenas renomeacoes reais; "totalScore" e campo novo e vira coluna nova)
LEGACY_FIELDS: Dict[str, str] = {
    "title": "name",
    "placeId": "googlePlaceId",
    "postalCode": "postcode",
}

# Campos que valem coluna propria com este tipo.
FIELD_TYPES: Dict[str, str] = {
    "lat": "REAL", "lng": "REAL", "totalScore": "REAL",
    "reviewsCount": "INTEGER", "openNow": "INTEGER", "active": "INTEGER",
    "permanentlyClosed": "INTEGER", "temporarilyClosed": "INTEGER",
    "reviewsCountIsZero": "INTEGER",
}

# Campos/listas que nao valem colunas (volume/peso, sem uso no autocomplete).
IGNORED_FIELDS = {
    "searchPageUrl", "popularTimesHistogram", "peopleAlsoSearch", "orderBy",
    "bookingLinks", "hotelAds", "hotelAmenities", "hotelPriceOffers",
    "gasPrices", "imageCategories", "reviewsDistribution", "timeSpent",
    "matchedSearchStrings", "coverage", "timings", "input", "searchString",
    "searchCountryCode", "language", "rank", "isAdvertisement", "url",
    "reviewsTags", "addressWithName", "addressLines", "detailLevel",
    "datasetSchemaVersion", "categoryMatched", "categoryMatchedBy",
    "__runSummary",
    # ja representados por colunas proprias (lat/lng, openNow, active, slug de category)
    "location", "wasOpenAtScrapeTime", "permanentlyClosed", "categories",
    # sem utilidade para o autocomplete
    "placesTags", "hotelStars", "hotelDescription", "checkInDate", "checkOutDate",
    "popularTimesLivePercent", "popularTimesLiveText", "subTitle",
}

# Limite de tamanho por coluna (evita estourar o limite de 100 KB por statement).
TEXT_LIMITS: Dict[str, int] = {
    "address": 500, "name": 300, "phone": 50, "website": 500,
    "openingHours": 300, "description": 1500, "imageUrl": 700,
    "plusCodeCompound": 200, "kgmid": 60, "fid": 60, "cid": 40,
    "categoryType": 60, "searchString": 120, "ownerName": 200,
    "additionalInfo": 3000, "menu": 1000, "ownerDescription": 1000,
}
DEFAULT_TEXT_LIMIT = 500

# Colunas geradas pelo proprio sync (nao vem do JSON).
COMPUTED_FIELDS = ("street", "countryName", "timeZone", "scrapedAt", "categoryType")



def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def discover_files(directory: Path, pattern: str, explicit: Sequence[str]) -> List[Path]:
    """Arquivos do sync (por padrao, os `dataset_*.json` da pasta de downloads)."""
    if explicit:
        paths = [Path(item).expanduser() for item in explicit]
    else:
        paths = sorted(
            directory.expanduser().glob(pattern),
            key=lambda path: (path.stat().st_mtime, path.name),
        )
    return [path for path in paths if path.is_file() and path.suffix.lower() == ".json"]


def load_records(path: Path) -> Tuple[List[Dict[str, Any]], int]:
    """Registros de lugares do arquivo (ignora o objeto __runSummary do scraper)."""
    with path.open(encoding="utf-8") as handle:
        data = json.load(handle)
    if isinstance(data, dict):
        data = data.get("data") or data.get("places") or data.get("results") or []
    if not isinstance(data, list):
        return [], 0
    places = [item for item in data if isinstance(item, dict) and not item.get("__runSummary")]
    return places, len(data) - len(places)


def field_names(records: Iterable[Dict[str, Any]]) -> List[str]:
    """Uniao dos campos vistos em qualquer registro, ignorando os descartaveis."""
    names: set = set()
    for record in records:
        for key in record:
            if key in IGNORED_FIELDS or key in LEGACY_FIELDS:
                continue
            names.add(key)
    return sorted(names)


def column_name(field: str) -> str:
    """Coluna destino de um campo do JSON (1:1, camelCase, sempre citado no SQL)."""
    return LEGACY_FIELDS.get(field, field)


def sql_type(field: str, sample: Any) -> str:
    if field in FIELD_TYPES:
        return FIELD_TYPES[field]
    if isinstance(sample, bool) or (isinstance(sample, int) and not isinstance(sample, bool) and abs(sample) < 1_000_000):
        return "INTEGER"
    return "TEXT"


def encode_value(field: str, value: Any) -> Any:
    """Serializa o valor: JSON para listas/objetos, texto limitado, numero cru."""
    if value is None:
        return None
    if isinstance(value, bool):
        return 1 if value else 0
    if isinstance(value, (list, dict)):
        if not value:
            return None
        payload = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
        return payload[: TEXT_LIMITS.get(field, DEFAULT_TEXT_LIMIT)]
    if isinstance(value, (int, float)):
        return value
    text = str(value).strip()
    if not text:
        return None
    return text[: TEXT_LIMITS.get(field, DEFAULT_TEXT_LIMIT)]


def existing_columns(store: CloudflareD1Store) -> Dict[str, str]:
    """Colunas atuais da tabela -> tipo declarado (PRAGMA table_info)."""
    result = store.client.query(f'PRAGMA table_info("{TABLE}")')
    rows = (result[0].get("results") if result else None) or []
    return {str(row.get("name")): str(row.get("type") or "TEXT") for row in rows if isinstance(row, dict)}


def ensure_columns(store: CloudflareD1Store, wanted: Dict[str, str]) -> List[str]:
    """Cria no D1 as colunas novas. Retorna a lista do que foi criado."""
    current = existing_columns(store)
    created: List[str] = []
    for column, kind in wanted.items():
        if column in current:
            continue
        store.client.query(f'ALTER TABLE "{TABLE}" ADD COLUMN "{column}" {kind}')
        current[column] = kind
        created.append(f"{column} {kind}")
        logger.info("Coluna criada: %s %s", column, kind)
    return created


def record_values(record: Dict[str, Any], city_context: str) -> Optional[Dict[str, Any]]:
    """Valores de um registro, ja no formato coluna -> valor (None = sem dado).

    So entram colunas cujo campo veio no arquivo: assim o UPSERT nao apaga com
    NULL o que outra coleta tinha gravado antes.
    """
    location = record.get("location") or {}
    try:
        lat = float(location["lat"])
        lng = float(location["lng"])
    except (KeyError, TypeError, ValueError):
        return None
    name = clean(record.get("title"), 300)
    if not name or not (-90 <= lat <= 90) or not (-180 <= lng <= 180):
        return None

    context = city_context or None
    city = clean(record.get("city"), 200) or (context.split("-")[0] if context else "Imperatriz")
    uf = state_slug(record.get("state")) or (context.split("-")[-1] if context else "MA")
    context = context or f"{city}-{uf}"
    street = clean(record.get("street"), 300)
    address = clean(record.get("address"), 500)
    if not address:
        address = ", ".join(part for part in (street, city, uf, clean(record.get("postalCode"), 20)) if part) or city

    values: Dict[str, Any] = {
        "id": str(uuid.uuid4()),
        "googlePlaceId": clean(record.get("placeId"), 200) or derived_place_id(name, lat, lng),
        "name": name,
        "address": address,
        "neighborhood": clean(record.get("neighborhood"), 200),
        "city": city,
        "state": uf,
        "postcode": clean(record.get("postalCode"), 20),
        "lat": lat,
        "lng": lng,
        "category": category_slug(record),
        "phone": clean(record.get("phone"), 50),
        "website": clean(record.get("website"), 500),
        "openingHours": opening_hours_text(record.get("openingHours")),
        "openNow": None if record.get("wasOpenAtScrapeTime") is None else int(bool(record["wasOpenAtScrapeTime"])),
        "source": SOURCE,
        "cityContext": context,
        "active": 0 if record.get("permanentlyClosed") else 1,
        "createdAt": now_iso(),
        "updatedAt": now_iso(),
        "street": street,
        "temporarilyClosed": encode_value("temporarilyClosed", record.get("temporarilyClosed")),
        "scrapedAt": clean(record.get("scrapedAt"), 40),
    }
    for field, value in record.items():
        if field in IGNORED_FIELDS or field in LEGACY_FIELDS or field in COMPUTED_FIELDS:
            continue
        if field in ("lat", "lng", "location", "openingHours", "wasOpenAtScrapeTime", "permanentlyClosed"):
            continue
        column = column_name(field)
        if column in values:  # colunas calculadas acima tem prioridade
            continue
        encoded = encode_value(field, value)
        if encoded is not None:
            values[column] = encoded
    return {key: value for key, value in values.items() if value is not None}


def derived_place_id(name: str, lat: float, lng: float) -> str:
    """Id estavel para lugares sem placeId: 'geo:<hash>' (nunca colide com ChIJ...)."""
    fingerprint = f"{name.strip().lower()}|{lat:.6f}|{lng:.6f}"
    return "geo:" + hashlib.sha1(fingerprint.encode("utf-8")).hexdigest()[:24]


def spot_key(name: str, lat: float, lng: float) -> Tuple[str, float, float]:
    """Chave de dedup geografico: nome sem acento + coordenada com 6 casas."""
    return (strip_accents(name or "").strip().lower(), round(lat, 6), round(lng, 6))


# O mesmo lugar pode voltar com coordenada 1-2 m diferente (e outro googlePlaceId).
# O dedup geografico usa essa tolerancia, a mesma do dedupe_d1_places.py.
SPOT_TOLERANCE_M = 2.0
_M_PER_DEG = 111320.0


def spot_index(spots: Iterable[Tuple[Tuple[str, float, float], Dict[str, Any]]]) -> Dict[Tuple[int, int], List[Tuple[Tuple[str, float, float], Dict[str, Any]]]]:
    """Indexa os spots por celula de ~2 m para busca por vizinanca (3x3)."""
    cell = SPOT_TOLERANCE_M / _M_PER_DEG
    index: Dict[Tuple[int, int], List[Tuple[Tuple[str, float, float], Dict[str, Any]]]] = {}
    for spot, row in spots:
        key = (int(spot[1] / cell), int(spot[2] / cell))
        index.setdefault(key, []).append((spot, row))
    return index


def find_nearby_spot(
    spot: Tuple[str, float, float],
    index: Dict[Tuple[int, int], List[Tuple[Tuple[str, float, float], Dict[str, Any]]]],
) -> Optional[Dict[str, Any]]:
    """Linha existente com o mesmo nome normalizado dentro da tolerancia."""
    name, lat, lng = spot
    cell = SPOT_TOLERANCE_M / _M_PER_DEG
    base = (int(lat / cell), int(lng / cell))
    for dlat in (-1, 0, 1):
        for dlng in (-1, 0, 1):
            for other_name, other_lat, other_lng, row in (
                (s[0][0], s[0][1], s[0][2], s[1]) for s in index.get((base[0] + dlat, base[1] + dlng), [])
            ):
                if other_name != name:
                    continue
                if abs(other_lat - lat) <= cell and abs(other_lng - lng) <= cell:
                    return row
    return None


def upsert_statement(values: Dict[str, Any]) -> Tuple[str, List[Any]]:
    """INSERT ... ON CONFLICT("googlePlaceId") DO UPDATE das colunas presentes."""
    columns = [c for c in values if not c.startswith("_")]
    updatable = [c for c in columns if c not in ("id", "googlePlaceId", "createdAt")]
    quoted = ",".join(f'"{c}"' for c in columns)
    assignments = ",".join(f'"{c}"=excluded."{c}"' for c in updatable)
    sql = (f'INSERT INTO "{TABLE}" ({quoted}) VALUES ('
           f'{",".join("?" for _ in columns)}) '
           f'ON CONFLICT("googlePlaceId") DO UPDATE SET {assignments}')
    return sql, [values[c] for c in columns]


def update_by_spot_statement(values: Dict[str, Any], current: Dict[str, Any]) -> Tuple[str, List[Any]]:
    """Mesmo lugar com outro googlePlaceId: atualiza a linha ja existente."""
    updatable = [c for c in values if not c.startswith("_") and c not in ("id", "googlePlaceId", "createdAt")]
    assignments = ",".join(f'"{c}"=?' for c in updatable)
    sql = f'UPDATE "{TABLE}" SET {assignments} WHERE "googlePlaceId"=?'
    return sql, [values[c] for c in updatable] + [current.get("googlePlaceId")]


def load_existing(store: CloudflareD1Store) -> Tuple[set, Dict[Tuple[str, float, float], Dict[str, Any]]]:
    """(googlePlaceIds conhecidos, {spot -> linha}) do que ja esta no D1."""
    ids: set = set()
    spots: Dict[Tuple[str, float, float], Dict[str, Any]] = {}
    rows = (store.client.query(f'SELECT "googlePlaceId","name","lat","lng" FROM "{TABLE}"')[0].get("results") or [])
    for row in rows:
        if not isinstance(row, dict):
            continue
        place_id = str(row.get("googlePlaceId") or "")
        if place_id:
            ids.add(place_id)
        try:
            spots.setdefault(spot_key(str(row.get("name")), float(row.get("lat")), float(row.get("lng"))), row)
        except (TypeError, ValueError):
            continue
    return ids, spots


def plan_columns(records: List[Dict[str, Any]], current: Dict[str, str]) -> Dict[str, str]:
    """Coluna -> tipo de todo campo novo encontrado nos arquivos + colunas atuais."""
    wanted: Dict[str, str] = {}
    for field in field_names(records):
        sample: Any = None
        for record in records:
            if field in record and record.get(field) is not None:
                sample = record[field]
                break
        wanted.setdefault(column_name(field), sql_type(field, sample))
    for column, kind in current.items():
        wanted.setdefault(column, kind)
    return wanted


def collect(records: List[Dict[str, Any]], city_context: str, seen_ids: set, seen_spots: set) -> Tuple[List[Dict[str, Any]], int]:
    """Valores prontos para gravar, deduplicados dentro dos proprios arquivos."""
    pending: List[Dict[str, Any]] = []
    skipped = 0
    for record in records:
        values = record_values(record, city_context)
        if values is None:
            skipped += 1
            continue
        values["_spot"] = spot_key(str(values["name"]), float(values["lat"]), float(values["lng"]))
        place_id = str(values["googlePlaceId"])
        if place_id in seen_ids or values["_spot"] in seen_spots:
            skipped += 1
            continue
        seen_ids.add(place_id)
        seen_spots.add(values["_spot"])
        pending.append(values)
    return pending, skipped

def plan_statements(
    pending: List[Dict[str, Any]],
    known_ids: set,
    known_spots: Dict[Tuple[str, float, float], Dict[str, Any]],
) -> Tuple[List[Tuple[str, List[Any]]], List[str]]:
    """Decide, linha a linha: upsert (placeId conhecido), update por spot ou insert."""
    statements: List[Tuple[str, List[Any]]] = []
    kinds: List[str] = []
    index = spot_index(known_spots.items())
    for values in pending:
        if str(values["googlePlaceId"]) in known_ids:
            statements.append(upsert_statement(values))
            kinds.append("upsert")
            continue
        current_row = find_nearby_spot(values["_spot"], index)
        if current_row and str(current_row.get("googlePlaceId") or "") != str(values["googlePlaceId"]):
            # Mesmo lugar, outro googlePlaceId: atualiza a linha existente.
            statements.append(update_by_spot_statement(values, current_row))
            kinds.append("update")
            known_ids.add(str(values["googlePlaceId"]))
        else:
            statements.append(upsert_statement(values))
            kinds.append("insert")
            known_ids.add(str(values["googlePlaceId"]))
    return statements, kinds


def run_batch(store: CloudflareD1Store, pending: List[Dict[str, Any]], kinds: List[str], results: List[Dict[str, Any]]) -> Dict[str, int]:
    """Contabiliza inseridos / atualizados / inalterados / erros."""
    counters = {"inserted": 0, "updated": 0, "unchanged": 0, "errors": 0}
    for values, kind, result in zip(pending, kinds, results):
        if not result.get("success"):
            counters["errors"] += 1
            logger.error("D1 recusou %s: %s", values.get("name"), str(result.get("results"))[:200])
            continue
        changes = int((result.get("meta") or {}).get("changes") or 0)
        if kind == "insert" and changes:
            counters["inserted"] += 1
        elif changes:
            counters["updated"] += 1
        else:
            counters["unchanged"] += 1
    return counters


def sync(files: List[Path], city_context: str = "", dry_run: bool = False) -> Dict[str, Any]:
    """Le todos os arquivos e sincroniza com o D1 (upsert, criando colunas novas)."""
    stats: Dict[str, Any] = {"files": [], "records": 0, "skipped": 0, "columns": [],
                             "inserted": 0, "updated": 0, "unchanged": 0, "errors": 0, "total": None}
    all_records: List[Dict[str, Any]] = []
    seen_ids: set = set()
    seen_spots: set = set()
    pending: List[Dict[str, Any]] = []

    for path in files:
        records, ignored = load_records(path)
        stats["files"].append({"name": path.name, "records": len(records), "ignored": ignored})
        stats["records"] += len(records)
        stats["skipped"] += ignored
        all_records.extend(records)
        values, skipped = collect(records, city_context, seen_ids, seen_spots)
        stats["skipped"] += skipped
        pending.extend(values)

    print("Arquivos lidos:")
    for item in stats["files"]:
        print(f"  {item['name']}: {item['records']} lugares ({item['ignored']} ignorados)")
    print(f"\nTotal lido: {stats['records']} | a gravar: {len(pending)} | descartados: {stats['skipped']}")

    store = CloudflareD1Store.from_env()
    if not store.connect():
        raise D1RequestError("nao foi possivel conectar no D1")
    try:
        current = existing_columns(store)
        new_columns = {c: t for c, t in plan_columns(all_records, current).items() if c not in current}
        stats["columns"] = [f"{c} {t}" for c, t in new_columns.items()]
        if stats["columns"]:
            print("\nColunas novas a criar no D1:")
            for definition in stats["columns"]:
                print(f"  {definition}")
        if dry_run:
            print("\n(dry-run: nada foi gravado)")
            return stats

        created = ensure_columns(store, new_columns)
        if created:
            print(f"\nColunas criadas: {len(created)}")

        known_ids, known_spots = load_existing(store)
        statements, kinds = plan_statements(pending, known_ids, known_spots)
        stats.update(run_batch(store, pending, kinds, store.client.batch(statements)))
        stats["total"] = store.client.scalar(f'SELECT COUNT(*) AS c FROM "{TABLE}"')
    finally:
        store.client.close()
    return stats


QUOTA_HINTS = ("row read limit", "exceeded", "quota", "rate limit", "budget")


def is_quota_error(message: str) -> bool:
    """True quando o D1 recusou por cota/limite do plano (ex.: free tier)."""
    text = (message or "").lower()
    return any(hint in text for hint in QUOTA_HINTS)


def report_files(files: List[Path], city_context: str) -> Dict[str, Any]:
    """Le os arquivos e deduplica localmente, sem tocar no D1 (modo --plan)."""
    stats: Dict[str, Any] = {"files": [], "records": 0, "skipped": 0, "inserted": 0,
                             "updated": 0, "unchanged": 0, "errors": 0, "total": None}
    all_records: List[Dict[str, Any]] = []
    seen_ids: set = set()
    seen_spots: set = set()
    pending: List[Dict[str, Any]] = []
    for path in files:
        records, ignored = load_records(path)
        stats["files"].append({"name": path.name, "records": len(records), "ignored": ignored})
        stats["records"] += len(records)
        stats["skipped"] += ignored
        all_records.extend(records)
        values, skipped = collect(records, city_context, seen_ids, seen_spots)
        stats["skipped"] += skipped
        pending.extend(values)
    print("Arquivos lidos:")
    for item in stats["files"]:
        print(f"  {item['name']}: {item['records']} lugares ({item['ignored']} ignorados)")
    print(f"\nTotal lido: {stats['records']} | a gravar: {len(pending)} | descartados: {stats['skipped']}")
    campos = field_names(all_records)
    print(f"Campos detectados nos arquivos: {len(campos)}")
    print(f"Colunas candidatas a criacao: {', '.join(column_name(f) for f in campos)}")
    return stats


def main() -> int:
    parser = argparse.ArgumentParser(description="Sincroniza datasets do Google Maps com o D1 (ImportedPlace)")
    parser.add_argument("files", nargs="*", help="arquivos especificos (opcional)")
    parser.add_argument("--dir", default=str(Path.home() / "Downloads"), help="pasta dos datasets (padrao: ~/Downloads)")
    parser.add_argument("--pattern", default="dataset_*.json", help="glob dos datasets")
    parser.add_argument("--city-context", default="", help="ex.: Imperatriz-MA (inferido do registro se vazio)")
    parser.add_argument("--dry-run", action="store_true", help="le e mostra o plano, sem gravar")
    parser.add_argument("--plan", action="store_true", help="so le os arquivos; nao conecta no D1")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    files = discover_files(Path(args.dir), args.pattern, args.files)
    if not files:
        print(f"Nenhum arquivo {args.pattern} em {args.dir}", file=sys.stderr)
        return 1

    if args.plan:
        report_files(files, args.city_context)
        return 0

    try:
        stats = sync(files, args.city_context, args.dry_run)
    except D1RequestError as exc:
        print(f"Falha ao sincronizar com o D1: {exc}", file=sys.stderr)
        if is_quota_error(str(exc)):
            print("\nO D1 recusou por cota/limite do plano (row reads diarios). "
                  "Rode novamente apos o reset (meia-noite UTC) ou use um plano pago.\n"
                  "Para ver o que sera gravado sem tocar no D1: --plan", file=sys.stderr)
        return 1

    print(f"\nNovos: {stats['inserted']} | atualizados: {stats['updated']} | "
          f"inalterados: {stats['unchanged']} | erros: {stats['errors']}")
    print(f"Total em ImportedPlace: {stats['total']}")
    return 0 if stats["errors"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
