#!/usr/bin/env python3
"""
Headless Google Places Scraper - CLI version
Roda sem GUI, ideal para automação/servidor
"""

import os
import sys
import time
import math
import logging
import uuid
from dataclasses import dataclass
from datetime import datetime
from typing import Optional, List, Dict, Any, Tuple

import requests
import psycopg2
from psycopg2.extras import RealDictCursor
from dotenv import load_dotenv

load_dotenv()

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from storage import create_store, describe_store, normalize_storage  # noqa: E402

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s - %(levelname)s - %(message)s"
)
logger = logging.getLogger(__name__)


@dataclass
class PlaceResult:
    place_id: str
    name: str
    address: str
    lat: float
    lng: float
    category: str
    phone: Optional[str] = None
    website: Optional[str] = None
    opening_hours: Optional[str] = None
    rating: Optional[float] = None
    user_ratings_total: Optional[int] = None
    source: str = "google_places"


@dataclass
class GridCell:
    min_lat: float
    min_lng: float
    max_lat: float
    max_lng: float
    center_lat: float
    center_lng: float
    cell_id: str


@dataclass
class CityBounds:
    name: str
    state: str
    country: str = "Brasil"
    min_lat: float = 0.0
    max_lat: float = 0.0
    min_lng: float = 0.0
    max_lng: float = 0.0


FOOD_PRESET_TYPES = [
    "restaurant", "meal_takeaway", "meal_delivery", "cafe", "bakery", "bar", "ice_cream_shop"
]

GOOGLE_PLACE_TYPES = [
    "restaurant", "food", "point_of_interest", "establishment",
    "bakery", "bar", "cafe", "meal_takeaway", "meal_delivery",
    "grocery_or_supermarket", "convenience_store", "pharmacy",
    "hospital", "doctor", "dentist", "veterinary_care",
    "school", "university", "library", "museum", "park",
    "gym", "beauty_salon", "hair_care", "spa", "lodging",
    "shopping_mall", "store", "clothing_store", "electronics_store",
    "furniture_store", "home_goods_store", "hardware_store",
    "car_dealer", "car_repair", "car_wash", "gas_station",
    "electric_vehicle_charging_station", "parking",
    "atm", "bank", "post_office", "police", "fire_station",
    "city_hall", "courthouse", "embassy", "government_office",
    "church", "mosque", "synagogue", "temple", "hindu_temple",
    "cemetery", "funeral_home", "insurance_agency", "lawyer",
    "accounting", "real_estate_agency", "travel_agency",
    "moving_company", "storage", "locksmith", "plumber",
    "electrician", "roofing_contractor", "painter", "general_contractor",
    "laundry", "dry_cleaning", "tailor", "shoe_repair",
    "florist", "gift_shop", "jewelry_store", "optical_store",
    "pet_store", "veterinarian", "aquarium", "zoo",
    "amusement_park", "water_park", "bowling_alley", "casino",
    "movie_theater", "stadium", "golf_course", "campground",
    "rv_park", "marina", "airport", "train_station", "bus_station",
    "subway_station", "light_rail_station", "taxi_stand",
    "transit_station", "bicycle_rental", "car_rental",
    "department_store", "supermarket", "wholesaler", "market",
    "liquor_store", "wine_store", "book_store", "music_store",
    "sporting_goods_store", "bicycle_store", "toy_store",
    "art_gallery", "art_studio", "dance_studio", "martial_arts",
    "yoga_studio", "pilates_studio", "swimming_pool",
    "tennis_court", "basketball_court", "soccer_field",
    "baseball_field", "volleyball_court", "skateboard_park",
    "playground", "dog_park", "beach", "hiking_trail",
    "fishing_spot", "boat_launch", "scuba_diving",
    "surfing_spot", "kayaking", "rafting", "hot_spring",
    "shrine", "monument", "historical_landmark", "viewpoint",
    "tourist_attraction", "national_park", "state_park",
    "natural_feature", "volcano", "cave", "waterfall",
    "lake", "river", "ocean", "island", "mountain",
    "valley", "forest", "desert", "glacier", "wetland",
    # Tipos oficiais aceitos por searchNearby (Table 1/2). Sem estes, o
    # filtro de includedTypes descartaria a categoria em silencio.
    "ice_cream_shop", "food_court", "deli", "confectionery", "tea_house",
    "juice_bar", "brunch_restaurant", "steak_house", "sushi_restaurant",
    "pizza_restaurant", "seafood_restaurant", "brazilian_restaurant",
    "buffet_restaurant", "hamburger_restaurant", "fast_food_restaurant",
    "chinese_restaurant", "japanese_restaurant", "italian_restaurant",
    "mexican_restaurant", "middle_eastern_restaurant", "vegan_restaurant",
    "vegetarian_restaurant", "bar_and_grill", "night_club", "wine_bar", "pub",
    "grocery", "food_court_store", "mobile_phone_store", "computer_store",
    "appliance_store", "shoe_store", "bag_shop", "watch_store", "newsstand",
    "stationery_store", "motorcycle_dealer", "sports_store", "wine_shop",
    "tobacco_shop", "beauty_supply_store", "cosmetics_store", "discount_store",
    "auto_parts_store", "tire_shop", "auto_club", "oil_change_station",
    "transmission_shop", "tire_battery_shop", "driving_school",
    "motorcycle_repair", "motorcycle_shop",
    "nail_salon", "massage", "tattoo_parlor", "barber_shop", "day_spa",
    "sauna", "cosmetology_school",
    "physiotherapist", "optometrist", "laboratory", "medical_clinic",
    "psychologist",
    "carpenter", "flooring_store", "paint_store", "lumber_store",
    "garden_center", "landscaping_service", "laundromat",
    "house_cleaning_service", "solar_studio", "window_manufacturer",
    "aluminum_fabricator",
    "performing_arts_theater", "event_venue", "conference_center",
    "arts_center", "sports_complex", "credit_union", "hospital_emergency",
    "electric_utility", "water_utility", "waste_management",
    "telecommunications",
]

