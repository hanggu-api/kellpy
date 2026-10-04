#!/usr/bin/env python3
"""
Google Places Grid Scraper - GUI Application
Busca lugares por grade geográfica (1km) e salva no PostgreSQL para autocomplete.
"""

import os
import sys
import json
import time
import math
import threading
import queue
import logging
import uuid
from dataclasses import dataclass, field
from datetime import datetime
from typing import Optional, List, Dict, Any, Tuple
from pathlib import Path

import customtkinter as ctk
import requests
import psycopg2
from psycopg2.extras import RealDictCursor
from dotenv import load_dotenv

load_dotenv()

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from storage import (STORAGE_LABELS, create_store, describe_store,  # noqa: E402
                     normalize_storage)

ctk.set_appearance_mode("dark")
ctk.set_default_color_theme("blue")

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s - %(levelname)s - %(message)s",
    handlers=[
        logging.FileHandler("scraper.log"),
        logging.StreamHandler()
    ]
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
    "valley", "forest", "desert", "glacier", "wetland"
]

# Preset para buscar lugares de comida tipo iFood
# Nota: "food" não é suportado no includedTypes (Table A), usar restaurant + meal_takeaway + meal_delivery
FOOD_PRESET_TYPES = [
    "restaurant",       # Restaurantes gerais
    "meal_takeaway",    # Para viagem/retirada
    "meal_delivery",    # Delivery
    "cafe",             # Cafeterias
    "bakery",           # Padarias
    "bar",              # Bares/pubs que servem comida
    "ice_cream_shop",   # Sorveterias
]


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

    # Tipos válidos para includedTypes (Table A - Places API New)
    VALID_INCLUDED_TYPES = {
        "restaurant", "food", "bakery", "bar", "cafe", "meal_takeaway", "meal_delivery",
        "grocery_or_supermarket", "convenience_store", "pharmacy", "hospital", "doctor",
        "dentist", "veterinary_care", "school", "university", "library", "museum", "park",
        "gym", "beauty_salon", "hair_care", "spa", "lodging", "shopping_mall", "store",
        "clothing_store", "electronics_store", "furniture_store", "home_goods_store",
        "hardware_store", "car_dealer", "car_repair", "car_wash", "gas_station",
        "electric_vehicle_charging_station", "parking", "atm", "bank", "post_office",
        "police", "fire_station", "city_hall", "courthouse", "embassy", "government_office",
        "church", "mosque", "synagogue", "temple", "hindu_temple", "cemetery",
        "funeral_home", "insurance_agency", "lawyer", "accounting", "real_estate_agency",
        "travel_agency", "moving_company", "storage", "locksmith", "plumber", "electrician",
        "roofing_contractor", "painter", "general_contractor", "laundry", "dry_cleaning",
        "tailor", "shoe_repair", "florist", "gift_shop", "jewelry_store", "optical_store",
        "pet_store", "veterinarian", "aquarium", "zoo", "amusement_park", "water_park",
        "bowling_alley", "casino", "movie_theater", "stadium", "golf_course", "campground",
        "rv_park", "marina", "airport", "train_station", "bus_station", "subway_station",
        "light_rail_station", "taxi_stand", "transit_station", "bicycle_rental", "car_rental",
        "department_store", "supermarket", "wholesaler", "market", "liquor_store", "wine_store",
        "book_store", "music_store", "sporting_goods_store", "bicycle_store", "toy_store",
        "art_gallery", "art_studio", "dance_studio", "martial_arts", "yoga_studio",
        "pilates_studio", "swimming_pool", "tennis_court", "basketball_court", "soccer_field",
        "baseball_field", "volleyball_court", "skateboard_park", "playground", "dog_park",
        "beach", "hiking_trail", "fishing_spot", "boat_launch", "scuba_diving", "surfing_spot",
        "kayaking", "rafting", "hot_spring", "shrine", "monument", "historical_landmark",
        "viewpoint", "tourist_attraction", "national_park", "state_park", "natural_feature",
        "volcano", "cave", "waterfall", "lake", "river", "ocean", "island", "mountain",
        "valley", "forest", "desert", "glacier", "wetland", "establishment", "point_of_interest"
    }

    # Field mask: Essentials (barato) por padrao; Full (caro) sob demanda.
    # Full/legado inclui telefone+site+horario+rating => SKU Enterprise/Pro.
    PLACES_FIELD_MASK = FIELD_MASK_FULL = "places.id,places.displayName,places.formattedAddress,places.location,places.types,places.nationalPhoneNumber,places.websiteUri,places.regularOpeningHours,places.rating,places.userRatingCount"
    FIELD_MASK_ESSENTIALS = "places.id,places.displayName,places.formattedAddress,places.location,places.types"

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
    ) -> Tuple[List[PlaceResult], Optional[str]]:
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
                logger.error(f"Erro {resp.status_code}: {resp.text[:500]}")
                return [], None
            resp.raise_for_status()
            data = resp.json()
            places = data.get("places", [])
            next_token = data.get("nextPageToken")
            return [self._parse_place(p) for p in places], next_token
        except requests.HTTPError as e:
            logger.error(f"HTTP Error: {e.response.status_code} - {e.response.text[:500]}")
            return [], None
        except requests.RequestException as e:
            logger.error(f"Request Error: {type(e).__name__}: {e}")
            return [], None

    def search_text(
        self,
        query: str,
        location_bias: Optional[Dict] = None,
        max_results: int = 20,
        page_token: Optional[str] = None
    ) -> Tuple[List[PlaceResult], Optional[str]]:
        # BLOQUEADO por padrao: Text Search Enterprise (~$35/1000) e o SKU
        # mais caro. So libera com SCRAPER_ALLOW_TEXT_SEARCH=true.
        allow = os.getenv("SCRAPER_ALLOW_TEXT_SEARCH", "false").lower() == "true"
        if not allow:
            logger.error("search_text BLOQUEADO p/ economizar (Text Search Enterprise). "
                         "Ative SCRAPER_ALLOW_TEXT_SEARCH=true se realmente precisar.")
            return [], None
        url = f"{self.base_url}/places:searchText"
        headers = {
            "Content-Type": "application/json",
            "X-Goog-Api-Key": self.api_key,
            "X-Goog-FieldMask": self.field_mask
        }

        payload = {
            "textQuery": query,
            "maxResultCount": max_results,
        }
        if location_bias:
            payload["locationBias"] = location_bias
        if page_token:
            payload["pageToken"] = page_token

        try:
            self._debit("text_search")  # trava de orcamento ANTES de gastar
            resp = self.session.post(url, json=payload, headers=headers, timeout=30)
            if resp.status_code != 200:
                logger.error(f"Erro {resp.status_code}: {resp.text[:500]}")
                return [], None
            resp.raise_for_status()
            data = resp.json()
            places = data.get("places", [])
            next_token = data.get("nextPageToken")
            return [self._parse_place(p) for p in places], next_token
        except requests.HTTPError as e:
            logger.error(f"HTTP Error: {e.response.status_code} - {e.response.text[:500]}")
            return [], None
        except requests.RequestException as e:
            logger.error(f"Request Error: {type(e).__name__}: {e}")
            return [], None

    def _parse_place(self, data: Dict) -> PlaceResult:
        location = data.get("location", {})
        hours = data.get("regularOpeningHours", {})
        
        name = data.get("displayName", {}).get("text", "")
        types = data.get("types", ["establishment"])
        category = types[0] if types else "establishment"
        
        # Inteligência de Categorização de Comida
        name_lower = name.lower()
        food_types = {"restaurant", "food", "meal_takeaway", "meal_delivery", "cafe", "bakery", "bar", "ice_cream_shop", "hamburger_restaurant", "pizza_restaurant", "fast_food_restaurant"}
        
        if any(t in food_types for t in types):
            if 'pizza' in name_lower or 'pizzaria' in name_lower: category = 'pizza'
            elif 'espetinho' in name_lower or 'espeto' in name_lower or 'churras' in name_lower: category = 'espetinho'
            elif 'hamburg' in name_lower or 'burger' in name_lower or 'burguer' in name_lower: category = 'burger'
            elif 'sorvet' in name_lower or 'gelat' in name_lower: category = 'ice_cream'
            elif 'açai' in name_lower or 'açaí' in name_lower or 'acai' in name_lower: category = 'acai'
            elif 'padaria' in name_lower or 'panificadora' in name_lower: category = 'bakery'
            elif 'cafe' in name_lower or 'café' in name_lower: category = 'cafe'
            else:
                for t in types:
                    if 'pizza' in t: category = 'pizza'; break
                    if 'hamburger' in t: category = 'burger'; break
                    if 'ice_cream' in t: category = 'ice_cream'; break
                    if 'cafe' in t: category = 'cafe'; break
                    if 'bakery' in t: category = 'bakery'; break
                    if 'fast_food' in t: category = 'fast_food'; break
                else:
                    if category in ['meal_takeaway', 'meal_delivery']: category = 'fast_food'
                    elif category not in ['bar', 'cafe', 'bakery']: category = 'restaurant'

        return PlaceResult(
            place_id=data.get("id", ""),
            name=name,
            address=data.get("formattedAddress", ""),
            lat=location.get("latitude", 0.0),
            lng=location.get("longitude", 0.0),
            category=category,
            phone=data.get("nationalPhoneNumber"),
            website=data.get("websiteUri"),
            opening_hours="; ".join(hours.get("weekdayDescriptions", [])) if hours else None,
            rating=data.get("rating"),
            user_ratings_total=data.get("userRatingCount"),
        )


