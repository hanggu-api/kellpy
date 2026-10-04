#!/usr/bin/env python3
"""Grava lugares raspados direto no Cloudflare D1 (backend remoto) via REST API.

Endpoint oficial (D1 REST API):
    POST /accounts/{account_id}/d1/database/{database_id}/query
    body: {"sql": "...", "params": [...]}  ou  {"batch": [{"sql": "...", "params": [...]}, ...]}

Limites da plataforma respeitados aqui:
- 100 parametros por statement (cada INSERT usa 20);
- 100 KB por statement;
- 30 s por chamada de API (lotes de PLACES_D1_BATCH_SIZE statements, default 50).

Credencial (em ordem de prioridade):
1. CLOUDFLARE_API_TOKEN no .env/ambiente (token com permissao "Account > D1 > Edit");
2. credencial OAuth do wrangler (temporaria: expira em ~1h e exige
   `npx wrangler whoami` para renovar). Serve apenas para validacao local.

O token nunca e escrito em log.
"""

import json
import logging
import math
import os
import re
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import requests
from dotenv import load_dotenv

load_dotenv()

logger = logging.getLogger(__name__)

API_BASE = "https://api.cloudflare.com/client/v4"
MAX_PARAMS_PER_STATEMENT = 100  # limite oficial do D1
RETRYABLE_STATUS = {408, 425, 429, 500, 502, 503, 504}
RETRYABLE_MESSAGES = ("rate limit", "too many requests", "overloaded",
                      "internal error", "temporarily unavailable",
                      "timed out", "timeout")

WRANGLER_CONFIG_CANDIDATES = (
    Path.home() / ".config" / ".wrangler" / "config" / "default.toml",
    Path.home() / ".wrangler" / "config" / "default.toml",
)

# Mesma tabela/contrato do backend (backend/migrations/0001_initial_schema.sql).
INSERT_PLACE_SQL = (
    'INSERT INTO "ImportedPlace" ('
    '"id","googlePlaceId","name","address","neighborhood","city","state","postcode",'
    '"lat","lng","category","phone","website","openingHours","openNow",'
    '"source","cityContext","active","createdAt","updatedAt"'
    ") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) "
    'ON CONFLICT("googlePlaceId") DO NOTHING'
)

COUNT_PLACES_SQL = 'SELECT COUNT(*) AS cnt FROM "ImportedPlace" WHERE "cityContext" = ?'

LOAD_KEYS_SQL = (
    'SELECT "googlePlaceId","name","lat","lng" FROM "ImportedPlace" '
    'WHERE "cityContext" = ?'
)

TABLE_EXISTS_SQL = (
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?"
)

D1Statement = Tuple[str, Sequence[Any]]


class D1ConfigError(RuntimeError):
    """Credencial/identificadores do D1 ausentes ou invalidos."""


class D1RequestError(RuntimeError):
    """Falha definitiva de comunicacao com a API do Cloudflare."""


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def _read_wrangler_oauth() -> Optional[str]:
    """Le a credencial OAuth deixada pelo `wrangler login` (fallback local)."""
    override = os.getenv("WRANGLER_CONFIG_PATH", "").strip()
    candidates = ([Path(override)] if override else []) + list(WRANGLER_CONFIG_CANDIDATES)
    for path in candidates:
        try:
            if not path.is_file():
                continue
            text = path.read_text(encoding="utf-8")
        except OSError:
            continue
        token = re.search(r'^oauth_token\s*=\s*"(.*)"', text, re.M)
        if not token:
            continue
        expires = re.search(r'^expiration_time\s*=\s*"?([0-9T:.Z\-+]+)"?', text, re.M)
        if expires:
            try:
                expiration = datetime.fromisoformat(expires.group(1).replace("Z", "+00:00"))
                if expiration <= datetime.now(timezone.utc):
                    logger.warning(
                        "Credencial OAuth do wrangler expirada em %s. Rode "
                        "`npx wrangler whoami` para renovar ou defina "
                        "CLOUDFLARE_API_TOKEN no .env.",
                        expires.group(1),
                    )
                    continue
            except ValueError:
                pass
        return token.group(1)
    return None


