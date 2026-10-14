#!/usr/bin/env python3
"""Grava dados do TripAdvisor no Cloudflare D1 (tabelas da migration 0014).

Contrato:
- ImportedPlace: googlePlaceId = "taf:<tripadvisorId>" (dedup unico;
  nunca colide com ChIJ.../rg:/geo:).
- TripAdvisorPlace.id = "taf:<tripadvisorId>" (PK estavel).
- Filhos (reviews/photos/menu/amenities): ids deterministicos
  "taf:<placeId>:rev:<reviewId>" etc. -> upserts idempotentes.
- ImportedPlace.id = uuid5(NAMESPACE_URL, "taf:<id>"): determinista,
  entao o FK importedPlaceId nunca precisa de SELECT antes do INSERT.

Uso como biblioteca:
    from tripadvisor_d1 import TripAdvisorD1Writer
    writer = TripAdvisorD1Writer.from_env()
    writer.connect()
    writer.save_place(place_dict)   # place + reviews + photos + menu + amenities
    writer.close()

Uso como CLI:
    python tripadvisor_d1.py --apply-migration   # cria as tabelas no D1 remoto
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from dotenv import load_dotenv  # noqa: E402

load_dotenv()

from cloudflare_d1 import D1RequestError, D1RestClient  # noqa: E402

logger = logging.getLogger("tripadvisor_d1")

MIGRATION_FILE = (
    Path(__file__).resolve().parent.parent
    / "backend" / "migrations" / "0014_tripadvisor_tables.sql"
)

SOURCE = "tripadvisor"

# --- ImportedPlace (mesmo contrato de import_dataset_to_d1.py) --------------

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

UPSERT_TA_PLACE_SQL = (
    'INSERT INTO "TripAdvisorPlace" ('
    '"id","importedPlaceId","tripadvisorId","url","placeType",'
    '"rating","reviewCount","priceRange",'
    '"cuisines","meals","features","dietaryRestrictions","awards","ranking",'
    '"hotelClass","checkInTime","checkOutTime","hotelStyle","languagesSpoken",'
    '"openingHours","phone","website","email","permanentlyClosed",'
    '"rawData","scrapedAt","updatedAt"'
    ") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) "
    'ON CONFLICT("id") DO UPDATE SET '
    '"importedPlaceId"=excluded."importedPlaceId","url"=excluded."url",'
    '"placeType"=excluded."placeType","rating"=excluded."rating",'
    '"reviewCount"=excluded."reviewCount",'
    '"priceRange"=excluded."priceRange",'
    '"cuisines"=excluded."cuisines","meals"=excluded."meals",'
    '"features"=excluded."features",'
    '"dietaryRestrictions"=excluded."dietaryRestrictions",'
    '"awards"=excluded."awards","ranking"=excluded."ranking",'
    '"hotelClass"=excluded."hotelClass","checkInTime"=excluded."checkInTime",'
    '"checkOutTime"=excluded."checkOutTime","hotelStyle"=excluded."hotelStyle",'
    '"languagesSpoken"=excluded."languagesSpoken",'
    '"openingHours"=excluded."openingHours","phone"=excluded."phone",'
    '"website"=excluded."website","email"=excluded."email",'
    '"permanentlyClosed"=excluded."permanentlyClosed",'
    '"rawData"=excluded."rawData","updatedAt"=excluded."updatedAt"'
)

UPSERT_REVIEW_SQL = (
    'INSERT INTO "TripAdvisorReview" ('
    '"id","tripadvisorPlaceId","reviewId","authorName","authorLocation",'
    '"authorContributionCount","authorHelpfulVotes","rating","title","text",'
    '"date","visitDate","photos","isVerified","language","rawData","scrapedAt"'
    ") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) "
    'ON CONFLICT("tripadvisorPlaceId","reviewId") DO UPDATE SET '
    '"authorName"=excluded."authorName","authorLocation"=excluded."authorLocation",'
    '"authorContributionCount"=excluded."authorContributionCount",'
    '"authorHelpfulVotes"=excluded."authorHelpfulVotes","rating"=excluded."rating",'
    '"title"=excluded."title","text"=excluded."text","date"=excluded."date",'
    '"visitDate"=excluded."visitDate","photos"=excluded."photos",'
    '"isVerified"=excluded."isVerified","language"=excluded."language",'
    '"rawData"=excluded."rawData"'
)

UPSERT_PHOTO_SQL = (
    'INSERT INTO "TripAdvisorPhoto" ('
    '"id","tripadvisorPlaceId","photoId","url","thumbnailUrl","caption",'
    '"authorName","authorLocation","date","type","width","height",'
    '"rawData","scrapedAt"'
    ") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?) "
    'ON CONFLICT("tripadvisorPlaceId","photoId") DO UPDATE SET '
    '"url"=excluded."url","thumbnailUrl"=excluded."thumbnailUrl",'
    '"caption"=excluded."caption","authorName"=excluded."authorName",'
    '"authorLocation"=excluded."authorLocation","date"=excluded."date",'
    '"type"=excluded."type","width"=excluded."width","height"=excluded."height",'
    '"rawData"=excluded."rawData"'
)

UPSERT_MENU_SQL = (
    'INSERT INTO "TripAdvisorMenu" ('
    '"id","tripadvisorPlaceId","sectionName","itemName","description","price",'
    '"currency","isVegetarian","isVegan","isGlutenFree","isSpicy",'
    '"photoUrl","sortOrder","rawData","scrapedAt"'
    ") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) "
    'ON CONFLICT("tripadvisorPlaceId","sectionName","itemName","sortOrder") '
    "DO UPDATE SET "
    '"description"=excluded."description","price"=excluded."price",'
    '"currency"=excluded."currency","isVegetarian"=excluded."isVegetarian",'
    '"isVegan"=excluded."isVegan","isGlutenFree"=excluded."isGlutenFree",'
    '"isSpicy"=excluded."isSpicy","photoUrl"=excluded."photoUrl",'
    '"rawData"=excluded."rawData"'
)

UPSERT_AMENITY_SQL = (
    'INSERT INTO "TripAdvisorHotelAmenity" ('
    '"id","tripadvisorPlaceId","category","amenity","details","isIncluded",'
    '"rawData","scrapedAt"'
    ") VALUES (?,?,?,?,?,?,?,?) "
    'ON CONFLICT("tripadvisorPlaceId","category","amenity") DO UPDATE SET '
    '"details"=excluded."details","isIncluded"=excluded."isIncluded",'
    '"rawData"=excluded."rawData"'
)

D1Statement = Tuple[str, Sequence[Any]]


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def _json_field(value: Any) -> Optional[str]:
    if value is None:
        return None
    if isinstance(value, str):
        return value[:5000] or None
    try:
        return json.dumps(value, ensure_ascii=False)[:5000] or None
    except (TypeError, ValueError):
        return None


def _text(value: Any, limit: int) -> Optional[str]:
    text = str(value).strip() if value is not None else ""
    return text[:limit] or None


def imported_place_id(tripadvisor_id: str) -> str:
    """UUID determinista para ImportedPlace.id (estavel entre execucoes)."""
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"taf:{tripadvisor_id}"))


def ta_place_id(tripadvisor_id: str) -> str:
    return f"taf:{tripadvisor_id}"


def child_id(tripadvisor_id: str, kind: str, child: str) -> str:
    return f"taf:{tripadvisor_id}:{kind}:{child}"


class TripAdvisorD1Writer:
    """Grava um lugar do TripAdvisor nas 6 tabelas via batch do D1."""

    def __init__(
        self,
        account_id: str,
        database_id: str,
        api_token: Optional[str] = None,
        batch_size: int = 50,
        timeout: int = 30,
    ):
        if not api_token:
            token = os.getenv("CLOUDFLARE_API_TOKEN", "").strip()
            if not token:
                raise SystemExit(
                    "CLOUDFLARE_API_TOKEN ausente no places_scraper/.env"
                )
            api_token = token
        self.client = D1RestClient(
            account_id, database_id, api_token,
            timeout=timeout, batch_size=batch_size,
        )
        self.batch_size = max(1, min(batch_size, 100))
        self._buffer: List[D1Statement] = []
        self.totals = {
            "places": 0, "reviews": 0, "photos": 0,
            "menus": 0, "amenities": 0, "errors": 0,
        }

    @classmethod
    def from_env(cls, **overrides) -> "TripAdvisorD1Writer":
        account_id = overrides.pop("account_id", None) or os.getenv(
            "CLOUDFLARE_ACCOUNT_ID", "").strip()
        database_id = overrides.pop("database_id", None) or os.getenv(
            "CLOUDFLARE_D1_DATABASE_ID", "").strip()
        if not account_id or not database_id:
            raise SystemExit(
                "Defina CLOUDFLARE_ACCOUNT_ID e CLOUDFLARE_D1_DATABASE_ID "
                "no places_scraper/.env"
            )
        return cls(account_id, database_id, **overrides)

    def describe(self) -> str:
        return f"Cloudflare D1 {self.client.database_id}"

    def connect(self) -> bool:
        try:
            ok = self.client.scalar("SELECT 1 AS ok")
        except D1RequestError as exc:
            logger.error("Falha ao conectar no D1: %s", exc)
            return False
        if str(ok) != "1":
            logger.error("Handshake inesperado com o D1: %r", ok)
            return False
        logger.info("Conectado ao D1 %s", self.client.database_id)
        return True

    def close(self):
        try:
            self.flush()
        except D1RequestError as exc:
            logger.error("Falha no flush final: %s", exc)
        finally:
            self.client.close()

    # ------------------------------------------------------------- batching

    def _add(self, sql: str, params: Sequence[Any]) -> None:
        self._buffer.append((sql, list(params)))
        if len(self._buffer) >= self.batch_size:
            self.flush()

    def flush(self) -> Dict[str, int]:
        if not self._buffer:
            return dict(self.totals)
        pending, self._buffer = self._buffer, []
        results: List[Dict[str, Any]] = []
        try:
            results = self.client.batch(pending)
        except D1RequestError as exc:
            logger.warning(
                "Lote de %d statements falhou (%s); repetindo um a um.",
                len(pending), exc,
            )
            for sql, params in pending:
                try:
                    single = self.client.query(sql, params)
                    results.append(single[0] if single else
                                   {"success": False, "results": None})
                except D1RequestError as inner:
                    results.append({"success": False, "results": str(inner)})
        for statement, result in zip(pending, results):
            if not result.get("success"):
                self.totals["errors"] += 1
                logger.error(
                    "D1 recusou statement (%s...): %s",
                    statement[0][:80], str(result.get("results"))[:200],
                )
        return dict(self.totals)

    # ---------------------------------------------------------------- write

    def save_place(self, place: Dict[str, Any]) -> None:
        """Salva lugar + ImportedPlace + reviews/photos/menu/amenities.

        `place` vem do scraper (ver scrape_tripadvisor.py):
            tripadvisorId, url, placeType, name, address, ...,
            reviews[], photos[], menu[], amenities[]
        """
        ta_id = str(place.get("tripadvisorId") or "").strip()
        name = _text(place.get("name"), 300)
        if not ta_id or not name:
            logger.warning("Lugar sem tripadvisorId/nome: %r", place.get("name"))
            return

        now = _now_iso()
        lat = place.get("lat")
        lng = place.get("lng")
        if lat is None or lng is None:
            logger.warning("%s: sem coordenada, descartado", name)
            return

        ta_pid = ta_place_id(ta_id)
        ip_id = imported_place_id(ta_id)
        city_context = _text(place.get("cityContext"), 200) or "Imperatriz-MA"
        city = _text(place.get("city"), 200) or "Imperatriz"
        state = _text(place.get("state"), 20) or "MA"
        address = _text(place.get("address"), 500) or f"{city} - {state}, Brasil"

        # 1) ImportedPlace (autocomplete do backend le esta tabela)
        self._add(UPSERT_PLACE_SQL, [
            ip_id, ta_pid, name, address,
            _text(place.get("neighborhood"), 200),
            city, state, _text(place.get("postcode"), 20),
            float(lat), float(lng),
            _text(place.get("category"), 100) or "imported",
            _text(place.get("phone"), 50),
            _text(place.get("website"), 500),
            _text(place.get("openingHours"), 300),
            None,  # openNow
            SOURCE, city_context,
            0 if place.get("permanentlyClosed") else 1,
            now, now,
        ])

        # 2) TripAdvisorPlace (detalhes ricos)
        self._add(UPSERT_TA_PLACE_SQL, [
            ta_pid, ip_id, ta_id,
            _text(place.get("url"), 500) or place.get("url"),
            _text(place.get("placeType"), 30) or "restaurant",
            place.get("rating"),
            place.get("reviewCount"),
            _text(place.get("priceRange"), 50),
            _json_field(place.get("cuisines")),
            _json_field(place.get("meals")),
            _json_field(place.get("features")),
            _json_field(place.get("dietaryRestrictions")),
            _json_field(place.get("awards")),
            _text(place.get("ranking"), 300),
            _text(place.get("hotelClass"), 50),
            _text(place.get("checkInTime"), 50),
            _text(place.get("checkOutTime"), 50),
            _json_field(place.get("hotelStyle")),
            _json_field(place.get("languagesSpoken")),
            _text(place.get("openingHours"), 300),
            _text(place.get("phone"), 50),
            _text(place.get("website"), 500),
            _text(place.get("email"), 200),
            1 if place.get("permanentlyClosed") else 0,
            _json_field(place.get("rawData")),
            now, now,
        ])

        # 3) Filhos
        for review in place.get("reviews") or []:
            self._add_review(ta_pid, ta_id, review, now)
        for photo in place.get("photos") or []:
            self._add_photo(ta_pid, ta_id, photo, now)
        for item in place.get("menu") or []:
            self._add_menu_item(ta_pid, ta_id, item, now)
        for amenity in place.get("amenities") or []:
            self._add_amenity(ta_pid, ta_id, amenity, now)

        self.totals["places"] += 1
        self.totals["reviews"] += len(place.get("reviews") or [])
        self.totals["photos"] += len(place.get("photos") or [])
        self.totals["menus"] += len(place.get("menu") or [])
        self.totals["amenities"] += len(place.get("amenities") or [])

    def _add_review(self, ta_pid: str, ta_id: str,
                    review: Dict[str, Any], now: str) -> None:
        review_id = str(review.get("reviewId") or "").strip()
        if not review_id:
            return
        self._add(UPSERT_REVIEW_SQL, [
            child_id(ta_id, "rev", review_id), ta_pid, review_id,
            _text(review.get("authorName"), 200),
            _text(review.get("authorLocation"), 200),
            review.get("authorContributionCount"),
            review.get("authorHelpfulVotes"),
            int(review.get("rating") or 0),
            _text(review.get("title"), 300),
            _text(review.get("text"), 10000),
            _text(review.get("date"), 50),
            _text(review.get("visitDate"), 50),
            _json_field(review.get("photos")),
            1 if review.get("isVerified") else 0,
            _text(review.get("language"), 10) or "pt",
            _json_field(review.get("rawData")),
            now,
        ])

    def _add_photo(self, ta_pid: str, ta_id: str,
                   photo: Dict[str, Any], now: str) -> None:
        photo_id = str(photo.get("photoId") or "").strip()
        url = _text(photo.get("url"), 500)
        if not photo_id or not url:
            return
        self._add(UPSERT_PHOTO_SQL, [
            child_id(ta_id, "pho", photo_id), ta_pid, photo_id, url,
            _text(photo.get("thumbnailUrl"), 500),
            _text(photo.get("caption"), 500),
            _text(photo.get("authorName"), 200),
            _text(photo.get("authorLocation"), 200),
            _text(photo.get("date"), 50),
            _text(photo.get("type"), 50),
            photo.get("width"), photo.get("height"),
            _json_field(photo.get("rawData")),
            now,
        ])

    def _add_menu_item(self, ta_pid: str, ta_id: str,
                       item: Dict[str, Any], now: str) -> None:
        item_name = _text(item.get("itemName"), 300)
        if not item_name:
            return
        self._add(UPSERT_MENU_SQL, [
            child_id(ta_id, "men", f"{_text(item.get('sectionName'), 100)}"
                     f"|{item_name}"),
            ta_pid,
            _text(item.get("sectionName"), 100),
            item_name,
            _text(item.get("description"), 1000),
            _text(item.get("price"), 50),
            _text(item.get("currency"), 10) or "BRL",
            1 if item.get("isVegetarian") else 0,
            1 if item.get("isVegan") else 0,
            1 if item.get("isGlutenFree") else 0,
            1 if item.get("isSpicy") else 0,
            _text(item.get("photoUrl"), 500),
            int(item.get("sortOrder") or 0),
            _json_field(item.get("rawData")),
            now,
        ])

    def _add_amenity(self, ta_pid: str, ta_id: str,
                     amenity: Dict[str, Any], now: str) -> None:
        name = _text(amenity.get("amenity"), 300)
        if not name:
            return
        self._add(UPSERT_AMENITY_SQL, [
            child_id(ta_id, "ame", f"{_text(amenity.get('category'), 100)}"
                     f"|{name}"),
            ta_pid,
            _text(amenity.get("category"), 100),
            name,
            _text(amenity.get("details"), 500),
            1 if amenity.get("isIncluded", True) else 0,
            _json_field(amenity.get("rawData")),
            now,
        ])

    # ------------------------------------------------------------ migration

    def apply_migration(self) -> bool:
        """Aplica 0014_tripadvisor_tables.sql no D1 remoto (idempotente)."""
        try:
            sql_text = MIGRATION_FILE.read_text(encoding="utf-8")
        except OSError as exc:
            logger.error("Nao foi possivel ler %s: %s", MIGRATION_FILE, exc)
            return False
        statements = _split_migration(sql_text)
        logger.info("Aplicando %d statements de %s", len(statements),
                    MIGRATION_FILE.name)
        for chunk_start in range(0, len(statements), self.client.batch_size):
            chunk = statements[chunk_start:chunk_start + self.client.batch_size]
            payload = [
                {"sql": sql, "params": []} for sql in chunk
            ]
            try:
                results = self.client._post({"batch": payload})
            except D1RequestError as exc:
                # DDL com IF NOT EXISTS: repete um a um para isolar erros
                logger.warning("Batch da migration falhou (%s); 1 a 1.", exc)
                for sql in chunk:
                    try:
                        self.client.query(sql)
                    except D1RequestError as inner:
                        if "already exists" in str(inner).lower():
                            continue
                        logger.error("Statement falhou: %s (%s)",
                                     sql[:80], inner)
                        return False
                continue
            for statement, result in zip(chunk, results):
                if not result.get("success"):
                    detail = str(result.get("results"))
                    if "already exists" in detail.lower():
                        continue
                    logger.error("Statement falhou: %s (%s)",
                                 statement[:80], detail[:200])
                    return False
        logger.info("Migration %s aplicada com sucesso", MIGRATION_FILE.name)
        return True


def _split_migration(sql_text: str) -> List[str]:
    """Divide o .sql em statements.

    1) remove comentarios `--` (respeitando strings simples);
    2) parte no `;` (a DDL da migration nao tem `;` dentro de
       strings, entao o split e seguro).
    """
    cleaned: List[str] = []
    in_string = False
    for line in sql_text.splitlines():
        out: List[str] = []
        index = 0
        while index < len(line):
            char = line[index]
            if char == "'":
                if in_string and index + 1 < len(line) and line[index + 1] == "'":
                    out.append(char)
                    index += 2
                    continue
                in_string = not in_string
                out.append(char)
                index += 1
                continue
            if (not in_string and char == "-"
                    and index + 1 < len(line) and line[index + 1] == "-"):
                break  # resto da linha e comentario
            out.append(char)
            index += 1
        cleaned.append("".join(out))
    text = "\n".join(cleaned)
    return [s.strip() for s in text.split(";") if s.strip()]


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Aplica a migration 0014 no D1 remoto"
    )
    parser.add_argument("--apply-migration", action="store_true",
                        help="cria as tabelas do TripAdvisor no D1")
    parser.add_argument("--check", action="store_true",
                        help="verifica se as tabelas existem")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    writer = TripAdvisorD1Writer.from_env()

    if args.check:
        if not writer.connect():
            return 1
        for table in ("TripAdvisorPlace", "TripAdvisorReview", "TripAdvisorPhoto",
                      "TripAdvisorMenu", "TripAdvisorHotelAmenity"):
            exists = writer.client.scalar(
                "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
                [table],
            )
            print(f"{table}: {'OK' if exists else 'FALTANDO'}")
        return 0

    if args.apply_migration:
        if not writer.connect():
            return 1
        ok = writer.apply_migration()
        writer.close()
        return 0 if ok else 1

    parser.print_help()
    return 0


if __name__ == "__main__":
    sys.exit(main())
