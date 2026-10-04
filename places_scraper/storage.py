#!/usr/bin/env python3
"""Fabrica de destinos de gravacao do places_scraper.

PLACES_STORAGE=cloudflare|postgres|both (env `PLACES_STORAGE` ou flag --storage):
- cloudflare: grava direto no D1 remoto (ver cloudflare_d1.py);
- postgres: mantem o comportamento antigo (DATABASE_URL local);
- both: grava nos dois (transicao); o Cloudflare e a fonte dos contadores.
"""

import logging
import os
from typing import Any, Optional

logger = logging.getLogger(__name__)

VALID_STORAGES = ("cloudflare", "postgres", "both")
STORAGE_LABELS = {
    "cloudflare": "Cloudflare D1 (remoto)",
    "postgres": "PostgreSQL (local)",
    "both": "Cloudflare D1 + PostgreSQL",
}


def normalize_storage(value: Optional[str] = None) -> str:
    """Resolve o destino: flag/arg > PLACES_STORAGE > presenca das vars do D1."""
    choice = (value or "").strip().lower()
    if not choice:
        choice = os.getenv("PLACES_STORAGE", "").strip().lower()
    if not choice:
        has_d1 = bool(os.getenv("CLOUDFLARE_ACCOUNT_ID", "").strip()
                      and os.getenv("CLOUDFLARE_D1_DATABASE_ID", "").strip())
        choice = "cloudflare" if has_d1 else "postgres"
    if choice not in VALID_STORAGES:
        raise ValueError(
            f"Destino invalido: {choice!r}. Use um de: {', '.join(VALID_STORAGES)}"
        )
    return choice


def describe_store(store: Any) -> str:
    if hasattr(store, "describe"):
        return store.describe()
    return "PostgreSQL (DATABASE_URL do .env)"


class DualStore:
    """Grava em dois destinos; o Cloudflare e a referencia dos contadores."""

    kind = "both"

    def __init__(self, stores):
        self.stores = list(stores)
        if not self.stores:
            raise ValueError("DualStore precisa de pelo menos um destino")

    @property
    def primary(self):
        for store in self.stores:
            if getattr(store, "kind", "") == "cloudflare":
                return store
        return self.stores[0]

    @property
    def totals(self):
        primary = self.primary
        if getattr(primary, "kind", "") == "cloudflare":
            return getattr(primary, "totals", None) if getattr(primary, "connected", False) else None
        return None

    def describe(self) -> str:
        return " + ".join(describe_store(store) for store in self.stores)

    def connect(self) -> bool:
        connected = True
        for store in self.stores:
            if not store.connect():
                connected = False
        return connected

    def ensure_schema(self):
        for store in self.stores:
            store.ensure_schema()

    def upsert_place(self, place, city_context: str) -> str:
        outcomes = []
        for store in self.stores:
            try:
                outcomes.append(store.upsert_place(place, city_context))
            except Exception as exc:  # um destino nao derruba o outro
                logger.error("Destino %s falhou em %s: %s",
                             describe_store(store), place.name, exc)
                outcomes.append("error")
        if "saved" in outcomes:
            return "saved"
        if "duplicate" in outcomes:
            return "duplicate"
        return "error"

    def count_places(self, city_context: str) -> int:
        return self.primary.count_places(city_context)

    def disconnect(self):
        for store in self.stores:
            try:
                store.disconnect()
            except Exception as exc:
                logger.warning("Falha ao fechar destino %s: %s",
                               describe_store(store), exc)


def create_store(storage: str, db_url: str, postgres_factory):
    """Instancia o destino escolhido.

    `postgres_factory` e o DatabaseManager definido no entrypoint (GUI/CLI).
    """
    choice = normalize_storage(storage)
    if choice == "postgres":
        return postgres_factory(db_url)

    from cloudflare_d1 import CloudflareD1Store

    if choice == "cloudflare":
        return CloudflareD1Store.from_env()

    return DualStore([postgres_factory(db_url), CloudflareD1Store.from_env()])
