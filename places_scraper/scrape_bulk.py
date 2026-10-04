#!/usr/bin/env python3
"""scrape_bulk.py - Varredura em grade de uma lista de tipos de lugar.

Economia: cada request cobre ate MAX_TYPES_PER_CALL tipos (limite do Google).
200 tipos viram 4 requests por celula em vez de 200. Os tipos ficam fixos na
pesquisa (nao no texto), entao nao ha Text Search e nao se paga o SKU caro.

Exemplos:
  ./venv/bin/python scrape_bulk.py --city Imperatriz --state MA --dry-run
  ./venv/bin/python scrape_bulk.py --city Imperatriz --state MA \\
      --cell-km 2.0 --max-per-cell 10 --delay 0.5 --yes
"""
import argparse
import json
import logging
import os
import sys
import time
from datetime import datetime, timezone

import requests
from dotenv import load_dotenv

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
load_dotenv(os.path.join(BASE_DIR, ".env"))
sys.path.insert(0, BASE_DIR)

from scraper_headless import (  # noqa: E402
    CityBounds, DatabaseManager, GridGenerator, GooglePlacesClient,
    EXCLUDED_NOISE_TYPES,
)
from storage import create_store, describe_store, normalize_storage  # noqa: E402
from economy import (  # noqa: E402
    BoundsCache, BudgetConfig, BudgetExceeded, BudgetGuard,
)

logging.basicConfig(level=logging.INFO,
                    format="%(asctime)s - %(levelname)s - %(message)s")
logger = logging.getLogger("scrape_bulk")

STATE_PATH = os.path.join(BASE_DIR, ".bulk_state.json")
UNSUPPORTED_PATH = os.path.join(BASE_DIR, ".unsupported_types.json")
TYPES_FILE = os.path.join(BASE_DIR, "place_types.txt")
# searchNearby aceita no maximo 50 includedTypes por request.
MAX_TYPES_PER_CALL = 50


def load_unsupported():
    """Tipos que o Google ja recusou. A API responde 400 para o lote inteiro,
    entao descobrir isso custa uma request por celula ate acertar a lista."""
    try:
        with open(UNSUPPORTED_PATH, encoding="utf-8") as f:
            return set(json.load(f))
    except (FileNotFoundError, json.JSONDecodeError):
        return set()


def save_unsupported(types):
    with open(UNSUPPORTED_PATH, "w", encoding="utf-8") as f:
        json.dump(sorted(types), f, indent=2)


def parse_unsupported(message: str):
    """Extrai os tipos do erro 'Unsupported types: a, b, c' do Google."""
    marker = "Unsupported types:"
    if marker not in message:
        return set()
    tail = message.split(marker, 1)[1]
    return {t.strip().strip('".') for t in tail.split(",") if t.strip().strip('".')}


def load_types(path=TYPES_FILE):
    """Le place_types.txt, deduplica e remove os agregadores ruidosos."""
    with open(path, encoding="utf-8") as f:
        raw = [l.strip() for l in f]
    types, seen = [], set()
    for t in raw:
        if not t or t.startswith("#") or t in seen or t in EXCLUDED_NOISE_TYPES:
            continue
        seen.add(t)
        types.append(t)
    return types


def chunk(seq, size):
    return [seq[i:i + size] for i in range(0, len(seq), size)]


def load_state():
    try:
        with open(STATE_PATH, encoding="utf-8") as f:
            return json.load(f)
    except (FileNotFoundError, json.JSONDecodeError):
        return {}


def save_state(state):
    tmp = STATE_PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2)
    os.replace(tmp, STATE_PATH)


def validate_types(types):
    """Falha cedo se algum tipo nao existe na API (seria descartado calado)."""
    valid = GooglePlacesClient.VALID_INCLUDED_TYPES
    unknown = [t for t in types if t not in valid]
    return unknown


def plan(n_cells, n_batches, mode="essentials"):
    """Contas do pre-flight. Mesma formula de preco do economy.py."""
    unit = 0.035 if mode == "full" else 0.005
    reqs = n_cells * n_batches
    return reqs, round(reqs * unit, 4), unit