# Tipos agregadores: Near-by devolve qualquer coisa sem includedType, o que
# polui o catalogo. Ficam fora da varredura em grade.
EXCLUDED_NOISE_TYPES = {"point_of_interest", "establishment", "food"}


def _unsupported_from(message: str) -> set:
    """'Unsupported types: a, b, c' -> {'a','b','c'}. Vazio se nao for esse erro."""
    marker = "Unsupported types:"
    if marker not in message:
        return set()
    tail = message.split(marker, 1)[1]
    return {t.strip().strip('".') for t in tail.split(",") if t.strip().strip('".')}


class GooglePlacesClient:
    def __init__(self, api_key: str, budget=None, detail_mode: str = "essentials"):
        self.api_key = api_key
        self.base_url = "https://places.googleapis.com/v1"
        self.session = requests.Session()
        self.session.headers.update({
            "Content-Type": "application/json",
            "X-Goog-Api-Key": api_key,
        })
        self.budget = budget
        self.detail_mode = detail_mode if detail_mode in ("essentials", "full") else "essentials"

    VALID_INCLUDED_TYPES = set(GOOGLE_PLACE_TYPES)

    # Legado (caro): mantido so p/ referencia. Padrao agora e Essentials.
    PLACES_FIELD_MASK = FIELD_MASK_FULL = (
        "places.id,places.displayName,places.formattedAddress,"
        "places.location,places.types,places.nationalPhoneNumber,"
        "places.websiteUri,places.regularOpeningHours,"
        "places.rating,places.userRatingCount"
    )
    FIELD_MASK_ESSENTIALS = (
        "places.id,places.displayName,places.formattedAddress,"
        "places.location,places.types"
    )

    @property
    def field_mask(self) -> str:
        if self.detail_mode == "full":
            return self.PLACES_FIELD_MASK
        return self.FIELD_MASK_ESSENTIALS

    @property
    def sku(self) -> str:
        if self.detail_mode == "full":
            return "nearby_enterprise"
        return "nearby_essentials"

    def _debit(self, sku: str):
        if self.budget is not None:
            self.budget.check_and_debit(sku)

    def nearby_search(
        self,
        lat: float,
        lng: float,
        radius: float = 1000.0,
        included_types: Optional[List[str]] = None,
        max_results: int = 20,
        page_token: Optional[str] = None
    ) -> Tuple[List[PlaceResult], Optional[str], set]:
        """Retorna (lugares, nextPageToken, tipos_rejeitados).

        O terceiro valor alimenta o 'learning' do scrape_bulk: um 400 invalida o
        lote inteiro, entao o chamador precisa saber quais tipos tirar.
        """
        url = f"{self.base_url}/places:searchNearby"
        headers = {
            "Content-Type": "application/json",
            "X-Goog-Api-Key": self.api_key,
            "X-Goog-FieldMask": self.field_mask
        }

        payload = {
            "locationRestriction": {
                "circle": {
                    "center": {"latitude": lat, "longitude": lng},
                    "radius": float(radius)
                }
            },
            "maxResultCount": max_results,
        }
        if included_types:
            valid_types = [t for t in included_types if t in self.VALID_INCLUDED_TYPES]
            if valid_types:
                payload["includedTypes"] = valid_types
        if page_token:
            payload["pageToken"] = page_token

        try:
            self._debit(self.sku)  # trava de orcamento ANTES de gastar
            resp = self.session.post(url, json=payload, headers=headers, timeout=30)
            if resp.status_code != 200:
                if resp.status_code == 400:
                    try:
                        msg = resp.json()["error"]["message"]
                    except (ValueError, KeyError, TypeError):
                        msg = resp.text
                    bad = _unsupported_from(msg)
                    if bad:
                        logger.error("Tipos recusados pelo Google (%d): %s",
                                     len(bad), " ".join(sorted(bad)))
                    else:
                        logger.error("Erro 400: %s", resp.text[:500])
                else:
                    logger.error(f"Erro {resp.status_code}: {resp.text[:500]}")
                return [], None, set()
            resp.raise_for_status()
            data = resp.json()
            places = data.get("places", [])
            next_token = data.get("nextPageToken")
            return [self._parse_place(p) for p in places], next_token, set()
        except requests.HTTPError as e:
            logger.error(f"HTTP Error: {e.response.status_code} - {e.response.text[:500]}")
            return [], None, set()
        except requests.RequestException as e:
            logger.error(f"Request Error: {type(e).__name__}: {e}")
            return [], None, set()

    def _parse_place(self, data: Dict) -> PlaceResult:
        location = data.get("location", {})
        hours = data.get("regularOpeningHours", {})
        return PlaceResult(
            place_id=data.get("id", ""),
            name=data.get("displayName", {}).get("text", ""),
            address=data.get("formattedAddress", ""),
            lat=location.get("latitude", 0.0),
            lng=location.get("longitude", 0.0),
            category=data.get("types", ["establishment"])[0],
            phone=data.get("nationalPhoneNumber"),
            website=data.get("websiteUri"),
            opening_hours="; ".join(hours.get("weekdayDescriptions", [])) if hours else None,
            rating=data.get("rating"),
            user_ratings_total=data.get("userRatingCount"),
        )