class CityBoundsResolver:
    def __init__(self, api_key: str, budget=None, cache=None):
        self.api_key = api_key
        self.budget = budget
        self.cache = cache
        self.geocode_url = "https://maps.googleapis.com/maps/api/geocode/json"

    def get_bounds(self, city: str, state: str) -> Optional[CityBounds]:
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
                cur.execute("""
                    INSERT INTO "ImportedPlace" (
                        id, name, address, neighborhood, city, state, postcode,
                        lat, lng, category, phone, website, "openingHours",
                        source, "cityContext", "googlePlaceId",
                        active, "createdAt", "updatedAt"
                    ) VALUES (
                        %(id)s, %(name)s, %(address)s, %(neighborhood)s, %(city)s, %(state)s, %(postcode)s,
                        %(lat)s, %(lng)s, %(category)s, %(phone)s, %(website)s, %(opening_hours)s,
                        %(source)s, %(city_context)s, %(google_place_id)s,
                        %(active)s, NOW(), NOW()
                    )
                    ON CONFLICT ("googlePlaceId") DO NOTHING
                    RETURNING id
                """, {
                    "id": str(uuid.uuid4()),
                    "name": place.name,
                    "address": place.address,
                    "neighborhood": None,
                    "city": city_context.split("-")[0] if "-" in city_context else city_context,
                    "state": city_context.split("-")[1] if "-" in city_context else "MA",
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
                })
                self.conn.commit()
                return "saved" if cur.rowcount > 0 else "duplicate"
        except psycopg2.Error as e:
            logger.error(f"Erro ao salvar place {place.name}: {e}")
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


