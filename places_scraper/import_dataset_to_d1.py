#!/usr/bin/env python3
"""Importa o dataset do crawler do Google Places para a tabela ImportedPlace do D1.

Uso:
    python import_dataset_to_d1.py <dataset.json> [--dry-run] [--city-context Imperatriz-MA]

O arquivo e um JSON array do crawler com os campos do Google Places.
Mapeamento para as colunas de backend/migrations/0001_initial_schema.sql:

    title                -> name
    placeId              -> googlePlaceId  (chave de dedup, indice unico)
    address              -> address
    neighborhood         -> neighborhood
    city / state         -> city / state   ("Maranhao" -> "MA")
    postalCode           -> postcode
    location             -> lat / lng
    categoryName         -> category       (rotulo pt-BR -> slug usado pelo backend)
    phone / website      -> phone / website
    openingHours[]       -> openingHours   ("dia: horas; ...")
    wasOpenAtScrapeTime  -> openNow
    permanentlyClosed    -> active = 0

Regras:
- `ON CONFLICT("googlePlaceId") DO UPDATE`: reexecutar atualiza em vez de duplicar;
- lugares sem placeId recebem um id derivado estavel ("geo:<hash>") do par
  (nome, lat, lng), preservando o indice unico e o dedup;
- escrita em lotes via D1RestClient (mesmos limites/retries de cloudflare_d1.py).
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
from typing import Any, Dict, List, Optional, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from dotenv import load_dotenv  # noqa: E402

load_dotenv()

from cloudflare_d1 import CloudflareD1Store, D1RequestError  # noqa: E402

logger = logging.getLogger("import_dataset_to_d1")

# Mesma tabela/contrato do backend e do places_scraper (cloudflare_d1.py).
UPSERT_PLACE_SQL = (
    'INSERT INTO "ImportedPlace" ('
    '"id","googlePlaceId","name","address","neighborhood","city","state","postcode",'
    '"lat","lng","category","phone","website","openingHours","openNow",'
    '"source","cityContext","active","createdAt","updatedAt"'
    ") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) "
    'ON CONFLICT("googlePlaceId") DO UPDATE SET '
    '"name"=excluded."name","address"=excluded."address",'
    '"neighborhood"=excluded."neighborhood","city"=excluded."city",'
    '"state"=excluded."state","postcode"=excluded."postcode",'
    '"lat"=excluded."lat","lng"=excluded."lng","category"=excluded."category",'
    '"phone"=excluded."phone","website"=excluded."website",'
    '"openingHours"=excluded."openingHours","openNow"=excluded."openNow",'
    '"active"=excluded."active","updatedAt"=excluded."updatedAt"'
)

SOURCE = "crawler_google_places"

# Mesmo lugar coletado em buscas diferentes pode voltar com outro googlePlaceId.
# Nesse caso atualizamos a linha existente (por nome normalizado + coordenada) em vez
# de criar um segundo registro do mesmo estabelecimento.
UPDATE_BY_SPOT_SQL = (
    'UPDATE "ImportedPlace" SET '
    '"googlePlaceId"=?, "name"=?, "address"=?, "neighborhood"=?, "city"=?, "state"=?,'
    '"postcode"=?, "lat"=?, "lng"=?, "category"=?, "phone"=?, "website"=?,'
    '"openingHours"=?, "openNow"=?, "active"=?, "updatedAt"=? '
    'WHERE lower(trim("name"))=? AND round("lat",6)=? AND round("lng",6)=? '
    'AND "googlePlaceId" IS NOT ?'
)

LOAD_KEYS_SQL = 'SELECT "googlePlaceId","name","lat","lng" FROM "ImportedPlace"'


# Slugs ja consumidos pelo backend (worker.ts: /search/catalog, /food/nearby).
CATEGORY_SLUGS = {
    # alimentacao
    "restaurante": "restaurant", "restaurante brasileiro": "restaurant",
    "restaurante mineiro": "restaurant", "restaurante de frango": "restaurant",
    "restaurante de frutos do mar": "restaurant",
    "restaurante de almoço": "restaurant", "restaurante self-service": "restaurant",
    "restaurante familiar": "restaurant", "restaurante de café da manhã": "restaurant",
    "restaurante italiano": "restaurant",
    "restaurante especializado em fish and chips": "restaurant",
    "bar e restaurante de ostras": "restaurant", "churrascaria": "restaurant",
    "lanchonete": "fast_food", "delivery": "fast_food", "sanduicheria": "fast_food",
    "restaurante fast-food": "fast_food", "hamburgueria": "burger",
    "delivery de pizza": "pizza", "pizzaria": "pizza", "pizzeria": "pizza",
    "bar de cervejas": "pub", "lounge bar": "pub",
    "espresso bar": "cafe", "cafeteria": "cafe", "café": "cafe",
    "padaria": "bakery", "padaria atacadista": "bakery", "confeitaria": "bakery",
    "doceria": "bakery", "pastelaria brasileira": "bakery", "loja de bolos": "bakery",
    "loja de donuts": "bakery", "loja de biscoitos": "bakery",
    "loja de bagels": "bakery", "creperia": "bakery",
    "sorveteria": "ice_cream", "buffet de doces e sobremesas": "ice_cream",
    "loja de açaí": "acai", "diner": "restaurant",
    # mercado e varejo
    "supermercado": "supermarket", "mercado": "supermarket",
    "mercado de produtos agrícolas": "grocery", "verdureiro": "grocery",
    "mercearia coreana": "grocery", "atacadista": "grocery", "armazém": "grocery",
    "loja": "store", "loja de variedades": "store", "loja de departamento": "store",
    "atacadista de medicamentos": "store",
    "distribuidora de produtos farmacêuticos": "store",
    "fornecedor de artigos hospitalares": "store",
    "loja de material hidráulico": "store", "loja de produtos naturais": "store",
    "loja de produtos ortopédicos": "store",
    "loja de comidas naturais": "grocery", "loja de comidas natural": "grocery",
    "loja de alimentos congelados": "grocery", "loja de alimentos orgânicos": "grocery",
    "laticínios": "grocery", "delicatessen": "grocery", "loja de queijos": "grocery",
    "loja de roupa": "clothing",
    # saude
    "farmácia": "pharmacy", "drogaria": "pharmacy",
    "empresa farmacêutica": "pharmacy",
    "hospital": "hospital", "hospital público": "hospital", "hospital geral": "hospital",
    "hospital especializado": "hospital", "hospital particular": "hospital",
    "departamento hospitalar": "hospital", "serviço de ambulância": "hospital",
    "hospital veterinário": "veterinary_care", "veterinário": "veterinary_care",
    "centro médico": "clinic", "clínica especializada": "clinic",
    "clínica de fisioterapia": "clinic", "consultório médico": "clinic",
    "centro de diagnóstico médico por imagem": "clinic",
    "centro de tratamento de câncer": "clinic", "endoscopista": "clinic",
    "maternidade": "clinic", "laboratório": "clinic",
    "saúde e segurança ocupacional": "clinic",
    "serviço de encaminhamento médico": "clinic",
    "médico": "doctor", "urologista": "doctor",
    # beleza
    "salão de beleza": "nail_salon", "salão de sobrancelhas": "nail_salon",
    "manicure": "nail_salon", "studio de cílios": "nail_salon",
    "cabeleireiro": "hair_care", "barbearia": "hair_care",
    "depilação": "beauty", "serviço de depilação a laser": "beauty",
    "serviço de depilação a cera": "beauty", "esteticista": "beauty",
    "designer de interiores": "interior_design",
    # automobilismo
    "oficina mecânica": "auto_repair", "oficina mecânica de motos": "auto_repair",
    "mecânica para carros": "auto_repair", "mecânico": "auto_repair",
    "oficina de caminhões": "auto_repair", "oficina de máquinas": "auto_repair",
    "oficina de carroceria": "auto_repair", "serviços de usinagem automotiva": "auto_repair",
    "serviço de alinhamento e balanceamento": "auto_repair",
    "serviço de conserto de motor a diesel": "auto_repair",
    "serviço de ar condicionado automotivo": "auto_repair",
    "funilaria": "auto_repair", "pintura automotiva": "auto_repair",
    "borracharia": "tire_shop", "comércio de pneu": "tire_shop",
    "loja de autopeças": "auto_parts_store",
    "loja de peças para motocicletas": "auto_parts_store",
    "fornecedor de peças de caminhão": "auto_parts_store",
    "loja de suspensões de automóveis": "auto_parts_store",
    "caixa eletrônico": "atm", "bicicletaria": "bicycle_store",
    "posto de combustível": "gas_station",
    # outros
    "apartamentos": "condominium_complex",
    "complexo de condomínio": "condominium_complex",
    "desenvolvimento de moradias": "real_estate_agency",
    "escritório da empresa": "office", "fabricante": "manufacturer",
    "serviço de distribuição": "delivery_service",
    "associação / organização": "non_profit_organization",
}

STATE_SLUGS = {
    "maranhão": "MA", "maranhao": "MA", "ma": "MA",
    "paraná": "PR", "parana": "PR", "pr": "PR",
    "são paulo": "SP", "sao paulo": "SP", "sp": "SP",
}

SPACES = re.compile(r"[\s\u00a0]+")



def strip_accents(value: str) -> str:
    """'Mecânica' -> 'mecanica'. Usado so para casar slugs e nomes de estado."""
    normalized = unicodedata.normalize("NFD", value)
    return "".join(ch for ch in normalized if unicodedata.category(ch) != "Mn")


def slugify(value: str) -> str:
    slug = SPACES.sub("_", strip_accents(value or "").lower().replace("/", " ").strip())
    return re.sub(r"_+", "_", slug).strip("_")[:100] or "imported"


def state_slug(state: Any) -> Optional[str]:
    return STATE_SLUGS.get(strip_accents(str(state or "")).lower())


def _normalize_map(mapping: Dict[str, str]) -> Dict[str, str]:
    """Chaves sem acento (o Google devolve pt-BR acentuado e sem acento)."""
    return {strip_accents(key).lower(): value for key, value in mapping.items()}


CATEGORY_SLUGS_NORM = _normalize_map(CATEGORY_SLUGS)


def category_slug(place: Dict[str, Any]) -> str:
    """Rotulo pt-BR do Google -> slug usado pelas queries de catalogo do backend."""
    label = str(place.get("categoryName") or "").strip()
    if not label:
        labels = place.get("categories") or []
        label = str(labels[0] or "").strip() if labels else ""
    key = strip_accents(label).lower().strip()
    if not key:
        return "imported"
    if key in CATEGORY_SLUGS_NORM:
        return CATEGORY_SLUGS_NORM[key]
    for name, slug in CATEGORY_SLUGS_NORM.items():
        if name in key or key in name:
            return slug
    return slugify(key)


def opening_hours_text(hours: Any) -> Optional[str]:
    """[{"day": "terça-feira", "hours": "11:00 to 14:30"}] -> "terça: 11:00 to 14:30; ..."."""
    if not isinstance(hours, list) or not hours:
        return None
    parts: List[str] = []
    for item in hours:
        if not isinstance(item, dict):
            continue
        day = str(item.get("day") or "").strip()
        window = str(item.get("hours") or "").strip()
        if not day and not window:
            continue
        parts.append(f"{day}: {window}" if window else day)
    return "; ".join(parts)[:300] or None


def clean(value: Any, limit: int) -> Optional[str]:
    text = str(value).strip() if value is not None else ""
    return text[:limit] or None


def coords(place: Dict[str, Any]) -> Tuple[Optional[float], Optional[float]]:
    location = place.get("location") or {}
    try:
        lat = float(location["lat"])
        lng = float(location["lng"])
    except (KeyError, TypeError, ValueError):
        return None, None
    if not (-90 <= lat <= 90) or not (-180 <= lng <= 180):
        return None, None
    return lat, lng



def build_row(place: Dict[str, Any], city_context: str, now: str) -> Optional[Dict[str, Any]]:
    """Converte um registro do crawler na tupla de INSERT/UPSERT (ou None se inválido)."""
    name = clean(place.get("title"), 300)
    lat, lng = coords(place)
    if not name or lat is None or lng is None:
        return None

    context = city_context or None
    city = clean(place.get("city"), 200) or (context.split("-")[0] if context else "Imperatriz")
    uf = state_slug(place.get("state")) or (context.split("-")[-1] if context else "MA")
    if not context:
        context = f"{city}-{uf}"
    open_now = place.get("wasOpenAtScrapeTime")

    return {
        "sql": UPSERT_PLACE_SQL,
        "params": [
            str(uuid.uuid4()),
            clean(place.get("placeId"), 200) or derived_place_id(name, lat, lng),
            name,
            clean(place.get("address"), 500) or f"{city} - {uf}, Brasil",
            clean(place.get("neighborhood"), 200),
            city,
            uf,
            clean(place.get("postalCode"), 20),
            lat,
            lng,
            category_slug(place),
            clean(place.get("phone"), 50),
            clean(place.get("website"), 500),
            opening_hours_text(place.get("openingHours")),
            None if open_now is None else (1 if open_now else 0),
            SOURCE,
            context,
            0 if place.get("permanentlyClosed") else 1,
            now,
            now,
        ],
        "name": name,
    }


def derived_place_id(name: str, lat: float, lng: float) -> str:
    """Id estavel para lugares sem placeId: 'geo:<hash>' (nunca colide com ChIJ...)."""
    fingerprint = f"{name.strip().lower()}|{lat:.6f}|{lng:.6f}"
    return "geo:" + hashlib.sha1(fingerprint.encode("utf-8")).hexdigest()[:24]


def load_dataset(path: Path) -> List[Dict[str, Any]]:
    with path.open(encoding="utf-8") as handle:
        data = json.load(handle)
    if isinstance(data, dict):
        data = data.get("data") or data.get("places") or data.get("results") or []
    if not isinstance(data, list):
        raise SystemExit(f"Formato inesperado no dataset: {type(data).__name__}")
    return [item for item in data if isinstance(item, dict)]


def build_rows(places: List[Dict[str, Any]], city_context: str) -> Tuple[List[Dict[str, Any]], int]:
    """Rows deduplicadas no proprio arquivo (por googlePlaceId e por nome+coordenada)."""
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


def spot_key(name: str, lat: float, lng: float) -> Tuple[str, float, float]:
    """Chave de dedup geografico: nome sem acento + coordenada com 6 casas."""
    return (strip_accents(name or "").strip().lower(), round(lat, 6), round(lng, 6))


def existing_spot_ids(store: CloudflareD1Store) -> Tuple[set, Dict[Tuple[str, float, float], str]]:
    """Chaves ja gravadas: (googlePlaceIds, {spot -> googlePlaceId})."""
    ids: set = set()
    spots: Dict[Tuple[str, float, float], str] = {}
    rows = (store.client.query(LOAD_KEYS_SQL)[0].get("results") or [])
    for row in rows:
        if not isinstance(row, dict):
            continue
        place_id = str(row.get("googlePlaceId") or "")
        if place_id:
            ids.add(place_id)
        try:
            spot = spot_key(str(row.get("name")), float(row.get("lat")), float(row.get("lng")))
        except (TypeError, ValueError):
            continue
        if place_id:
            spots.setdefault(spot, place_id)
    return ids, spots


def update_statement(row: Dict[str, Any], current_place_id: str) -> Tuple[str, List[Any]]:
    """UPDATE da linha ja existente (mesmo lugar, googlePlaceId diferente)."""
    params = row["params"]
    name, lat, lng = str(params[2]), params[8], params[9]
    return UPDATE_BY_SPOT_SQL, [
        params[1],  # novo googlePlaceId
        params[2], params[3], params[4], params[5], params[6], params[7], params[8], params[9],
        params[10], params[11], params[12], params[13], params[14], params[17], params[19],
        name.strip().lower(), round(float(lat), 6), round(float(lng), 6), current_place_id,
    ]


def save_rows(rows: List[Dict[str, Any]]) -> Tuple[int, int, int, int, Optional[int]]:
    """Grava em lotes. Retorna (inseridos, atualizados, inalterados, erros, total)."""
    store = CloudflareD1Store.from_env()
    if not store.connect():
        raise D1RequestError("nao foi possivel conectar no D1")
    store.ensure_schema()
    inserted = updated = unchanged = errors = 0
    try:
        known_ids, known_spots = existing_spot_ids(store)
        statements: List[Tuple[str, List[Any]]] = []
        kinds: List[str] = []
        for row in rows:
            place_id = str(row["params"][1])
            if place_id in known_ids:
                statements.append((row["sql"], row["params"]))
                kinds.append("upsert")  # ja existe: ON CONFLICT atualiza no lugar
                continue
            current = known_spots.get(row["spot"])
            if current and current != place_id:
                # Mesmo lugar com outro googlePlaceId: atualiza, nao duplica.
                statements.append(update_statement(row, current))
                kinds.append("update")
            else:
                statements.append((row["sql"], row["params"]))
                kinds.append("insert")

        for row, (sql, params), kind, result in zip(rows, statements, kinds, store.client.batch(statements)):
            if not result.get("success"):
                errors += 1
                logger.error("D1 recusou %s: %s", row["name"], str(result.get("results"))[:200])
                continue
            changes = int((result.get("meta") or {}).get("changes") or 0)
            if kind == "update":
                if changes:
                    updated += 1
                else:
                    unchanged += 1
            elif kind == "upsert":
                # placeId ja existia: a linha foi atualizada, nada foi criado.
                if changes:
                    updated += 1
                else:
                    unchanged += 1
            elif changes:
                inserted += 1
            else:
                unchanged += 1
        total = store.client.scalar('SELECT COUNT(*) AS c FROM "ImportedPlace"')
    finally:
        store.client.close()
    return inserted, updated, unchanged, errors, total


def main() -> int:
    parser = argparse.ArgumentParser(description="Importa o dataset do crawler para o D1 (ImportedPlace)")
    parser.add_argument("dataset", help="caminho do dataset JSON do crawler")
    parser.add_argument("--city-context", default="", help="ex.: Imperatriz-MA (inferido do registro se vazio)")
    parser.add_argument("--dry-run", action="store_true", help="so mostra o resumo, nao grava")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")

    path = Path(args.dataset).expanduser()
    if not path.is_file():
        raise SystemExit(f"Arquivo nao encontrado: {path}")

    places = load_dataset(path)
    rows, skipped = build_rows(places, args.city_context)
    by_category: Dict[str, int] = {}
    for row in rows:
        category = str(row["params"][10])
        by_category[category] = by_category.get(category, 0) + 1

    print(f"Dataset: {path}")
    print(f"Lugares: {len(places)} | validos: {len(rows)} | ignorados/duplicados: {skipped}")
    print("Top categorias:")
    for category, count in sorted(by_category.items(), key=lambda item: -item[1])[:15]:
        print(f"  {category}: {count}")
    if args.dry_run:
        print("\n(dry-run: nada foi gravado)")
        return 0

    try:
        inserted, updated, unchanged, errors, total = save_rows(rows)
    except D1RequestError as exc:
        print(f"Falha ao gravar no D1: {exc}", file=sys.stderr)
        return 1
    print(f"\nNovos: {inserted} | atualizados: {updated} | ja existentes: {unchanged} | erros: {errors}")
    print(f"Total em ImportedPlace: {total}")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