class MapboxClient:
    """Busca complementar no Mapbox Geocoding; nao substitui o Google."""
    def __init__(self, token: str):
        self.token = token

    def search(self, query: str, lat: float, lng: float, category: str) -> List[PlaceResult]:
        if not self.token:
            return []
        try:
            response = requests.get(
                f"https://api.mapbox.com/geocoding/v5/mapbox.places/{requests.utils.quote(query)}.json",
                params={"access_token": self.token, "limit": 10, "language": "pt", "proximity": f"{lng},{lat}"},
                timeout=15,
            )
            if response.status_code != 200:
                return []
            results = response.json().get("features", [])
            return [PlaceResult(
                place_id="", name=str(item.get("text") or item.get("place_name", "")),
                address=str(item.get("place_name", "")),
                lat=float(item["center"][1]), lng=float(item["center"][0]),
                category=category or "place", source="mapbox",
            ) for item in results if item.get("center") and len(item["center"]) == 2]
        except (requests.RequestException, ValueError, KeyError, TypeError):
            return []


class OpenStreetMapClient:
    """Fonte gratuita complementar via Nominatim."""
    def search(self, query: str, lat: float, lng: float, category: str) -> List[PlaceResult]:
        try:
            response = requests.get(
                "https://nominatim.openstreetmap.org/search",
                params={"format": "jsonv2", "q": query, "limit": 10, "addressdetails": 1},
                headers={"User-Agent": "VeloDireto-Scraper/1.0 (contato@velodireto.app)"},
                timeout=15,
            )
            if response.status_code != 200:
                return []
            results = response.json()
            return [PlaceResult(
                place_id="", name=str(item.get("display_name", "")).split(",")[0],
                address=str(item.get("display_name", "")),
                lat=float(item["lat"]), lng=float(item["lon"]),
                category=category or str(item.get("type", "place")), source="openstreetmap",
            ) for item in results if item.get("lat") and item.get("lon")]
        except (requests.RequestException, ValueError, KeyError, TypeError):
            return []