def resolve_api_token() -> Tuple[str, str]:
    """Retorna (token, origem) sem nunca logar o valor do token."""
    token = os.getenv("CLOUDFLARE_API_TOKEN", "").strip()
    if token:
        return token, "CLOUDFLARE_API_TOKEN"
    oauth = _read_wrangler_oauth()
    if oauth:
        return oauth, "wrangler-oauth"
    raise D1ConfigError(
        "Sem credencial Cloudflare. Crie um API token com permissao "
        "'Account > D1 > Edit' em https://dash.cloudflare.com/profile/api-tokens "
        "e coloque em CLOUDFLARE_API_TOKEN no places_scraper/.env "
        "(ou rode `npx wrangler whoami` para renovar a credencial OAuth)."
    )


def _stringify(params: Sequence[Any]) -> List[Any]:
    """D1 tipa params como array de string; SQLite aplica afinidade nas colunas.

    None permanece null (colunas anulaveis); o resto vira texto para evitar
    rejeicao de tipo pela API.
    """
    return [None if value is None else str(value) for value in params]


class D1RestClient:
    """Cliente HTTP fino para o endpoint /query do D1."""

    def __init__(
        self,
        account_id: str,
        database_id: str,
        api_token: str,
        timeout: int = 30,
        max_retries: int = 4,
        batch_size: int = 50,
    ):
        self.account_id = account_id
        self.database_id = database_id
        self.timeout = timeout
        self.max_retries = max_retries
        self.batch_size = max(1, min(batch_size, 100))
        self._session = requests.Session()
        self._session.headers.update({
            "Authorization": f"Bearer {api_token}",
            "Content-Type": "application/json",
        })

    @property
    def endpoint(self) -> str:
        return (f"{API_BASE}/accounts/{self.account_id}/d1/database/"
                f"{self.database_id}/query")

    def close(self):
        self._session.close()

    def _post(self, payload: Dict[str, Any]) -> List[Dict[str, Any]]:
        """POST com retry exponencial; retorna o array `result` da resposta."""
        last_error = "sem resposta"
        for attempt in range(self.max_retries + 1):
            retryable = True
            try:
                response = self._session.post(
                    self.endpoint, json=payload, timeout=self.timeout
                )
            except requests.RequestException as exc:
                last_error = f"{type(exc).__name__}: {exc}"
            else:
                body: Dict[str, Any] = {}
                try:
                    body = response.json()
                except ValueError:
                    body = {}
                if response.status_code < 400 and body.get("success"):
                    result = body.get("result")
                    if not isinstance(result, list):
                        raise D1RequestError(
                            f"Resposta inesperada do D1: {json.dumps(body)[:300]}"
                        )
                    return result

                errors = body.get("errors") or []
                detail = "; ".join(
                    f"[{err.get('code')}] {err.get('message')}"
                    for err in errors if isinstance(err, dict)
                ) or response.text[:300]
                last_error = f"HTTP {response.status_code} {detail}"
                retryable = response.status_code in RETRYABLE_STATUS or any(
                    word in detail.lower() for word in RETRYABLE_MESSAGES
                )
                if not retryable:
                    raise D1RequestError(f"Cloudflare recusou a query: {last_error}")

            if attempt < self.max_retries and retryable:
                delay = min(0.5 * (2 ** attempt), 8.0)
                logger.warning(
                    "D1 instavel (%s) - tentando de novo em %.1fs (%d/%d)",
                    last_error, delay, attempt + 1, self.max_retries,
                )
                time.sleep(delay)

        raise D1RequestError(
            f"Falha ao falar com o D1 apos {self.max_retries + 1} tentativas: {last_error}"
        )

    def query(self, sql: str, params: Optional[Sequence[Any]] = None) -> List[Dict[str, Any]]:
        payload: Dict[str, Any] = {"sql": sql}
        if params is not None:
            payload["params"] = _stringify(params)
        return self._post(payload)

    def scalar(self, sql: str, params: Optional[Sequence[Any]] = None) -> Any:
        result = self.query(sql, params)
        rows = (result[0].get("results") if result else None) or []
        if not rows:
            return None
        first = rows[0]
        if isinstance(first, dict):
            return next(iter(first.values()), None)
        if isinstance(first, (list, tuple)) and first:
            return first[0]
        return first

    def batch(self, statements: Sequence[D1Statement]) -> List[Dict[str, Any]]:
        """Executa statements em lotes; resultados ficam alinhados 1:1."""
        results: List[Dict[str, Any]] = []
        for start in range(0, len(statements), self.batch_size):
            chunk = list(statements[start:start + self.batch_size])
            payload = {
                "batch": [
                    {"sql": sql, "params": _stringify(params)}
                    for sql, params in chunk
                ]
            }
            chunk_results = self._post(payload)
            if len(chunk_results) != len(chunk):
                raise D1RequestError(
                    f"Batch desalinhado: {len(chunk)} statements enviados, "
                    f"{len(chunk_results)} resultados recebidos."
                )
            results.extend(chunk_results)
        return results


