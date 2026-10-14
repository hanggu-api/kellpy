#!/usr/bin/env python3
"""Sincroniza TODO o conteudo da tabela `ImportedPlace` do Cloudflare D1 para o
Postgres da VPS (flowai_prod).

Fonte: banco Cloudflare D1 (Google Places). Destino: Postgres da VPS, mesma
tabela que o backend consome (googlePlaceId e' a chave unica).

Uso:
    python sync_d1_to_postgres.py             # sincroniza tudo
    python sync_d1_to_postgres.py --dry-run   # so o plano + contagem
    python sync_d1_to_postgres.py --limit 500 # teste com N linhas
"""

from __future__ import annotations

import argparse
import logging
import os
import sys
import time
import uuid
from typing import Any, Dict, List

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from dotenv import load_dotenv  # noqa: E402

load_dotenv()

import psycopg2  # noqa: E402
from cloudflare_d1 import CloudflareD1Store  # noqa: E402
from sync_datasets_to_d1 import (  # noqa: E402
    TABLE,
    column_name,
    field_names,
    plan_columns,
    plan_statements,
    spot_key,
    spot_index,
    upsert_statement,
)
from sync_datasets_to_postgres import (  # noqa: E402
    TABLE as PG_TABLE,
    connect,
    ensure_columns,
    existing_columns as pg_existing_columns,
    load_existing,
    write_all,
    postgres_type,
    coerce_values,
    is_connection_error,
)
from sync_datasets_to_postgres import (  # noqa: E402
    TABLE as PG_TABLE,
    connect,
    ensure_columns,
    existing_columns as pg_existing_columns,
    load_existing,
    write_all,
    postgres_type,
)

logger = logging.getLogger("sync_d1_to_postgres")

# Colunas do D1 que NAO sao colunas do backend e devem ser ignoradas (id eh
# gerado automaticamente com cuid(); as demais sao extras de coleta).
D1_IGNORED_COLUMNS = {"id", "street", "temporarilyClosed", "scrapedAt", "createdAt", "updatedAt"}

# Colunas que o backend consome (corte da tabela ImportedPlace no Postgres).
BACKEND_FIELDS = {
    "id", "googlePlaceId", "name", "address", "neighborhood", "city", "state",
    "postcode", "lat", "lng", "category", "phone", "website", "openingHours",
    "openNow", "source", "cityContext", "active",
}


def log(msg: str) -> None:
    print(f"[sync_d1_to_postgres] {msg}", flush=True)


def d1_columns(store: CloudflareD1Store) -> Dict[str, str]:
    """Colunas do D1 (PRAGMA table_info)."""
    result = store.client.query(f'PRAGMA table_info("{TABLE}")')
    rows = (result[0].get("results") if result else None) or []
    return {str(row.get("name")): str(row.get("type") or "TEXT") for row in rows if isinstance(row, dict)}


def fetch_all_from_d1(store: CloudflareD1Store, limit: int = 0) -> List[Dict[str, Any]]:
    """Busca todas as linhas do D1, paginavel (LIMIT 1000 por request)."""
    all_rows: List[Dict[str, Any]] = []
    offset = 0
    while True:
        sql = f'SELECT * FROM "{TABLE}" ORDER BY "googlePlaceId" LIMIT 1000 OFFSET {offset}'
        result = store.client.query(sql)
        rows = (result[0].get("results") if result else None) or []
        if not rows:
            break
        all_rows.extend(rows)
        if limit and len(all_rows) >= limit:
            all_rows = all_rows[:limit]
            break
        if len(rows) < 1000:
            break
        offset += 1000
    return all_rows