class CityBoundsResolver:
    def __init__(self, api_key: str, budget=None, cache=None):
        self.api_key = api_key
        self.budget = budget
        self.cache = cache
        self.geocode_url = "https://maps.googleapis.com/maps/api/geocode/json"

    def get_bounds(self, city: str, state: str,
                   bounds_override=None) -> Optional[CityBounds]:
        if bounds_override is not None:
            min_lat, max_lat, min_lng, max_lng = bounds_override
            return CityBounds(name=city, state=state,
                              min_lat=min_lat, max_lat=max_lat,
                              min_lng=min_lng, max_lng=max_lng)
        if self.cache is not None:
            hit = self.cache.get(city, state)
            if hit:
                logger.info("Bounds do cache (gratis, sem Geocoding)")
                return CityBounds(name=city, state=state, **hit)
        query = f"{city}, {state}, Brasil"
        params = {"address": query, "key": self.api_key}
        try:
            if self.budget is not None:
                self.budget.check_and_debit("geocode")
            resp = requests.get(self.geocode_url, params=params, timeout=15)
            resp.raise_for_status()
            data = resp.json()
            if data["status"] != "OK" or not data["results"]:
                logger.error(f"Geocoding falhou: {data.get('status')}")
                return None
            result = data["results"][0]
            geometry = result["geometry"]
            bounds = geometry.get("bounds") or geometry.get("viewport")
            if not bounds:
                logger.error("Sem bounds/viewport no resultado")
                return None
            ne = bounds["northeast"]
            sw = bounds["southwest"]
            out = CityBounds(
                name=city,
                state=state,
                min_lat=sw["lat"],
                max_lat=ne["lat"],
                min_lng=sw["lng"],
                max_lng=ne["lng"],
            )
            if self.cache is not None:
                try:
                    self.cache.put(city, state, {
                        "min_lat": out.min_lat, "max_lat": out.max_lat,
                        "min_lng": out.min_lng, "max_lng": out.max_lng,
                    })
                except OSError as e:
                    logger.warning("Falha ao salvar cache de bounds: %s", e)
            return out
        except requests.RequestException as e:
            logger.error(f"Erro no geocoding: {e}")
            return None