class ScraperWorker:
    def __init__(
        self,
        client: GooglePlacesClient,
        db: DatabaseManager,
        bounds: CityBounds,
        category: str,
        cell_km: float = 2.0,
        delay: float = 0.3,
        max_per_cell: int = 10,
        progress_queue: Optional[queue.Queue] = None,
        allow_pagination: bool = False,
    ):
        self.client = client
        self.db = db
        self.bounds = bounds
        self.category = category
        self.cell_km = cell_km
        self.delay = delay
        self.max_per_cell = max_per_cell
        self.progress_queue = progress_queue
        self.allow_pagination = allow_pagination
        self.grid_gen = GridGenerator()
        self.running = False
        self.paused = False
        self.stats = {"cells_done": 0, "total_cells": 0, "places_found": 0, "places_saved": 0, "duplicates": 0, "errors": 0, "api_errors": 0}

    def run(self):
        from economy import BudgetExceeded
        self.running = True
        cells = self.grid_gen.generate_grid(self.bounds, self.cell_km)
        self.stats["total_cells"] = len(cells)
        city_context = f"{self.bounds.name}-{self.bounds.state}"
        seen_ids = set()

        for i, cell in enumerate(cells):
            if not self.running:
                break
            while self.paused and self.running:
                time.sleep(0.5)

            # Raio = diagonal da célula / 2 ≈ cell_km * 0.707 km
            radius_m = self.cell_km * 1000 * 0.707

            # Determinar tipos a buscar
            if self.category == "all":
                included = None
            elif self.category == "food":
                included = FOOD_PRESET_TYPES
            else:
                included = [self.category]

            try:
                places, next_token = self.client.nearby_search(
                    lat=cell.center_lat,
                    lng=cell.center_lng,
                    radius=radius_m,
                    included_types=included,
                    max_results=self.max_per_cell
                )
            except BudgetExceeded as e:
                logger.error(str(e))
                if self.progress_queue:
                    self.progress_queue.put(("budget_blocked", str(e)))
                break
            if next_token and not self.allow_pagination:
                logger.info("nextPageToken ignorado (paginacao desligada p/ economizar)")

            if not places and radius_m > 0:
                # Verificar se foi erro real vs 0 resultados
                pass  # O client já loga o erro

            fresh = [p for p in places if p.place_id not in seen_ids]
            for p in fresh:
                seen_ids.add(p.place_id)
            self.stats["places_found"] += len(fresh)
            saved = 0
            for place in fresh:
                try:
                    res = self.db.upsert_place(place, city_context)
                    if res == "saved":
                        saved += 1
                    elif res == "duplicate":
                        self.stats["duplicates"] += 1
                    else:
                        self.stats["errors"] += 1
                except Exception as e:
                    self.stats["errors"] += 1
                    logger.error(f"Erro salvando {place.name}: {e}")
            self.stats["places_saved"] += saved

            self.stats["cells_done"] = i + 1
            if self.progress_queue:
                self.progress_queue.put(("progress", self.stats.copy()))

            time.sleep(self.delay)

        # Fecha o destino: o Cloudflare D1 grava o lote pendente aqui
        try:
            self.db.disconnect()
        except Exception as exc:
            logger.warning(f"Falha ao fechar destino: {exc}")
        exact = getattr(self.db, "totals", None)
        if exact:
            self.stats["places_saved"] = exact.get("saved", 0)
            self.stats["duplicates"] = exact.get("duplicates", 0)
            self.stats["errors"] = exact.get("errors", 0)

        if self.progress_queue:
            self.progress_queue.put(("done", self.stats.copy()))
        self.running = False

    def stop(self):
        self.running = False

    def pause(self):
        self.paused = True

    def resume(self):
        self.paused = False


