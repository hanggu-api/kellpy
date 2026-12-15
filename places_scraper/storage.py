#!/usr/bin/env python3
"""Cloudflare D1 storage factory for the places scraper."""

import os
from typing import Any, Optional

VALID_STORAGES = ("cloudflare",)
STORAGE_LABELS = {"cloudflare": "Cloudflare D1"}


def normalize_storage(value: Optional[str] = None) -> str:
    """Resolve and validate the only supported storage target."""
    choice = (value or "").strip().lower()
    if not choice:
        choice = os.getenv("PLACES_STORAGE", "").strip().lower()
    if not choice:
        choice = "cloudflare"
    if choice not in VALID_STORAGES:
        raise ValueError(
            f"Destino invalido: {choice!r}. Use Cloudflare D1."
        )
    return choice


def describe_store(store: Any) -> str:
    if hasattr(store, "describe"):
        return store.describe()
    return "Cloudflare D1"


def create_store(storage: Optional[str] = None):
    normalize_storage(storage)

    from cloudflare_d1 import CloudflareD1Store

    return CloudflareD1Store.from_env()