class GridGenerator:
    KM_PER_DEG_LAT = 111.32

    @staticmethod
    def km_per_deg_lng(lat: float) -> float:
        return 111.32 * math.cos(math.radians(lat))

    def generate_grid(self, bounds: CityBounds, cell_km: float = 1.0) -> List[GridCell]:
        cells = []
        avg_lat = (bounds.min_lat + bounds.max_lat) / 2
        km_per_deg_lng = self.km_per_deg_lng(avg_lat)

        lat_step = cell_km / self.KM_PER_DEG_LAT
        lng_step = cell_km / km_per_deg_lng

        lat = bounds.min_lat
        row = 0
        while lat < bounds.max_lat:
            lng = bounds.min_lng
            col = 0
            while lng < bounds.max_lng:
                min_lat = lat
                min_lng = lng
                max_lat = min(lat + lat_step, bounds.max_lat)
                max_lng = min(lng + lng_step, bounds.max_lng)
                center_lat = (min_lat + max_lat) / 2
                center_lng = (min_lng + max_lng) / 2
                cell_id = f"{bounds.name}_{row}_{col}"
                cells.append(GridCell(
                    min_lat=min_lat, min_lng=min_lng,
                    max_lat=max_lat, max_lng=max_lng,
                    center_lat=center_lat, center_lng=center_lng,
                    cell_id=cell_id
                ))
                lng += lng_step
                col += 1
            lat += lat_step
            row += 1
        logger.info(f"Grade gerada: {len(cells)} células ({cell_km}km)")
        return cells


class DatabaseManager:
    def __init__(self, dsn: str):
        self.dsn = dsn
        self.conn = None

    def connect(self) -> bool:
        try:
            self.conn = psycopg2.connect(self.dsn, cursor_factory=RealDictCursor)
            self.conn.autocommit = False
            logger.info("Conectado ao PostgreSQL")
            return True
        except psycopg2.Error as e:
            logger.error(f"Erro ao conectar no banco: {e}")
            return False

    def disconnect(self):
        if self.conn:
            self.conn.close()
            self.conn = None

    def ensure_schema(self):
        """Cria coluna googlePlaceId (dedup real) se nao existir."""
        if not self.conn:
            return
        try:
            with self.conn.cursor() as cur:
                cur.execute(
                    'ALTER TABLE "ImportedPlace" '
                    'ADD COLUMN IF NOT EXISTS "googlePlaceId" TEXT'
                )
                cur.execute(
                    'CREATE UNIQUE INDEX IF NOT EXISTS '
                    '"ImportedPlace_googlePlaceId_uidx" '
                    'ON "ImportedPlace"("googlePlaceId")'
                )
            self.conn.commit()
        except psycopg2.Error as e:
            logger.warning("ensure_schema googlePlaceId: %s", e)
            self.conn.rollback()

    def upsert_place(self, place: PlaceResult, city_context: str) -> str:
        """Retorna 'saved' | 'duplicate' | 'error'."""
        if not self.conn:
            return "error"
        try:
            with self.conn.cursor() as cur:
                city = city_context.split("-")[0] if "-" in city_context else city_context
                state = city_context.split("-")[1] if "-" in city_context else "MA"
                cur.execute(
                    """
                    INSERT INTO "ImportedPlace" (
                        id, name, address, neighborhood, city, state, postcode,
                        lat, lng, category, phone, website, "openingHours",
                        source, "cityContext", "googlePlaceId",
                        active, "createdAt", "updatedAt"
                    ) VALUES (
                        %(id)s, %(name)s, %(address)s, %(neighborhood)s, %(city)s,
                        %(state)s, %(postcode)s,
                        %(lat)s, %(lng)s, %(category)s, %(phone)s, %(website)s,
                        %(opening_hours)s,
                        %(source)s, %(city_context)s, %(google_place_id)s,
                        %(active)s, NOW(), NOW()
                    )
                    ON CONFLICT ("googlePlaceId") DO NOTHING
                    RETURNING id
                    """,
                    {
                        "id": str(uuid.uuid4()),
                        "name": place.name,
                        "address": place.address,
                        "neighborhood": None,
                        "city": city,
                        "state": state,
                        "postcode": None,
                        "lat": place.lat,
                        "lng": place.lng,
                        "category": place.category,
                        "phone": place.phone,
                        "website": place.website,
                        "opening_hours": place.opening_hours,
                        "source": place.source,
                        "city_context": city_context,
                        "google_place_id": place.place_id or None,
                        "active": True,
                    },
                )
                self.conn.commit()
                return "saved" if cur.rowcount > 0 else "duplicate"
        except psycopg2.Error as e:
            logger.error("Erro ao salvar place %s: %s", place.name, e)
            self.conn.rollback()
            return "error"

    def count_places(self, city_context: str) -> int:
        if not self.conn:
            return 0
        try:
            with self.conn.cursor() as cur:
                cur.execute('SELECT COUNT(*) as cnt FROM "ImportedPlace" WHERE city_context = %s', (city_context,))
                return cur.fetchone()["cnt"]
        except psycopg2.Error:
            return 0