class ScraperApp(ctk.CTk):
    def __init__(self):
        super().__init__()
        self.title("Google Places Grid Scraper")
        self.geometry("1060x920")
        self.minsize(950, 750)

        self.api_key = os.getenv("GOOGLE_PLACES_API_KEY", "")
        self.db_dsn = os.getenv("DATABASE_URL", "")
        self.worker: Optional[ScraperWorker] = None
        self.worker_thread: Optional[threading.Thread] = None
        self.progress_queue: queue.Queue = queue.Queue()
        self.bounds: Optional[CityBounds] = None

        self._build_ui()
        self._load_env()
        self._poll_progress()

    def _build_ui(self):
        self.grid_columnconfigure(0, weight=1)
        self.grid_rowconfigure(1, weight=1)
        self.grid_rowconfigure(3, weight=1)

        # Header
        header = ctk.CTkFrame(self, corner_radius=0)
        header.grid(row=0, column=0, sticky="ew", padx=10, pady=10)
        header.grid_columnconfigure(1, weight=1)
        ctk.CTkLabel(header, text="🗺️ Google Places Grid Scraper", font=ctk.CTkFont(size=20, weight="bold")).grid(row=0, column=0, columnspan=3, pady=10)

        # Config Frame (com rolagem: cabe em tela pequena sem esconder botoes)
        config_frame = ctk.CTkScrollableFrame(self, height=520)
        config_frame.grid(row=1, column=0, sticky="nsew", padx=10, pady=(0, 10))
        config_frame.grid_columnconfigure(1, weight=1)

        # API Key
        ctk.CTkLabel(config_frame, text="Google Places API Key:").grid(row=0, column=0, sticky="w", padx=10, pady=5)
        self.api_key_entry = ctk.CTkEntry(config_frame, show="*", placeholder_text="AIzaSy...")
        self.api_key_entry.grid(row=0, column=1, sticky="ew", padx=10, pady=5)
        if self.api_key:
            self.api_key_entry.insert(0, self.api_key)

        # Database URL
        ctk.CTkLabel(config_frame, text="PostgreSQL DATABASE_URL:").grid(row=1, column=0, sticky="w", padx=10, pady=5)
        self.db_url_entry = ctk.CTkEntry(config_frame, placeholder_text="postgresql://user:pass@host:5432/db")
        self.db_url_entry.grid(row=1, column=1, sticky="ew", padx=10, pady=5)
        if self.db_dsn:
            self.db_url_entry.insert(0, self.db_dsn)

        # City / State
        ctk.CTkLabel(config_frame, text="Cidade:").grid(row=2, column=0, sticky="w", padx=10, pady=5)
        self.city_entry = ctk.CTkEntry(config_frame, placeholder_text="Ex: Imperatriz")
        self.city_entry.grid(row=2, column=1, sticky="ew", padx=10, pady=5)

        ctk.CTkLabel(config_frame, text="Estado (UF):").grid(row=3, column=0, sticky="w", padx=10, pady=5)
        self.state_entry = ctk.CTkEntry(config_frame, placeholder_text="Ex: MA", width=80)
        self.state_entry.grid(row=3, column=1, sticky="w", padx=10, pady=5)

        # Category - "food" primeiro para busca tipo iFood
        ctk.CTkLabel(config_frame, text="Categoria (tipo do lugar):").grid(row=4, column=0, sticky="w", padx=10, pady=5)
        self.category_var = ctk.StringVar(value="food")
        combo_values = ["food"] + GOOGLE_PLACE_TYPES
        self.category_combo = ctk.CTkComboBox(config_frame, values=combo_values, variable=self.category_var, width=300)
        self.category_combo.grid(row=4, column=1, sticky="w", padx=10, pady=5)
        ctk.CTkLabel(config_frame, text="food = restaurantes/lanchonetes/delivery (iFood)", text_color="gray").grid(row=4, column=2, sticky="w", padx=5)

        # Grid Settings
        ctk.CTkLabel(config_frame, text="Tamanho da célula (km):").grid(row=5, column=0, sticky="w", padx=10, pady=5)
        self.cell_km_var = ctk.StringVar(value="2.0")
        self.cell_km_entry = ctk.CTkEntry(config_frame, textvariable=self.cell_km_var, width=80)
        self.cell_km_entry.grid(row=5, column=1, sticky="w", padx=10, pady=5)

        ctk.CTkLabel(config_frame, text="Delay entre requisições (s):").grid(row=6, column=0, sticky="w", padx=10, pady=5)
        self.delay_var = ctk.StringVar(value="0.3")
        self.delay_entry = ctk.CTkEntry(config_frame, textvariable=self.delay_var, width=80)
        self.delay_entry.grid(row=6, column=1, sticky="w", padx=10, pady=5)

        ctk.CTkLabel(config_frame, text="Max resultados por célula:").grid(row=7, column=0, sticky="w", padx=10, pady=5)
        self.max_per_cell_var = ctk.StringVar(value="10")
        self.max_per_cell_entry = ctk.CTkEntry(config_frame, textvariable=self.max_per_cell_var, width=80)
        self.max_per_cell_entry.grid(row=7, column=1, sticky="w", padx=10, pady=5)

        ctk.CTkLabel(config_frame, text="Detalhe (custo):").grid(row=8, column=0, sticky="w", padx=10, pady=5)
        self.detail_var = ctk.StringVar(value=os.getenv("SCRAPER_DETAIL_MODE", "essentials"))
        self.detail_combo = ctk.CTkComboBox(config_frame, values=["essentials", "full"],
                                            variable=self.detail_var, width=200)
        self.detail_combo.grid(row=8, column=1, sticky="w", padx=10, pady=5)
        ctk.CTkLabel(config_frame, text="essentials=barato / full=caro (tel+site+horario)",
                     text_color="orange").grid(row=8, column=2, sticky="w", padx=5)

        # Destino da gravação (backend remoto Cloudflare D1 / PostgreSQL local)
        ctk.CTkLabel(config_frame, text="Destino:").grid(row=9, column=0, sticky="w", padx=10, pady=5)
        self._label_to_storage = {label: code for code, label in STORAGE_LABELS.items()}
        self.storage_var = ctk.StringVar(value=STORAGE_LABELS[normalize_storage()])
        self.storage_combo = ctk.CTkComboBox(
            config_frame,
            values=[STORAGE_LABELS["cloudflare"], STORAGE_LABELS["postgres"], STORAGE_LABELS["both"]],
            variable=self.storage_var, width=300)
        self.storage_combo.grid(row=9, column=1, sticky="w", padx=10, pady=5)
        ctk.CTkLabel(config_frame, text="Cloudflare D1 = backend remoto",
                     text_color="gray").grid(row=9, column=2, sticky="w", padx=5)

        ctk.CTkLabel(config_frame, text="Cloudflare API token:").grid(row=10, column=0, sticky="w", padx=10, pady=5)
        self.cf_token_entry = ctk.CTkEntry(config_frame, show="*",
                                           placeholder_text="Token com permissão D1 Edit")
        self.cf_token_entry.grid(row=10, column=1, sticky="ew", padx=10, pady=5)
        _env_token = os.getenv("CLOUDFLARE_API_TOKEN", "").strip()
        if _env_token:
            self.cf_token_entry.insert(0, _env_token)
        ctk.CTkLabel(config_frame, text="Vazio = usa a credencial do wrangler (temporária)",
                     text_color="gray").grid(row=10, column=2, sticky="w", padx=5)

        # Buttons
        btn_frame = ctk.CTkFrame(config_frame, fg_color="transparent")
        btn_frame.grid(row=11, column=0, columnspan=3, pady=15)
        self.btn_resolve = ctk.CTkButton(btn_frame, text="🔍 Obter Limites da Cidade", command=self._resolve_bounds)
        self.btn_resolve.pack(side="left", padx=5)
        self.btn_start = ctk.CTkButton(btn_frame, text="▶️ Iniciar Scraping", command=self._start_scraping, fg_color="#2e7d32", hover_color="#1b5e20")
        self.btn_start.pack(side="left", padx=5)
        self.btn_pause = ctk.CTkButton(btn_frame, text="⏸️ Pausar", command=self._pause_scraping, state="disabled")
        self.btn_pause.pack(side="left", padx=5)
        self.btn_stop = ctk.CTkButton(btn_frame, text="⏹️ Parar", command=self._stop_scraping, state="disabled", fg_color="#c62828", hover_color="#b71c1c")
        self.btn_stop.pack(side="left", padx=5)

        # Bounds info
        self.bounds_label = ctk.CTkLabel(config_frame, text="Limites: não definidos", text_color="gray")
        self.bounds_label.grid(row=12, column=0, columnspan=3, sticky="w", padx=10, pady=5)
        self.budget_label = ctk.CTkLabel(config_frame, text="Orçamento: —", text_color="green")
        self.budget_label.grid(row=13, column=0, columnspan=3, sticky="w", padx=10, pady=5)

        # Progress
        progress_frame = ctk.CTkFrame(self)
        progress_frame.grid(row=2, column=0, sticky="ew", padx=10, pady=(0, 10))
        progress_frame.grid_columnconfigure(0, weight=1)

        self.progress_bar = ctk.CTkProgressBar(progress_frame)
        self.progress_bar.grid(row=0, column=0, sticky="ew", padx=10, pady=10)
        self.progress_bar.set(0)

        self.progress_label = ctk.CTkLabel(progress_frame, text="Aguardando...")
        self.progress_label.grid(row=1, column=0, padx=10, pady=(0, 10))

        # Log
        log_frame = ctk.CTkFrame(self)
        log_frame.grid(row=3, column=0, sticky="nsew", padx=10, pady=(0, 10))
        log_frame.grid_columnconfigure(0, weight=1)
        log_frame.grid_rowconfigure(0, weight=1)
        self.log_text = ctk.CTkTextbox(log_frame, height=200, font=ctk.CTkFont(family="Consolas", size=11))
        self.log_text.grid(row=0, column=0, sticky="nsew", padx=5, pady=5)

    def _load_env(self):
        if self.api_key:
            self._log(f"API Key carregada do .env: {self.api_key[:10]}...")
        if self.db_dsn:
            self._log("DATABASE_URL carregada do .env")
        try:
            choice = normalize_storage()
            self._log(f"Destino padrão: {STORAGE_LABELS[choice]}")
            if os.getenv("CLOUDFLARE_ACCOUNT_ID", "").strip() and \
                    os.getenv("CLOUDFLARE_D1_DATABASE_ID", "").strip():
                self._log("Cloudflare D1 configurado no .env (conta e banco encontrados)")
            if os.getenv("CLOUDFLARE_API_TOKEN", "").strip():
                self._log("Cloudflare API token carregado do .env")
            else:
                self._log("Cloudflare API token ausente: usando credencial do wrangler (temporária)")
        except ValueError as exc:
            self._log(f"⚠️ {exc}")
        try:
            import sys as _sys
            _sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
            from economy import BudgetConfig, BudgetGuard
            base = os.path.dirname(os.path.abspath(__file__))
            g = BudgetGuard(os.path.join(base, ".scraper_budget.json"),
                            BudgetConfig.from_env())
            self.budget_label.configure(text=g.summary())
        except Exception:
            pass

    def _log(self, msg: str):
        timestamp = datetime.now().strftime("%H:%M:%S")
        self.log_text.insert("end", f"[{timestamp}] {msg}\n")
        self.log_text.see("end")
        logger.info(msg)

    def _resolve_bounds(self):
        api_key = self.api_key_entry.get().strip()
        city = self.city_entry.get().strip()
        state = self.state_entry.get().strip().upper()
        if not api_key or not city or not state:
            self._log("❌ Preencha API Key, Cidade e Estado")
            return

        self.btn_resolve.configure(state="disabled")
        self._log(f"Resolvendo limites para {city}, {state}...")

        def task():
            import sys as _sys
            _sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
            from economy import BoundsCache, BudgetConfig, BudgetExceeded, BudgetGuard
            base = os.path.dirname(os.path.abspath(__file__))
            budget = BudgetGuard(os.path.join(base, ".scraper_budget.json"),
                                 BudgetConfig.from_env())
            cache = BoundsCache(os.path.join(base, ".bounds_cache.json"))
            resolver = CityBoundsResolver(api_key, budget=budget, cache=cache)
            try:
                bounds = resolver.get_bounds(city, state)
            except BudgetExceeded as e:
                self.after(0, lambda: self._log(f"⛔ {e}"))
                self.after(0, lambda: self.btn_resolve.configure(state="normal"))
                return
            if bounds:
                self.bounds = bounds
                self.after(0, lambda: self._on_bounds_resolved(bounds))
            else:
                self.after(0, lambda: self._on_bounds_failed())

        threading.Thread(target=task, daemon=True).start()

    def _on_bounds_resolved(self, bounds: CityBounds):
        self.bounds_label.configure(
            text=f"Limites: {bounds.min_lat:.6f},{bounds.min_lng:.6f} → {bounds.max_lat:.6f},{bounds.max_lng:.6f}"
        )
        self._log(f"✅ Limites obtidos: {bounds.name}, {bounds.state}")
        self._log(f"   Lat: {bounds.min_lat:.6f} a {bounds.max_lat:.6f}")
        self._log(f"   Lng: {bounds.min_lng:.6f} a {bounds.max_lng:.6f}")
        self.btn_resolve.configure(state="normal")

    def _on_bounds_failed(self):
        self._log("❌ Falha ao obter limites da cidade")
        self.btn_resolve.configure(state="normal")

    def _start_scraping(self):
        api_key = self.api_key_entry.get().strip()
        db_url = self.db_url_entry.get().strip()
        city = self.city_entry.get().strip()
        state = self.state_entry.get().strip().upper()
        category = self.category_var.get().strip()
        cf_token = self.cf_token_entry.get().strip()
        storage = self._label_to_storage.get(
            self.storage_var.get().strip(), "cloudflare")

        if not all([api_key, city, state, category]):
            self._log("❌ Preencha API Key, Cidade, Estado e Categoria")
            return
        if storage in ("postgres", "both") and not db_url:
            self._log("❌ Destino PostgreSQL exige o campo DATABASE_URL")
            return
        if cf_token:
            os.environ["CLOUDFLARE_API_TOKEN"] = cf_token
        if not self.bounds:
            self._log("❌ Obtenha os limites da cidade primeiro")
            return

        try:
            cell_km = float(self.cell_km_var.get())
            delay = float(self.delay_var.get())
            max_per_cell = int(self.max_per_cell_var.get())
        except ValueError:
            self._log("❌ Valores numéricos inválidos")
            return
        detail_mode = self.detail_var.get().strip().lower()
        if detail_mode not in ("essentials", "full"):
            detail_mode = "essentials"
        if detail_mode == "full":
            self._log("⚠️ detail_mode=full usa SKU Enterprise (caro). "
                      "Prefira essentials para caber na cota gratuita.")

        import sys as _sys
        _sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        from economy import BoundsCache, BudgetConfig, BudgetExceeded, BudgetGuard
        base = os.path.dirname(os.path.abspath(__file__))
        budget = BudgetGuard(os.path.join(base, ".scraper_budget.json"),
                             BudgetConfig.from_env())
        try:
            reqs, usd = budget.preflight(
                GridGenerator().generate_grid(self.bounds, cell_km).__len__(),
                1, detail_mode, include_geocode=False)
        except BudgetExceeded as e:
            self._log(f"⛔ {e}")
            return
        self._log(f"💰 Pre-flight OK: ~{reqs} reqs, ~US$ {usd:.3f} | modo={detail_mode}")
        self._log(f"💰 {budget.summary()}")

        self._log(f"🚀 Iniciando scraping: {city}-{state}, categoria={category}, célula={cell_km}km")

        self.btn_start.configure(state="disabled")
        self.btn_pause.configure(state="normal")
        self.btn_stop.configure(state="normal")
        self.progress_bar.set(0)

        client = GooglePlacesClient(api_key, budget=budget, detail_mode=detail_mode)
        try:
            db = create_store(storage, db_url, DatabaseManager)
        except Exception as exc:
            self._log(f"❌ Falha ao preparar o destino "
                      f"({STORAGE_LABELS.get(storage, storage)}): {exc}")
            self.btn_start.configure(state="normal")
            self.btn_pause.configure(state="disabled")
            self.btn_stop.configure(state="disabled")
            return
        self._log(f"📦 Destino: {describe_store(db)}")
        if not db.connect():
            self._log(f"❌ Falha ao conectar no destino: {describe_store(db)}")
            self.btn_start.configure(state="normal")
            self.btn_pause.configure(state="disabled")
            self.btn_stop.configure(state="disabled")
            return
        db.ensure_schema()

        self.worker = ScraperWorker(
            client=client,
            db=db,
            bounds=self.bounds,
            category=category,
            cell_km=cell_km,
            delay=delay,
            max_per_cell=max_per_cell,
            progress_queue=self.progress_queue
        )
        self.worker_thread = threading.Thread(target=self._worker_wrapper, daemon=True)
        self.worker_thread.start()

    def _worker_wrapper(self):
        try:
            self.worker.run()
        finally:
            if self.worker and self.worker.db:
                self.worker.db.disconnect()

    def _pause_scraping(self):
        if self.worker:
            if self.worker.paused:
                self.worker.resume()
                self.btn_pause.configure(text="⏸️ Pausar")
                self._log("▶️ Retomado")
            else:
                self.worker.pause()
                self.btn_pause.configure(text="▶️ Retomar")
                self._log("⏸️ Pausado")

    def _stop_scraping(self):
        if self.worker:
            self.worker.stop()
            self._log("⏹️ Parando...")
            self.btn_stop.configure(state="disabled")

    def _poll_progress(self):
        try:
            while True:
                msg_type, data = self.progress_queue.get_nowait()
                if msg_type == "progress":
                    stats = data
                    total = stats["total_cells"]
                    done = stats["cells_done"]
                    pct = done / total if total > 0 else 0
                    self.progress_bar.set(pct)
                    self.progress_label.configure(
                        text=f"Célula {done}/{total} ({pct*100:.1f}%) | "
                             f"Encontrados: {stats['places_found']} | "
                             f"Salvos: {stats['places_saved']} | "
                             f"Erros DB: {stats['errors']} | "
                             f"Erros API: {stats.get('api_errors', 0)}"
                    )
                elif msg_type == "done":
                    stats = data
                    self._log(f"✅ Concluído! Células: {stats['cells_done']}/{stats['total_cells']}, "
                              f"Encontrados: {stats['places_found']}, Salvos: {stats['places_saved']}, "
                              f"Duplicados: {stats.get('duplicates', 0)}")
                    self.progress_bar.set(1.0)
                    self.btn_start.configure(state="normal")
                    self.btn_pause.configure(state="disabled")
                    self.btn_stop.configure(state="disabled")
                elif msg_type == "budget_blocked":
                    self._log(f"⛔ BLOQUEIO DE ORÇAMENTO (nada mais foi gasto): {data}")
                    self.btn_start.configure(state="normal")
                    self.btn_pause.configure(state="disabled")
                    self.btn_stop.configure(state="disabled")
        except queue.Empty:
            pass
        self.after(200, self._poll_progress)


def main():
    app = ScraperApp()
    app.mainloop()


if __name__ == "__main__":
    main()