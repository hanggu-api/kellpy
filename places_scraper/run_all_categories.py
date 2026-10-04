#!/usr/bin/env python3
"""
Multi-category scraper runner - economico, com trava de orcamento.
"""

import argparse
import os
import sys
import time
import logging
from dotenv import load_dotenv

load_dotenv()

# Add current dir to path for imports
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from scraper_headless import GridGenerator, CityBounds, scrape_city
from economy import (BoundsCache, BudgetConfig, BudgetExceeded, BudgetGuard,
                     ProgressStore, parse_bounds_arg)
from storage import normalize_storage

# Configurar logging
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s - %(levelname)s - %(message)s",
    handlers=[
        logging.FileHandler("scraper_multi.log"),
        logging.StreamHandler()
    ]
)
logger = logging.getLogger(__name__)

# Categorias a processar (ordem: food primeiro para iFood, depois outras)
CATEGORIES = [
    "food",           # Restaurantes, delivery, lanchonetes
    "pharmacy",       # Farmácias
    "hospital",       # Hospitais
    "doctor",         # Médicos/clínicas
    "dentist",        # Dentistas
    "veterinary_care", # Veterinários
    "school",         # Escolas
    "university",     # Universidades
    "gym",            # Academias
    "beauty_salon",   # Salões de beleza
    "shopping_mall",  # Shoppings
    "supermarket",    # Supermercados
    "gas_station",    # Postos de gasolina
    "bank",           # Bancos
    "atm",            # Caixas eletrônicos
    "park",           # Parques
    "museum",         # Museus
    "church",         # Igrejas
    "lodging",        # Hotéis/pousadas
    "car_repair",     # Oficinas
    "car_wash",       # Lava-rápidos
    "electrician",    # Eletricistas
    "plumber",        # Encanadores
    "lawyer",         # Advogados
    "accounting",     # Contadores
    "real_estate_agency", # Imobiliárias
]

CITY = "Imperatriz"
STATE = "MA"
CELL_KM = 2.0          # economico: 36 celulas em Imperatriz (vs 132 com 1.0)
DELAY = 0.3
MAX_PER_CELL = 10      # economico
DELAY_BETWEEN_CATEGORIES = 3  # segundos (pedido: 3s entre cada consulta)