def scrape_city(
    api_key: str,
    db_url: str,
    city: str,
    state: str,
    category: str = "food",
    cell_km: float = 2.0,
    delay: float = 0.3,
    max_per_cell: int = 10,
    detail_mode: str = "essentials",
    dry_run: bool = False,
    budget=None,
    bounds_override=None,
    allow_pagination: bool = False,
    storage: str = "",
) -> bool:
    from economy import BoundsCache, BudgetConfig, BudgetExceeded, BudgetGuard
    base_dir = os.path.dirname(os.path.abspath(__file__))
    if budget is None:
        budget = BudgetGuard(os.path.join(base_dir, ".scraper_budget.json"),
                             BudgetConfig.from_env())
    if detail_mode not in ("essentials", "full"):
        detail_mode = budget.config.detail_mode
    if detail_mode == "full":
        logger.warning("detail_mode=full usa SKU Enterprise (caro). "
                       "Use apenas sob demanda.")
    cache = BoundsCache(os.path.join(base_dir, ".bounds_cache.json"))

    logger.info("=== Iniciando scraping: %s-%s ===", city, state)
    logger.info(budget.summary())

    # DRY-RUN: estimar sem tocar na API (nem Geocoding) nem no banco.
    if dry_run:
        if bounds_override is not None:
            min_lat, max_lat, min_lng, max_lng = bounds_override
            bounds = CityBounds(name=city, state=state, min_lat=min_lat,
                                max_lat=max_lat, min_lng=min_lng,
                                max_lng=max_lng)
            cached = True
        else:
            hit = cache.get(city, state)
            if hit:
                bounds = CityBounds(name=city, state=state, **hit)
                cached = True
            else:
                logger.error("DRY-RUN sem cache de bounds: rode 1x com --bounds "
                             "'min_lat,max_lat,min_lng,max_lng' (gratis) ou aguarde "
                             "o cache apos a 1a execucao real. Nada foi gasto.")
                return False
        grid_gen = GridGenerator()
        cells = grid_gen.generate_grid(bounds, cell_km)
        try:
            reqs, usd = budget.preflight(len(cells), 1, detail_mode,
                                         include_geocode=not cached)
        except BudgetExceeded as e:
            logger.error(str(e))
            return False
        logger.info("Pre-flight OK: %d reqs estimadas, ~US$ %.3f | modo=%s",
                    reqs, usd, detail_mode)
        logger.info("DRY-RUN: nada foi chamado na API e nada foi salvo. "
                    "Grade: %d celulas (%.1fkm), max/celula=%d.",
                    len(cells), cell_km, max_per_cell)
        return True

    # Resolver limites (cache gratis -> override gratis -> geocode pago 1x)
    resolver = CityBoundsResolver(api_key, budget=budget, cache=cache)
    try:
        bounds = resolver.get_bounds(city, state, bounds_override=bounds_override)
    except BudgetExceeded as e:
        logger.error(str(e))
        return False
    if not bounds:
        logger.error("Falha ao obter limites da cidade")
        return False

    logger.info(f"Limites: lat {bounds.min_lat:.6f}..{bounds.max_lat:.6f}, lng {bounds.min_lng:.6f}..{bounds.max_lng:.6f}")

    # Gerar grade + PRE-FLIGHT (barreira antes de gastar)
    grid_gen = GridGenerator()
    cells = grid_gen.generate_grid(bounds, cell_km)
    total_cells = len(cells)
    cached = cache.get(city, state) is not None or bounds_override is not None
    try:
        reqs, usd = budget.preflight(total_cells, 1, detail_mode,
                                     include_geocode=not cached)
    except BudgetExceeded as e:
        logger.error(str(e))
        return False
    logger.info("Pre-flight OK: %d reqs estimadas, ~US$ %.3f | modo=%s",
                reqs, usd, detail_mode)

    # Conectar destino (Cloudflare D1 remoto e/ou PostgreSQL local)
    try:
        db = create_store(storage, db_url, DatabaseManager)
    except Exception as exc:
        logger.error("Falha ao preparar o destino de gravacao: %s", exc)
        return False
    logger.info("Destino de gravacao: %s", describe_store(db))
    if not db.connect():
        logger.error("Falha ao conectar no destino: %s", describe_store(db))
        return False
    db.ensure_schema()

    client = GooglePlacesClient(api_key, budget=budget, detail_mode=detail_mode)
    sources = {item.strip().lower() for item in os.getenv("PLACES_SOURCES", "google,mapbox,osm").split(",") if item.strip()}
    mapbox = MapboxClient(os.getenv("MAPBOX_ACCESS_TOKEN", "").strip()) if "mapbox" in sources else None
    osm = OpenStreetMapClient() if "osm" in sources else None
    logger.info("Fontes ativas: %s", ", ".join(sorted(sources)))
    city_context = f"{city}-{state}"

    # Determinar tipos
    if category == "all":
        included = None
    elif category == "food":
        included = FOOD_PRESET_TYPES
    else:
        included = [category]

    # Processar células
    stats = {"cells_done": 0, "total_cells": total_cells, "places_found": 0,
             "places_saved": 0, "duplicates": 0, "errors": 0, "api_errors": 0}
    seen_ids = set()
    seen_spots = set()
    radius_m = cell_km * 1000 * 0.707

    for i, cell in enumerate(cells):
        logger.info(f"[{i+1}/{total_cells}] Célula {cell.cell_id} - Centro: {cell.center_lat:.6f}, {cell.center_lng:.6f}")

        try:
            places, next_token, _ = client.nearby_search(
                lat=cell.center_lat, lng=cell.center_lng, radius=radius_m,
                included_types=included, max_results=max_per_cell,
            ) if "google" in sources else ([], None, set())
        except BudgetExceeded as e:
            logger.error(str(e))
            break
        if next_token and not allow_pagination:
            logger.info("  nextPageToken ignorado (paginacao desligada p/ economizar; "
                        "cada pagina = nova cobranca)")

        query = f"{category if category != 'all' else 'place'} {city}, {state}, Brasil"
        if mapbox:
            places.extend(mapbox.search(query, cell.center_lat, cell.center_lng, category))
        if osm:
            places.extend(osm.search(query, cell.center_lat, cell.center_lng, category))

        def dedup_key(place: PlaceResult):
            normalized = " ".join(place.name.lower().strip().split())
            return (normalized, round(place.lat, 3), round(place.lng, 3))

        fresh = []
        for place in places:
            key = place.place_id or dedup_key(place)
            if place.place_id and place.place_id in seen_ids:
                continue
            if not place.place_id and key in seen_spots:
                continue
            if place.place_id:
                seen_ids.add(place.place_id)
            else:
                seen_spots.add(key)
            fresh.append(place)
        stats["places_found"] += len(fresh)
        if len(places) != len(fresh):
            logger.info("  %d duplicados entre celulas ignorados (sem custo extra de banco)",
                        len(places) - len(fresh))
        saved = 0
        for place in fresh:
            try:
                res = db.upsert_place(place, city_context)
                if res == "saved":
                    saved += 1
                elif res == "duplicate":
                    stats["duplicates"] += 1
                else:
                    stats["errors"] += 1
            except Exception as e:
                stats["errors"] += 1
                logger.error(f"Erro salvando {place.name}: {e}")
        stats["places_saved"] += saved

        stats["cells_done"] = i + 1

        logger.info(f"  Encontrados: {len(fresh)}, Salvos: {saved} | Total: {stats['places_found']} encontrados, {stats['places_saved']} salvos")

        time.sleep(delay)

    db.disconnect()

    exact = getattr(db, "totals", None)
    if exact:
        stats["places_saved"] = exact.get("saved", 0)
        stats["duplicates"] = exact.get("duplicates", 0)
        stats["errors"] = exact.get("errors", 0)

    logger.info(f"=== CONCLUÍDO: {city}-{state} ===")
    logger.info(f"Células: {stats['cells_done']}/{stats['total_cells']}")
    logger.info(f"Lugares encontrados: {stats['places_found']}")
    logger.info(f"Lugares salvos (novos): {stats['places_saved']}")
    logger.info(f"Duplicados ignorados: {stats['duplicates']}")
    logger.info(f"Erros de banco: {stats['errors']}")
    logger.info(budget.summary())

    return stats["cells_done"] > 0


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="Google Places Headless Scraper")
    parser.add_argument("--city", required=True, help="Cidade (ex: Imperatriz)")
    parser.add_argument("--state", required=True, help="Estado UF (ex: MA)")
    parser.add_argument("--category", default="food", help="Categoria: food, pharmacy, all, ou tipo específico")
    parser.add_argument("--cell-km", type=float, default=2.0, help="Tamanho da célula em km (2.0 = economico)")
    parser.add_argument("--delay", type=float, default=0.3, help="Delay entre requisições (s)")
    parser.add_argument("--max-per-cell", type=int, default=10, help="Max resultados por célula")
    parser.add_argument("--detail-mode", default="essentials", choices=["essentials", "full"],
                        help="essentials=SKU barato (padrao); full=telefone/site/horario (SKU caro)")
    parser.add_argument("--dry-run", action="store_true",
                        help="So estima grade+custo, NAO chama a API (R$ 0)")
    parser.add_argument("--bounds", default=None,
                        help="Limites manuais 'min_lat,max_lat,min_lng,max_lng' (gratis, sem Geocoding)")
    parser.add_argument("--allow-pagination", action="store_true",
                        help="Seguir nextPageToken (cada pagina = nova cobranca)")
    parser.add_argument("--yes", action="store_true",
                        help="Pula confirmacao interativa do pre-flight")
    parser.add_argument("--storage", default=None,
                        choices=["cloudflare", "postgres", "both"],
                        help="Destino: cloudflare=D1 remoto, postgres=local, "
                             "both=os dois (padrao: PLACES_STORAGE do .env)")
    args = parser.parse_args()

    api_key = os.getenv("GOOGLE_PLACES_API_KEY")
    db_url = os.getenv("DATABASE_URL")

    if not api_key:
        logger.error("GOOGLE_PLACES_API_KEY não configurado no .env")
        sys.exit(1)
    try:
        storage = normalize_storage(args.storage)
    except ValueError as exc:
        logger.error(str(exc))
        sys.exit(1)
    if storage in ("postgres", "both") and not db_url and not args.dry_run:
        logger.error("DATABASE_URL não configurado no .env (ou use --dry-run)")
        sys.exit(1)

    from economy import parse_bounds_arg
    bounds_override = parse_bounds_arg(args.bounds) if args.bounds else None

    if args.detail_mode == "full" and not args.yes and not args.dry_run:
        logger.warning("detail_mode=full usa SKU Enterprise (caro). "
                       "Confirme com --yes ou volte para essentials.")
        sys.exit(2)

    success = scrape_city(
        api_key=api_key,
        db_url=db_url or "",
        city=args.city,
        state=args.state.upper(),
        category=args.category,
        cell_km=args.cell_km,
        delay=args.delay,
        max_per_cell=args.max_per_cell,
        detail_mode=args.detail_mode,
        dry_run=args.dry_run,
        bounds_override=bounds_override,
        allow_pagination=args.allow_pagination,
        storage=storage,
    )

    sys.exit(0 if success else 1)