def confirm(msg):
    if os.environ.get("SCRAPER_ASSUME_YES") == "1":
        return True
    return input(msg).strip().lower() in ("y", "yes", "s", "sim")


def parse_args():
    p = argparse.ArgumentParser(description="Varredura em grade de lista de tipos")
    p.add_argument("--city", required=True)
    p.add_argument("--state", required=True)
    p.add_argument("--types-file", default=TYPES_FILE)
    p.add_argument("--cell-km", type=float, default=2.0)
    p.add_argument("--delay", type=float, default=0.5)
    p.add_argument("--max-per-cell", type=int, default=10,
                   help="Por chamada. Total por celula = este x lotes de tipos.")
    p.add_argument("--detail-mode", default="essentials",
                   choices=["essentials", "full"])
    p.add_argument("--max-cells", type=int, default=0, help="0 = todas")
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--yes", action="store_true")
    p.add_argument("--storage", default=None,
                   choices=["cloudflare", "postgres", "both"])
    p.add_argument("--resume", action="store_true",
                   help="Retoma do .bulk_state.json sem repetir celula feita")
    return p.parse_args()


def main():
    args = parse_args()
    api_key = os.getenv("GOOGLE_PLACES_API_KEY", "").strip()
    if not api_key:
        logger.error("GOOGLE_PLACES_API_KEY ausente no .env")
        return 1

    types = load_types(args.types_file)
    rejected = load_unsupported()
    if rejected:
        before = len(types)
        types = [t for t in types if t not in rejected]
        logger.info("Tipos ja recusados pelo Google antes: %d (ficaram %d)",
                    before - len(types), len(types))
    unknown = validate_types(types)
    if unknown:
        logger.error("Tipos fora da tabela oficial do Google: %s", " ".join(unknown))
        logger.error("Corrija place_types.txt antes de rodar (seriam ignorados).")
        return 2
    if not types:
        logger.error("place_types.txt ficou vazio")
        return 2

    batches = chunk(types, MAX_TYPES_PER_CALL)
    cache = BoundsCache(os.path.join(BASE_DIR, ".bounds_cache.json"))
    bounds = cache.get(args.city, args.state)
    if not bounds:
        logger.error("Sem cache de bounds para %s-%s. Rode 1x com --bounds "
                     "'min_lat,max_lat,min_lng,max_lng' (gratis). Nada foi gasto.",
                     args.city, args.state)
        return 2
    b = CityBounds(name=args.city, state=args.state.upper(), **bounds)
    cells = GridGenerator().generate_grid(b, args.cell_km)
    if args.max_cells:
        cells = cells[:args.max_cells]

    state = load_state() if args.resume else {}
    run_key = f"{args.city}-{args.state.upper()}|{args.cell_km}km|{len(types)}t"
    done_cells = set(state.get(run_key, []))
    pending = [c for c in cells if c.cell_id not in done_cells]
    per_call = min(args.max_per_cell, 20)
    reqs, usd, unit = plan(len(pending), len(batches), args.detail_mode)

    logger.info("Tipos: %d em %d lotes de %d | celulas: %d (pendentes %d)",
                len(types), len(batches), MAX_TYPES_PER_CALL, len(cells), len(pending))
    logger.info("Por celula: %d requests x %d resultados = ate %d lugares",
                len(batches), per_call, len(batches) * per_call)
    logger.info("Custo: %d reqs x US$ %.3f = ~US$ %.3f", reqs, unit, usd)

    if args.dry_run:
        logger.info("DRY-RUN: nada chamado na API, nada salvo.")
        return 0
    if args.detail_mode == "full" and not args.yes:
        logger.error("detail_mode=full custa 7x mais. Use --yes para confirmar.")
        return 2
    if usd > 0 and not (args.yes or confirm(f"Confirmar? ~US$ {usd:.2f} [y/N] ")):
        logger.info("Cancelado. Nada foi gasto.")
        return 0

    budget = BudgetGuard(os.path.join(BASE_DIR, ".scraper_budget.json"),
                        BudgetConfig.from_env())
    logger.info(budget.summary())
    try:
        budget.preflight(len(pending), len(batches), args.detail_mode,
                         include_geocode=False)
    except BudgetExceeded as exc:
        logger.error(str(exc))
        return 1

    storage = normalize_storage(args.storage)
    db = create_store(storage, os.getenv("DATABASE_URL", ""), DatabaseManager)
    if not db.connect():
        logger.error("Falha ao conectar no destino")
        return 1
    db.ensure_schema()
    logger.info("Destino: %s", describe_store(db))

    client = GooglePlacesClient(api_key, budget=budget,
                                detail_mode=args.detail_mode)
    city_context = f"{args.city}-{args.state.upper()}"
    seen_ids, seen_spots = set(), set()
    stats = {"found": 0, "saved": 0, "duplicates": 0, "errors": 0}
    # Mesma conta do scraper_headless: raio da diagonal da celula.
    radius_m = args.cell_km * 1000 * 0.707

    for i, cell in enumerate(pending, 1):
        # Roda por indice: um 400 pode encolher a lista de tipos e mudar o
        # numero de lotes, entao o laco nao pode usar range(len(batches)).
        bi = 0
        while bi < len(batches):
            batch = batches[bi]
            try:
                places, token, bad_types = client.nearby_search(
                    lat=cell.center_lat, lng=cell.center_lng,
                    radius=radius_m, included_types=batch,
                    max_results=per_call,
                )
            except BudgetExceeded as exc:
                logger.error(str(exc))
                save_state(state)
                db.disconnect()
                return 1
            if bad_types:
                # Learning permanente: o Google recusa o lote inteiro, nao
                # apenas um tipo. Descarta e tenta de novo no mesmo ponto.
                rejected |= bad_types
                save_unsupported(rejected)
                kept = [t for t in types if t not in rejected]
                if not kept:
                    logger.error("Todos os tipos foram recusados. Abortando.")
                    save_state(state)
                    db.disconnect()
                    return 3
                logger.warning("Tipos novos recusados (total %d). Reagrupando "
                               "lotes; esta celula sera reprocessada no --resume.",
                               len(rejected))
                save_state(state)
                db.disconnect()
                logger.info("Rode de novo com --resume para continuar sem "
                            "gastar nos tipos ja descartados.")
                return 4
            if token:
                logger.info("  nextPageToken ignorado (paginacao = nova cobranca)")
            for pl in places:
                key = (" ".join(pl.name.lower().split()),
                       round(pl.lat, 3), round(pl.lng, 3))
                if pl.place_id:
                    if pl.place_id in seen_ids:
                        continue
                    seen_ids.add(pl.place_id)
                elif key in seen_spots:
                    continue
                else:
                    seen_spots.add(key)
                stats["found"] += 1
                try:
                    res = db.upsert_place(pl, city_context)
                    if res == "saved":
                        stats["saved"] += 1
                    elif res == "duplicate":
                        stats["duplicates"] += 1
                    else:
                        stats["errors"] += 1
                except Exception as exc:  # noqa: BLE001
                    stats["errors"] += 1
                    logger.error("Erro salvando %s: %s", pl.name, exc)
            logger.info("[%d/%d] lote %d/%d: %d salvos (total %d)",
                        i, len(pending), bi + 1, len(batches),
                        stats["saved"], stats["found"])
            bi += 1
            time.sleep(args.delay)

        done_cells.add(cell.cell_id)
        state[run_key] = sorted(done_cells)
        save_state(state)

    db.disconnect()
    logger.info("=== CONCLUIDO %s ===", city_context)
    logger.info("Encontrados: %d | Salvos: %d | Duplicados: %d | Erros: %d",
                stats["found"], stats["saved"], stats["duplicates"], stats["errors"])
    logger.info(budget.summary())
    return 0


if __name__ == "__main__":
    sys.exit(main())