def main():
    ap = argparse.ArgumentParser(description="Multi-category scraper economico")
    ap.add_argument("--only", default=None,
                    help="So estas categorias, ex: --only food,pharmacy")
    ap.add_argument("--dry-run", action="store_true",
                    help="So estima, NAO chama a API")
    ap.add_argument("--detail-mode", default=None, choices=["essentials", "full"],
                    help="Padrao: SCRAPER_DETAIL_MODE do .env (essentials)")
    ap.add_argument("--bounds", default=None,
                    help="Limites manuais 'min_lat,max_lat,min_lng,max_lng' (gratis)")
    ap.add_argument("--reset-progress", action="store_true",
                    help="Ignora .scraper_progress.json e refaz tudo")
    ap.add_argument("--yes", action="store_true",
                    help="Pula confirmacao do modo full")
    ap.add_argument("--storage", default=None,
                    choices=["cloudflare", "postgres", "both"],
                    help="Destino: cloudflare=D1 remoto, postgres=local, "
                         "both=os dois (padrao: PLACES_STORAGE do .env)")
    args = ap.parse_args()

    api_key = os.getenv("GOOGLE_PLACES_API_KEY")
    db_url = os.getenv("DATABASE_URL")

    if not api_key:
        logger.error("GOOGLE_PLACES_API_KEY deve estar no .env")
        sys.exit(1)
    try:
        storage = normalize_storage(args.storage)
    except ValueError as exc:
        logger.error(str(exc))
        sys.exit(1)
    if storage in ("postgres", "both") and not db_url and not args.dry_run:
        logger.error("DATABASE_URL deve estar no .env (ou use --dry-run)")
        sys.exit(1)

    base = os.path.dirname(os.path.abspath(__file__))
    budget = BudgetGuard(os.path.join(base, ".scraper_budget.json"),
                         BudgetConfig.from_env())
    cache = BoundsCache(os.path.join(base, ".bounds_cache.json"))
    progress = ProgressStore(os.path.join(base, ".scraper_progress.json"))
    detail_mode = args.detail_mode or budget.config.detail_mode
    bounds_override = parse_bounds_arg(args.bounds) if args.bounds else None

    cats = CATEGORIES
    if args.only:
        wanted = [c.strip() for c in args.only.split(",") if c.strip()]
        cats = [c for c in CATEGORIES if c in wanted] or wanted

    sample = CityBounds(name=CITY, state=STATE, min_lat=-5.572119,
                        max_lat=-5.465800, min_lng=-47.525374,
                        max_lng=-47.430214)
    cached = cache.get(CITY, STATE) is not None or bounds_override is not None
    if bounds_override:
        mn_la, mx_la, mn_ln, mx_ln = bounds_override
        sample = CityBounds(name=CITY, state=STATE, min_lat=mn_la,
                            max_lat=mx_la, min_lng=mn_ln, max_lng=mx_ln)
        cached = True
    elif cache.get(CITY, STATE):
        hit = cache.get(CITY, STATE)
        sample = CityBounds(name=CITY, state=STATE, **hit)
        cached = True
    cells = GridGenerator().generate_grid(sample, CELL_KM)
    try:
        reqs, usd = budget.preflight(len(cells), len(cats), detail_mode,
                                     include_geocode=not cached)
    except BudgetExceeded as e:
        logger.error(str(e))
        sys.exit(3)
    logger.info("=== INICIANDO MULTI-CATEGORY SCRAPER (economico) ===")
    logger.info("Cidade: %s-%s | modo=%s | dry_run=%s",
                CITY, STATE, detail_mode, args.dry_run)
    logger.info("Categorias: %d | celulas/cat: %d | reqs: %d | ~US$ %.3f",
                len(cats), len(cells), reqs, usd)
    logger.info(budget.summary())
    if detail_mode == "full" and not args.yes and not args.dry_run:
        logger.error("detail_mode=full usa SKU Enterprise (caro). "
                     "Rode com --yes ou use essentials.")
        sys.exit(2)
    logger.info(f"Delay entre categorias: {DELAY_BETWEEN_CATEGORIES}s")

    total_errors = 0
    city_context = f"{CITY}-{STATE}"

    for i, category in enumerate(cats, 1):
        if not args.reset_progress and progress.is_done(city_context, category):
            logger.info(f"[{i}/{len(cats)}] {category}: ja concluida (pulando, R$ 0)")
            continue
        logger.info(f"\n{'='*60}")
        logger.info(f"[{i}/{len(cats)}] Categoria: {category}")
        logger.info(f"{'='*60}")

        try:
            success = scrape_city(
                api_key=api_key,
                db_url=db_url or "",
                city=CITY,
                state=STATE,
                category=category,
                cell_km=CELL_KM,
                delay=DELAY,
                max_per_cell=MAX_PER_CELL,
                detail_mode=detail_mode,
                dry_run=args.dry_run,
                budget=budget,
                bounds_override=bounds_override,
                storage=storage,
            )
            if success:
                logger.info(f"Categoria {category} concluida com sucesso")
                if not args.dry_run:
                    progress.mark_done(city_context, category)
            else:
                logger.error(f"Categoria {category} falhou/bloqueada por orcamento")
                total_errors += 1
                break
        except BudgetExceeded as e:
            logger.error(f"Bloqueio de orcamento em {category}: {e}")
            total_errors += 1
            break
        except KeyboardInterrupt:
            logger.warning("Interrompido pelo usuário")
            break
        except Exception as e:
            logger.error(f"Erro na categoria {category}: {e}")
            total_errors += 1

        if i < len(cats):
            logger.info(f"Aguardando {DELAY_BETWEEN_CATEGORIES}s antes da proxima...")
            time.sleep(DELAY_BETWEEN_CATEGORIES)

    logger.info(f"\n{'='*60}")
    logger.info("=== FINALIZADO ===")
    logger.info(f"Categorias processadas: {len(cats)}")
    logger.info(f"Categorias com erro: {total_errors}")
    logger.info(budget.summary())
    logger.info(f"{'='*60}")


if __name__ == "__main__":
    main()