class CloudflareD1Store:
    """Destino de gravacao no D1 remoto, com a interface do DatabaseManager.

    Metodos espelhados: connect / ensure_schema / upsert_place / count_places /
    disconnect. Os lugares sao agrupados em lotes (batch) antes de ir para a API.
    """

    kind = "cloudflare"
    has_exact_totals = True

    def __init__(
        self,
        account_id: str,
        database_id: str,
        api_token: Optional[str] = None,
        batch_size: int = 50,
        timeout: int = 30,
    ):
        self.account_id = account_id
        self.database_id = database_id
        self.batch_size = max(1, batch_size)
        if api_token:
            self.auth_source = "token explicito"
        else:
            api_token, self.auth_source = resolve_api_token()
        self.client = D1RestClient(
            account_id, database_id, api_token,
            timeout=timeout, batch_size=self.batch_size,
        )
        self.connected = False
        self.totals = {"saved": 0, "duplicates": 0, "errors": 0}
        self._buffer: List[Dict[str, Any]] = []
        self._known_ids: Dict[str, set] = {}
        self._known_spots: Dict[str, set] = {}
        self._keys_loaded: set = set()
        self._table_checked = False

    @classmethod
    def from_env(cls, **overrides) -> "CloudflareD1Store":
        account_id = overrides.pop("account_id", None) or os.getenv("CLOUDFLARE_ACCOUNT_ID", "").strip()
        database_id = overrides.pop("database_id", None) or os.getenv("CLOUDFLARE_D1_DATABASE_ID", "").strip()
        api_token = overrides.pop("api_token", None) or os.getenv("CLOUDFLARE_API_TOKEN", "").strip() or None
        batch_size = overrides.pop("batch_size", None)
        if batch_size is None:
            try:
                batch_size = int(os.getenv("PLACES_D1_BATCH_SIZE", "50"))
            except ValueError:
                batch_size = 50
        if not account_id or not database_id:
            raise D1ConfigError(
                "Defina CLOUDFLARE_ACCOUNT_ID e CLOUDFLARE_D1_DATABASE_ID no "
                "places_scraper/.env (staging: account "
                "5e23ea0ee33b534c24ef31372b96f4ec, database "
                "d9ac86c7-3949-4d99-961e-d5c46816ac92)."
            )
        store = cls(account_id, database_id, api_token,
                    batch_size=batch_size, **overrides)
        if os.getenv("CLOUDFLARE_API_TOKEN", "").strip():
            store.auth_source = "CLOUDFLARE_API_TOKEN"
        return store

    def describe(self) -> str:
        return f"Cloudflare D1 {self.database_id} (auth: {self.auth_source})"

    def pending(self) -> int:
        return len(self._buffer)

    # --- interface ---------------------------------------------------------
    def connect(self) -> bool:
        try:
            ok = self.client.scalar("SELECT 1 AS ok")
        except D1ConfigError as exc:
            logger.error("%s", exc)
            return False
        except D1RequestError as exc:
            logger.error("Falha ao conectar no D1 remoto (%s): %s",
                         self.database_id, exc)
            return False
        if str(ok) != "1":
            logger.error("D1 respondeu de forma inesperada ao handshake: %r", ok)
            return False
        self.connected = True
        logger.info("Conectado ao Cloudflare D1 %s (auth: %s)",
                    self.database_id, self.auth_source)
        self._check_table()
        return True

    def ensure_schema(self):
        self._check_table()

    def _check_table(self):
        if self._table_checked:
            return
        try:
            exists = self.client.scalar(TABLE_EXISTS_SQL, ["ImportedPlace"])
        except D1RequestError as exc:
            logger.warning("Nao foi possivel verificar a tabela ImportedPlace: %s", exc)
            return
        if exists:
            logger.info('Tabela "ImportedPlace" encontrada no D1 %s', self.database_id)
        else:
            logger.error(
                'Tabela "ImportedPlace" ausente no D1 %s. Aplique as migrations: '
                "cd backend && npx wrangler d1 migrations apply uber-db-staging "
                "--remote -c wrangler.staging.toml",
                self.database_id,
            )
        self._table_checked = True

    def disconnect(self):
        try:
            self.flush()
        except D1RequestError as exc:
            logger.error("Falha ao gravar o lote final no D1: %s", exc)
        finally:
            self.client.close()
            self.connected = False

    def flush(self) -> Dict[str, int]:
        """Envia o buffer em lotes; contadores exatos ficam em `self.totals`."""
        if not self._buffer:
            return dict(self.totals)
        pending, self._buffer = self._buffer, []
        statements = [(entry["sql"], entry["params"]) for entry in pending]
        try:
            results = self.client.batch(statements)
        except D1RequestError as exc:
            logger.warning(
                "Lote de %d lugares falhou (%s); repetindo um a um para nao "
                "perder o restante.", len(statements), exc,
            )
            results = []
            for sql, params in statements:
                try:
                    single = self.client.query(sql, params)
                    results.append(single[0] if single else
                                   {"success": False, "meta": {}, "results": None})
                except D1RequestError as inner:
                    results.append({"success": False, "meta": {},
                                    "results": str(inner)})
        for entry, result in zip(pending, results):
            if not result.get("success"):
                entry["outcome"] = "error"
                self.totals["errors"] += 1
                logger.error("D1 recusou %s: %s", entry["name"],
                             str(result.get("results"))[:200])
                continue
            changes = int((result.get("meta") or {}).get("changes") or 0)
            if changes >= 1:
                entry["outcome"] = "saved"
                self.totals["saved"] += 1
            else:
                entry["outcome"] = "duplicate"
                self.totals["duplicates"] += 1
            self._remember(entry)
        logger.info("D1 flush: %d gravados, %d duplicados, %d erros (lote de %d)",
                    self.totals["saved"], self.totals["duplicates"],
                    self.totals["errors"], len(pending))
        return dict(self.totals)

    def upsert_place(self, place, city_context: str) -> str:
        """Retorna 'saved' | 'duplicate' | 'error' (numeros exatos: totals)."""
        if not self.connected:
            logger.warning("Store do D1 nao conectado; chamando connect()")
            if not self.connect():
                return "error"
        try:
            lat = float(place.lat)
            lng = float(place.lng)
        except (TypeError, ValueError):
            logger.error("Coordenadas invalidas para %s", getattr(place, "name", "?"))
            return "error"
        if (not (math.isfinite(lat) and math.isfinite(lng))
                or not (-90 <= lat <= 90) or not (-180 <= lng <= 180)):
            logger.error("Coordenadas fora do range para %s: %s,%s",
                         getattr(place, "name", "?"), lat, lng)
            return "error"

        self._ensure_keys(city_context)
        google_id = (getattr(place, "place_id", None) or "").strip()
        spot = _spot_key(getattr(place, "name", None), lat, lng)
        if google_id and google_id in self._known_ids.get(city_context, set()):
            self.totals["duplicates"] += 1
            return "duplicate"
        if not google_id and spot in self._known_spots.get(city_context, set()):
            self.totals["duplicates"] += 1
            return "duplicate"

        city = city_context.split("-")[0] if "-" in city_context else city_context
        state = city_context.split("-")[1] if "-" in city_context else "MA"
        now = _now_iso()
        params: List[Any] = [
            str(uuid.uuid4()),
            google_id or None,
            (getattr(place, "name", None) or "Sem nome")[:300],
            (getattr(place, "address", None) or "")[:500],
            None,  # neighborhood
            city[:200],
            state[:20],
            None,  # postcode
            lat,
            lng,
            (getattr(place, "category", None) or "imported")[:100],
            ((getattr(place, "phone", None) or "").strip()[:50] or None),
            ((getattr(place, "website", None) or "").strip()[:500] or None),
            ((getattr(place, "opening_hours", None) or "").strip()[:300] or None),
            None,  # openNow
            (getattr(place, "source", None) or "google_places")[:50],
            city_context[:200],
            1,  # active
            now,
            now,
        ]
        entry = {
            "sql": INSERT_PLACE_SQL,
            "params": params,
            "name": getattr(place, "name", None) or "Sem nome",
            "city_context": city_context,
            "google_id": google_id,
            "spot": spot,
            "outcome": None,
        }
        self._buffer.append(entry)
        if len(self._buffer) >= self.batch_size:
            self.flush()
        return entry["outcome"] or "saved"

    def count_places(self, city_context: str) -> int:
        if not self.connected:
            return 0
        try:
            value = self.client.scalar(COUNT_PLACES_SQL, [city_context])
        except D1RequestError as exc:
            logger.warning("Falha ao contar lugares no D1: %s", exc)
            return 0
        return int(value or 0)

    # --- helpers -----------------------------------------------------------
    def _remember(self, entry: Dict[str, Any]):
        city_context = entry["city_context"]
        if entry.get("google_id"):
            self._known_ids.setdefault(city_context, set()).add(entry["google_id"])
        self._known_spots.setdefault(city_context, set()).add(entry["spot"])

    def _ensure_keys(self, city_context: str):
        """Carrega (1x por cidade) as chaves ja existentes para dedup local."""
        if city_context in self._keys_loaded:
            return
        ids: set = set()
        spots: set = set()
        try:
            result = self.client.query(LOAD_KEYS_SQL, [city_context])
            rows = (result[0].get("results") if result else None) or []
        except D1RequestError as exc:
            logger.warning("Nao foi possivel carregar chaves existentes (%s): %s",
                           city_context, exc)
            rows = []
        for row in rows:
            if not isinstance(row, dict):
                continue
            gid = row.get("googlePlaceId")
            if gid:
                ids.add(str(gid))
            try:
                spots.add(_spot_key(row.get("name"),
                                    float(row.get("lat")),
                                    float(row.get("lng"))))
            except (TypeError, ValueError):
                continue
        self._known_ids[city_context] = ids
        self._known_spots[city_context] = spots
        self._keys_loaded.add(city_context)


def _spot_key(name: Any, lat: float, lng: float) -> Tuple[str, float, float]:
    """Chave de dedup para lugares sem googlePlaceId (nome + coordenada)."""
    return (str(name or "").strip().lower(), round(float(lat), 6), round(float(lng), 6))
