#!/usr/bin/env python3
"""economy.py - Trava de orcamento + economia para o Places Scraper.

Impede extrapolar a cota gratuita (~US$ 200/mes) e barateia cada chamada:
BudgetGuard (contador persistente por SKU/mes), pre-flight, cache de
bounds, field masks Essentials(barato)/Full(caro), progresso persistente.
"""
import json
import os
from dataclasses import dataclass
from datetime import datetime
from typing import Dict, Optional, Tuple

PRICE_USD = {
    "geocode": 0.005,
    "nearby_essentials": 0.005,
    "nearby_pro": 0.035,
    "nearby_enterprise": 0.035,
    "text_search": 0.035,
}

FIELD_MASK_ESSENTIALS = (
    "places.id,places.displayName,places.formattedAddress,"
    "places.location,places.types"
)
FIELD_MASK_FULL = (
    "places.id,places.displayName,places.formattedAddress,"
    "places.location,places.types,places.nationalPhoneNumber,"
    "places.websiteUri,places.regularOpeningHours,"
    "places.rating,places.userRatingCount"
)

MONTHLY_FREE_CREDIT_USD = 200.0


class BudgetExceeded(RuntimeError):
    """Levantado quando qualquer teto seria estourado (nada foi gasto)."""
@dataclass
class BudgetConfig:
    monthly_budget_usd: float = 150.0
    max_requests_per_run: int = 200
    max_cells: int = 200
    max_categories: int = 5
    allow_text_search: bool = False
    detail_mode: str = "essentials"

    @classmethod
    def from_env(cls) -> "BudgetConfig":
        g = os.getenv
        mode = g("SCRAPER_DETAIL_MODE", "essentials").lower()
        if mode not in ("essentials", "full"):
            mode = "essentials"
        return cls(
            monthly_budget_usd=float(g("SCRAPER_MONTHLY_BUDGET_USD", "150")),
            max_requests_per_run=int(g("SCRAPER_MAX_REQUESTS_PER_RUN", "200")),
            max_cells=int(g("SCRAPER_MAX_CELLS", "200")),
            max_categories=int(g("SCRAPER_MAX_CATEGORIES", "5")),
            allow_text_search=g("SCRAPER_ALLOW_TEXT_SEARCH", "false").lower() == "true",
            detail_mode=mode,
        )