def d1_row_to_values(d1_row: Dict[str, Any], target_columns: Dict[str, str]) -> Dict[str, Any]:
    """Converte uma linha do D1 num dicionario de colunas do Postgres.

    A coluna `id` do D1 (rowid) nao vale para o backend: o backend gera o proprio
    cuid(). Campos extras do D1 (street, temporarilyClosed, scrapedAt, ...) sao
    ignorados quando nao existem no Postgres.
    """
    values: Dict[str, Any] = {}
    for column in target_columns:
        if column == "id":
            values[column] = uuid.uuid4().hex
            continue
        value = d1_row.get(column)
        if value is None and column in ("createdAt", "updatedAt"):
            value = time.strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
        if value is not None:
            values[column] = value
    return values


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Sincroniza o conteudo do Cloudflare D1 (ImportedPlace) para o "
                    "Postgres da VPS (flowai_prod)."
    )
    parser.add_argument("--dry-run", action="store_true",
                        help="so mostra o plano e a contagem, nao escreve no Postgres")
    parser.add_argument("--limit", type=int, default=0,
                        help="limita a quantidade de linhas lidas do D1 (teste)")
    parser.add_argument("--batch-size", type=int, default=200,
                        help="linhas por commit no Postgres")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")

    # ---------- 1. Leitura do D1 ------------------------------------------------
    store = CloudflareD1Store.from_env()
    if not store.connect():
        print("Nao foi possivel conectar ao Cloudflare D1", file=sys.stderr)
        return 1
    d1_cols = d1_columns(store)
    log(f"D1 conectado: {store.describe()}")
    log(f"Colunas do D1: {sorted(d1_cols)}")

    # ---------- 2. Leitura do Postgres da VPS -----------------------------------
    try:
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(f'SELECT COUNT(*) FROM "{TABLE}"')
                d1_total = cur.fetchone()[0]
    except Exception as exc:  # noqa: BLE001
        print(f"Erro ao conectar no Postgres da VPS: {exc}", file=sys.stderr)
        return 1

    log(f"Total em ImportedPlace (Postgres): {d1_total}")

    try:
        with connect() as conn:
            pg_cols = pg_existing_columns(conn)
    except Exception as exc:  # noqa: BLE001
        print(f"Erro ao conectar no Postgres da VPS: {exc}", file=sys.stderr)
        return 1
    log(f"Colunas do Postgres: {sorted(pg_cols)}")

    # Colunas do D1 que o backend nao tem -> serao ignoradas (nunca adicionadas).
    d1_only = sorted(set(d1_cols) - set(pg_cols) - D1_IGNORED_COLUMNS)
    if d1_only:
        log(f"Atencao: colunas do D1 ignoradas (nao existem no Postgres): {d1_only}")

    # Colunas a escrever: o corte da tabela do backend. `pg_cols` ja' vem com o
    # tipo do catalogo do Postgres (boolean, timestamp, ...), que e' o que o
    # `coerce_values` entende -- nao passar por `postgres_type` (so' traduz
    # tipos do D1 e viraria TEXT, quebrando boolean/timestamp).
    target_columns = dict(pg_cols)
    log(f"Colunas a escrever: {sorted(target_columns)}")

    if args.limit:
        log(f"Modo teste: apenas {args.limit} linhas")

    rows = fetch_all_from_d1(store, args.limit)
    log(f"Linhas lidas do D1: {len(rows)}")

    # ---------- 3. Geração dos valores ---------------------------------------
    pending: List[Dict[str, Any]] = []
    seen_ids: set = set()
    for d1_row in rows:
        place_id = str(d1_row.get("googlePlaceId") or "")
        if not place_id:
            log(f"  saltada (sem googlePlaceId): {d1_row.get('name')}")
            continue
        if place_id in seen_ids:
            continue
        seen_ids.add(place_id)
        values = d1_row_to_values(d1_row, target_columns)
        if not values:
            log(f"  saltada (sem valores): {d1_row.get('name')}")
            continue
        values["_spot"] = spot_key(str(values.get("name") or ""),
                                   float(values.get("lat") or 0.0),
                                   float(values.get("lng") or 0.0))
        pending.append(coerce_values(values, target_columns))

    if not pending:
        log("Nenhuma linha pronta para gravar.")
        return 0

    # ---------- 4. Colunas extras no Postgres ---------------------------------
    try:
        with connect() as conn:
            created = ensure_columns(conn, target_columns)
        if created:
            log(f"Colunas criadas no Postgres: {created}")
    except Exception as exc:  # noqa: BLE001
        print(f"Falha ao garantir colunas no Postgres: {exc}", file=sys.stderr)
        return 1

    # ---------- 5. O que ja existe no banco ------------------------------------
    try:
        with connect() as conn:
            known_ids, known_spots = load_existing(conn)
        log(f"Ja no banco: {len(known_ids)} lugares")
    except Exception as exc:  # noqa: BLE001
        print(f"Falha ao ler o que ja existe no Postgres: {exc}", file=sys.stderr)
        return 1

    # ---------- 6. Decisao: inserir ou atualizar -------------------------------
    statements, kinds = plan_statements(pending, known_ids, known_spots)
    log(f"Decisao: {kinds.count('upsert')} upsert | {kinds.count('update')} update"
        f" | {kinds.count('insert')} insert")

    # ---------- 7. Escrita no Postgres -----------------------------------------
    if args.dry_run:
        log(f"(dry-run: {len(statements)} statements nao foram gravados)")
        return 0

    log("Escrevendo no Postgres (tunel SSH + commit por lote)...")
    t0 = time.time()
    stats = write_all(statements, args.batch_size)
    log(f"Terminou em {time.time() - t0:.1f}s")

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(f'SELECT COUNT(*) FROM "{TABLE}"')
            total = cur.fetchone()[0]
    log(f"\nNovos: {stats['inserted']} | atualizados: {stats['updated']} "
        f"| erros: {stats['errors']}")
    log(f"Total em ImportedPlace: {total}")
    return 0 if stats["errors"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