class BudgetGuard:
    """Trava de orcamento persistente por mes."""

    def __init__(self, state_path: str, config: BudgetConfig):
        self.state_path = state_path
        self.config = config
        self.state = self._load()

    def _month(self) -> str:
        return datetime.now().strftime("%Y-%m")

    def _fresh(self) -> Dict:
        return {"month": self._month(),
                "usage": {k: 0 for k in PRICE_USD},
                "estimated_usd": 0.0}

    def _load(self) -> Dict:
        try:
            with open(self.state_path, "r", encoding="utf-8") as f:
                data = json.load(f)
            if data.get("month") != self._month():
                return self._fresh()
            data.setdefault("usage", {k: 0 for k in PRICE_USD})
            data.setdefault("estimated_usd", 0.0)
            return data
        except (FileNotFoundError, json.JSONDecodeError, KeyError):
            return self._fresh()

    def _save(self):
        tmp = self.state_path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self.state, f, indent=2)
        os.replace(tmp, self.state_path)

    def sku_for_detail(self, detail_mode: str) -> str:
        if detail_mode == "full":
            return "nearby_enterprise"
        return "nearby_essentials"

    def spent_usd(self) -> float:
        return float(self.state.get("estimated_usd", 0.0))

    def remaining_usd(self) -> float:
        return max(0.0, self.config.monthly_budget_usd - self.spent_usd())

    def requests_used(self) -> int:
        return sum(int(v) for v in self.state["usage"].values())

    def check_and_debit(self, sku: str, n: int = 1):
        cost = PRICE_USD[sku] * n
        if self.spent_usd() + cost > self.config.monthly_budget_usd:
            raise BudgetExceeded(
                "Bloqueio de orcamento: %s x%d (US$ %.3f) estouraria o teto "
                "mensal de US$ %.2f (usado: US$ %.2f). Abortando SEM gastar."
                % (sku, n, cost, self.config.monthly_budget_usd, self.spent_usd())
            )
        self.state["usage"][sku] = int(self.state["usage"].get(sku, 0)) + n
        self.state["estimated_usd"] = round(self.spent_usd() + cost, 4)
        self._save()

    def preflight(self, cells: int, categories: int = 1,
                  detail_mode: str = "essentials",
                  include_geocode: bool = True):
        sku = self.sku_for_detail(detail_mode)
        reqs = cells * categories + (1 if include_geocode else 0)
        usd = cells * categories * PRICE_USD[sku]
        if include_geocode:
            usd += PRICE_USD["geocode"]
        problems = []
        if cells > self.config.max_cells:
            problems.append("celulas %d > teto %d" % (cells, self.config.max_cells))
        if categories > self.config.max_categories:
            problems.append("categorias %d > teto %d" % (categories, self.config.max_categories))
        if reqs > self.config.max_requests_per_run:
            problems.append("reqs %d > teto por run %d" % (reqs, self.config.max_requests_per_run))
        if self.spent_usd() + usd > self.config.monthly_budget_usd:
            problems.append("custo US$ %.2f + usado US$ %.2f > teto US$ %.2f"
                            % (usd, self.spent_usd(), self.config.monthly_budget_usd))
        if problems:
            raise BudgetExceeded(
                "Pre-flight BLOQUEADO (nada foi gasto): " + "; ".join(problems)
                + ". Reduza celulas/categorias, use --dry-run, ou ajuste o .env."
            )
        return reqs, round(usd, 4)

    def summary(self) -> str:
        return ("Orcamento %s: US$ %.2f / US$ %.2f | reqs: %d | uso: %s"
                % (self.state["month"], self.spent_usd(),
                   self.config.monthly_budget_usd, self.requests_used(),
                   self.state["usage"]))


class BoundsCache:
    """Cache de bounds por cidade: Geocoding pago 1x, depois R$ 0."""

    def __init__(self, path: str):
        self.path = path

    def _load_all(self) -> Dict:
        try:
            with open(self.path, "r", encoding="utf-8") as f:
                return json.load(f)
        except (FileNotFoundError, json.JSONDecodeError):
            return {}

    def _key(self, city: str, state: str) -> str:
        return "%s-%s" % (city.strip().lower(), state.strip().upper())

    def get(self, city: str, state: str) -> Optional[Dict]:
        return self._load_all().get(self._key(city, state))

    def put(self, city: str, state: str, bounds: Dict):
        all_b = self._load_all()
        all_b[self._key(city, state)] = bounds
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(all_b, f, indent=2)
        os.replace(tmp, self.path)


class ProgressStore:
    """Marca categorias concluidas para retomar sem repetir gasto."""

    def __init__(self, path: str):
        self.path = path

    def _load_all(self) -> Dict:
        try:
            with open(self.path, "r", encoding="utf-8") as f:
                return json.load(f)
        except (FileNotFoundError, json.JSONDecodeError):
            return {}

    def is_done(self, city_context: str, category: str) -> bool:
        return self._load_all().get(city_context, {}).get(category) == "done"

    def mark_done(self, city_context: str, category: str):
        all_p = self._load_all()
        all_p.setdefault(city_context, {})[category] = "done"
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(all_p, f, indent=2)
        os.replace(tmp, self.path)


def parse_bounds_arg(s: str):
    """--bounds 'min_lat,max_lat,min_lng,max_lng' (gratis, sem Geocoding)."""
    parts = [float(x.strip()) for x in s.split(",")]
    if len(parts) != 4:
        raise ValueError("Use --bounds 'min_lat,max_lat,min_lng,max_lng'")
    return parts[0], parts[1], parts[2], parts[3]
