#!/usr/bin/env python3
"""
Coletor de dados de endereços e estabelecimentos em Imperatriz-MA.
Usa Overpass API (OpenStreetMap) e Nominatim — mesma fonte do backend.

Uso:
  python collect_imperatriz.py                    # coleta tudo
  python collect_imperatriz.py --category food    # categoria específica
  python collect_imperatriz.py --import-api       # importar para API
  python collect_imperatriz.py --export csv      # exportar CSV
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import sys
import time
from datetime import datetime, timezone
from typing import Any
from urllib.parse import urlencode, quote_plus

import requests

# ============================================================
# CONFIGURAÇÕES
# ============================================================

IMPERATRIZ_CENTER = {"lat": -5.5266, "lng": -47.4777}
IMPERATRIZ_RADIUS = 25000  # 25km — cobre toda a cidade
# Bounding box aproximado de Imperatriz-MA
IMPERATRIZ_BOUNDS = {
    "min_lat": -5.75,
    "max_lat": -5.30,
    "min_lng": -47.70,
    "max_lng": -47.25,
}

# Múltiplos endpoints Overpass com fallback
OVERPASS_ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.openstreetmap.fr/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
]
NOMINATIM_API = "https://nominatim.openstreetmap.org"
BACKEND_API = os.environ.get("VELODIRETO_API", "http://localhost:3001/api/v1")
OUTPUT_DIR = os.environ.get("OUTPUT_DIR", "data/imperatriz")
AUTH_TOKEN = os.environ.get("VELODIRETO_TOKEN", "")

REQUEST_TIMEOUT = 60
RATE_LIMIT_PAUSE = 1.0

CATEGORIES = {
    "food": {
        "label": "Restaurantes e Alimentação",
        "overpass_queries": [
            # Restaurantes
            """[out:json][timeout:45];
            (
              node["amenity"="restaurant"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="fast_food"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="cafe"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="bakery"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="food_court"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="ice_cream"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            );
            out body;""",
            # Mercearias e supermercados
            """[out:json][timeout:45];
            (
              node["shop"="convenience"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["shop"="grocery"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["shop"="supermarket"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["shop"="butcher"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["shop"="bakery"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["shop"="marketplace"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            );
            out body;""",
        ],
    },
    "health": {
        "label": "Saúde e Farmácias",
        "overpass_queries": [
            """[out:json][timeout:45];
            (
              node["amenity"="pharmacy"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="hospital"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="clinic"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="doctors"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="dentist"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="veterinary"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            );
            out body;""",
        ],
    },
    "shopping": {
        "label": "Compras e Lazer",
        "overpass_queries": [
            """[out:json][timeout:45];
            (
              node["shop"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["leisure"="fitness_centre"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["leisure"="sports_centre"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["leisure"="swimming_pool"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["leisure"="stadium"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["tourism"="attraction"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["tourism"="museum"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            );
            out body;""",
        ],
    },
    "fuel": {
        "label": "Postos de Gasolina",
        "overpass_queries": [
            """[out:json][timeout:45];
            (
              node["amenity"="fuel"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            );
            out body;""",
        ],
    },
    "grocery": {
        "label": "Supermercados e Mercados",
        "overpass_queries": [
            """[out:json][timeout:45];
            (
              node["shop"="supermarket"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["shop"="grocery"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["shop"="convenience"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["shop"="marketplace"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            );
            out body;""",
        ],
    },
    "services": {
        "label": "Serviços Gerais",
        "overpass_queries": [
            """[out:json][timeout:45];
            (
              node["amenity"="bank"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="atm"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="post_office"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="printer"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
              node["amenity"="laundry"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            );
            out body;""",
        ],
    },
}

# ============================================================
# CLASSES E FUNÇÕES UTILITÁRIAS
# ============================================================

class DataCollector:
    def __init__(self, output_dir: str):
        self.output_dir = output_dir
        os.makedirs(output_dir, exist_ok=True)
        self.session = requests.Session()
        self.session.headers.update({
            "User-Agent": "VeloDireto-DataCollector/1.0",
        })
        self.overpass_index = 0
        self.stats = {
            "total_places": 0,
            "by_category": {},
            "errors": [],
            "start_time": None,
            "end_time": None,
        }

    def _get(self, url: str, params: dict | None = None) -> dict | list | None:
        try:
            response = self.session.get(
                url, params=params, timeout=REQUEST_TIMEOUT,
            )
            response.raise_for_status()
            return response.json()
        except requests.RequestException as e:
            error_msg = f"{url}: {e}"
            self.stats["errors"].append(error_msg)
            print(f"  ❌ ERRO: {error_msg}", file=sys.stderr)
            return None

    def _overpass_query(self, query: str) -> list[dict]:
        query = query.replace("{{min_lat}}", str(IMPERATRIZ_BOUNDS["min_lat"]))
        query = query.replace("{{max_lat}}", str(IMPERATRIZ_BOUNDS["max_lat"]))
        query = query.replace("{{min_lng}}", str(IMPERATRIZ_BOUNDS["min_lng"]))
        query = query.replace("{{max_lng}}", str(IMPERATRIZ_BOUNDS["max_lng"]))

        for attempt in range(len(OVERPASS_ENDPOINTS)):
            url = OVERPASS_ENDPOINTS[self.overpass_index % len(OVERPASS_ENDPOINTS)]
            self.overpass_index += 1
            print(f"  🔍 POST {url}...")
            try:
                response = self.session.post(
                    url,
                    data={"data": query},
                    headers={"Content-Type": "application/x-www-form-urlencoded"},
                    timeout=REQUEST_TIMEOUT,
                )
                response.raise_for_status()
                result = response.json()
                time.sleep(RATE_LIMIT_PAUSE)
                if isinstance(result, dict) and "elements" in result:
                    return result["elements"]
                return result if isinstance(result, list) else []
            except Exception as e:
                error_msg = f"{url}: {e}"
                self.stats["errors"].append(error_msg)
                print(f"  ⚠️  {error_msg}")
                print(f"  ⚠️  Tentando próximo endpoint...")

        self.stats["errors"].append("Todos os endpoints Overpass falharam")
        return []

    def _nominatim_search(
        self, query: str, lat: float | None = None,
        lng: float | None = None, limit: int = 10,
    ) -> list[dict]:
        params = {
            "q": query,
            "format": "json",
            "limit": str(limit),
            "accept-language": "pt-BR",
        }
        if lat is not None and lng is not None:
            params["viewbox"] = f"{IMPERATRIZ_BOUNDS['min_lng']},{IMPERATRIZ_BOUNDS['min_lat']},{IMPERATRIZ_BOUNDS['max_lng']},{IMPERATRIZ_BOUNDS['max_lat']}"
            params["bounded"] = "1"

        print(f"  🔍 Nominatim: '{query}'...")
        result = self._get(NOMINATIM_API + "/search", params=params)
        if result is None:
            return []
        time.sleep(RATE_LIMIT_PAUSE * 2)
        return result

    def _nominatim_reverse(self, lat: float, lng: float) -> dict | None:
        params = {
            "lat": str(lat),
            "lon": str(lng),
            "format": "json",
            "addressdetails": "1",
            "accept-language": "pt-BR",
        }
        result = self._get(NOMINATIM_API + "/reverse", params=params)
        return result

    def collect_category(self, category_key: str) -> list[dict]:
        cat = CATEGORIES[category_key]
        places: list[dict] = []

        print(f"\n{'='*60}")
        print(f"📦 Categoria: {cat['label']}")
        print(f"{'='*60}")

        for i, query in enumerate(cat["overpass_queries"]):
            print(f"  Query {i+1}/{len(cat['overpass_queries'])}...")
            results = self._overpass_query(query)
            if not results:
                continue
            for item in results:
                try:
                    place = self._parse_place(item, category_key)
                    if place:
                        places.append(place)
                except Exception as e:
                    self.stats["errors"].append(f"Parse error: {e}")
                    continue
            time.sleep(RATE_LIMIT_PAUSE)

        print(f"  ✅ Coletados {len(places)} lugares")
        self.stats["by_category"][category_key] = len(places)
        self.stats["total_places"] += len(places)
        return places

    def _parse_place(self, item: dict, category: str) -> dict | None:
        lat = item.get("lat")
        lon = item.get("lon")
        if lat is None or lon is None:
            try:
                lat = float(item["lat"])
                lon = float(item["lon"])
            except (KeyError, ValueError, TypeError):
                return None

        try:
            lat = float(lat)
            lon = float(lon)
        except (ValueError, TypeError):
            return None

        tags = item.get("tags", {})
        name = tags.get("name", tags.get("name:pt", tags.get("name:en", "Sem nome")))

        address_parts = []
        house_number = tags.get("addr:housenumber", "")
        street = tags.get("addr:street", tags.get("street", ""))
        if street:
            address_parts.append(street)
            if house_number:
                address_parts.append(house_number)

        neighborhood = tags.get("addr:suburb", tags.get("addr:neighbourhood", tags.get("suburb", "")))
        city = tags.get("addr:city", tags.get("addr:town", tags.get("is_in", "Imperatriz")))
        postcode = tags.get("addr:postcode", "")

        address = ", ".join(filter(None, address_parts))
        if neighborhood:
            address += f", {neighborhood}"
        if city:
            address += f", {city}"

        phone = tags.get("phone", tags.get("contact:phone", ""))
        website = tags.get("website", tags.get("contact:website", ""))
        opening_hours = tags.get("opening_hours", "")

        place = {
            "name": name,
            "address": address,
            "neighborhood": neighborhood or None,
            "city": city or "Imperatriz",
            "postcode": postcode or None,
            "lat": lat,
            "lng": lon,
            "category": category,
            "source": "overpass_api",
            "phone": phone or None,
            "website": website or None,
            "opening_hours": opening_hours or None,
            "collected_at": datetime.now(timezone.utc).isoformat(),
        }

        if len(tags) > 0:
            place["osm_tags"] = {k: v for k, v in tags.items() if k not in ("name",)}

        return place

    def collect_services_search(self) -> list[dict]:
        print(f"\n{'='*60}")
        print(f"🔎 Buscando serviços por palavras-chave")
        print(f"{'='*60}")

        all_places: list[dict] = []

        for term in SERVICE_CATEGORIES:
            results = self._nominatim_search(
                f"{term} Imperatriz Maranhão", limit=5,
            )
            if not results:
                continue

            for r in results:
                lat_val = r.get("lat", "0")
                lon_val = r.get("lon", "0")
                try:
                    lat_f = float(lat_val)
                    lng_f = float(lon_val)
                except (ValueError, TypeError):
                    continue

                place = {
                    "name": r.get("display_name", r.get("name", "Sem nome")),
                    "address": r.get("display_name", ""),
                    "lat": lat_f,
                    "lng": lng_f,
                    "category": "service_search",
                    "search_term": term,
                    "source": "nominatim",
                    "osm_type": r.get("osm_type", ""),
                    "osm_id": r.get("osm_id", ""),
                    "collected_at": datetime.now(timezone.utc).isoformat(),
                }
                all_places.append(place)

            time.sleep(RATE_LIMIT_PAUSE * 2)

        print(f"  ✅ Coletados {len(all_places)} resultados de busca")
        self.stats["by_category"]["service_search"] = len(all_places)
        self.stats["total_places"] += len(all_places)
        return all_places

    def collect_geocoding(self) -> list[dict]:
        print(f"\n{'='*60}")
        print(f"🗺️  Geocodificação de Imperatriz")
        print(f"{'='*60}")

        street_queries = [
            "Imperatriz centro Maranhão",
            "Imperatriz Beira-Rio Maranhão",
            "Imperatriz Lagoa Maranhão",
            "Imperatriz Alto da Boa Vista Maranhão",
            "Imperatriz Jardim Tropicana Maranhão",
            "Imperatriz Cidade Nova Maranhão",
            "Imperatriz Nova Imperatriz Maranhão",
            "Imperatriz Renascença Maranhão",
            "Imperatriz Santa Terezinha Maranhão",
            "Imperatriz Aeroporto Maranhão",
            "Imperatriz Rodoviária Maranhão",
            "Imperatriz Feira Maranhão",
            "Imperatriz Estação Maranhão",
            "Imperatriz São José Maranhão",
            "Imperatriz Fátima Maranhão",
        ]

        all_places: list[dict] = []

        for query in street_queries:
            results = self._nominatim_search(query, limit=3)
            if not results:
                continue

            for r in results:
                lat_val = r.get("lat", "0")
                lon_val = r.get("lon", "0")
                try:
                    lat_f = float(lat_val)
                    lng_f = float(lon_val)
                except (ValueError, TypeError):
                    continue

                place = {
                    "name": r.get("display_name", ""),
                    "address": r.get("display_name", ""),
                    "lat": lat_f,
                    "lng": lng_f,
                    "category": "geocoding",
                    "source": "nominatim",
                    "osm_type": r.get("osm_type", ""),
                    "osm_id": r.get("osm_id", ""),
                    "collected_at": datetime.now(timezone.utc).isoformat(),
                }
                all_places.append(place)

            time.sleep(RATE_LIMIT_PAUSE * 2)

        print(f"  ✅ Geocodificados {len(all_places)} locais")
        self.stats["by_category"]["geocoding"] = len(all_places)
        self.stats["total_places"] += len(all_places)
        return all_places

    def collect_pois_overpass(self) -> list[dict]:
        print(f"\n{'='*60}")
        print(f"📍 POIs via Overpass (categorias detalhadas)")
        print(f"{'='*60}")

        overpass_queries = [
            ("amenity_cafe", """[out:json][timeout:20];
            node["amenity"="cafe"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("amenity_bank", """[out:json][timeout:20];
            node["amenity"="bank"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("amenity_post_office", """[out:json][timeout:20];
            node["amenity"="post_office"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("shop_clothes", """[out:json][timeout:20];
            node["shop"="clothes"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("shop_electronics", """[out:json][timeout:20];
            node["shop"="electronics"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("shop_jewelry", """[out:json][timeout:20];
            node["shop"="jewelry"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("leisure_park", """[out:json][timeout:20];
            node["leisure"="park"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("tourism_hotel", """[out:json][timeout:20];
            node["tourism"="hotel"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("tourism_hostel", """[out:json][timeout:20];
            node["tourism"="hostel"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
            ("amenity_taxi", """[out:json][timeout:20];
            node["amenity"="taxi"]({{min_lat}},{{min_lng}},{{max_lat}},{{max_lng}});
            out body;"""),
        ]

        all_places: list[dict] = []

        for label, query in overpass_queries:
            print(f"  🔍 {label}...")
            results = self._overpass_query(query)
            for item in results:
                place = self._parse_place(item, label)
                if place:
                    all_places.append(place)
            time.sleep(RATE_LIMIT_PAUSE)

        print(f"  ✅ Coletados {len(all_places)} POIs detalhados")
        self.stats["by_category"]["detailed_pois"] = len(all_places)
        self.stats["total_places"] += len(all_places)
        return all_places

    def reverse_geocode_batch(
        self, places: list[dict], max_: int = 50,
    ) -> list[dict]:
        print(f"\n{'='*60}")
        print(f"🔄 Reverse geocoding de {min(max_, len(places))} lugares")
        print(f"{'='*60}")

        count = 0
        for place in places:
            if count >= max_:
                break
            try:
                result = self._nominatim_reverse(place["lat"], place["lng"])
                if result and "display_name" in result:
                    place["reverse_address"] = result.get("display_name", "")
                    place["address_details"] = result.get("address", {})
                    count += 1
                    print(f"  ✅ {place['name'][:40]}...")
            except Exception:
                continue
            time.sleep(RATE_LIMIT_PAUSE)

        print(f"  ✅ Reverse geocoded: {count}")
        return places

    def save_json(self, data: list[dict], filename: str) -> str:
        filepath = os.path.join(self.output_dir, filename)
        with open(filepath, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        print(f"  💾 Salvo: {filepath}")
        return filepath

    def save_csv(self, data: list[dict], filename: str) -> str:
        filepath = os.path.join(self.output_dir, filename)
        if not data:
            return filepath

        with open(filepath, "w", encoding="utf-8", newline="") as f:
            all_keys = set()
            for item in data:
                all_keys.update(item.keys())
            writer = csv.DictWriter(
                f, fieldnames=sorted(all_keys),
                extrasaction="ignore",
            )
            writer.writeheader()
            for item in data:
                row = {}
                for k, v in item.items():
                    if isinstance(v, (dict, list)):
                        row[k] = json.dumps(v, ensure_ascii=False)
                    else:
                        row[k] = v
                writer.writerow(row)
        print(f"  💾 Salvo: {filepath}")
        return filepath

    def save_stats(self) -> str:
        self.stats["end_time"] = datetime.now(timezone.utc).isoformat()
        filepath = os.path.join(self.output_dir, "stats.json")
        with open(filepath, "w", encoding="utf-8") as f:
            json.dump(self.stats, f, ensure_ascii=False, indent=2)
        return filepath

    def save_summary(self, all_data: dict[str, list[dict]]) -> str:
        summary = {
            "project": "VeloDireto",
            "city": "Imperatriz-MA",
            "center": IMPERATRIZ_CENTER,
            "radius_meters": IMPERATRIZ_RADIUS,
            "bounds": IMPERATRIZ_BOUNDS,
            "total_places": self.stats["total_places"],
            "by_category": self.stats["by_category"],
            "collected_at": datetime.now(timezone.utc).isoformat(),
            "sources": ["overpass_api", "nominatim"],
            "categories": {k: v["label"] for k, v in CATEGORIES.items()},
        }

        for cat_key, places in all_data.items():
            summary[f"{cat_key}_count"] = len(places)

        filepath = os.path.join(self.output_dir, "summary.json")
        with open(filepath, "w", encoding="utf-8") as f:
            json.dump(summary, f, ensure_ascii=False, indent=2)
        print(f"\n📊 Resumo salvo: {filepath}")
        return filepath

    def import_to_api(self, all_data: dict[str, list[dict]]) -> dict:
        if not AUTH_TOKEN:
            print("⚠️  VELODIRETO_TOKEN não definido - importação pulada")
            print("   Use: export VELODIRETO_TOKEN='seu-token'")
            return {}

        import_results = {}
        for category, places in all_data.items():
            if not places:
                continue

            # Split into batches of 100
            for batch_start in range(0, len(places), 100):
                batch = places[batch_start:batch_start + 100]
                print(f"\n📤 Importando {len(batch)} lugares ({category}, lote {batch_start//100 + 1})...")
                payload = {
                    "places": batch,
                    "category": category,
                    "city": "Imperatriz-MA",
                }
                try:
                    response = requests.post(
                        f"{BACKEND_API}/import/places",
                        headers={
                            "Authorization": f"Bearer {AUTH_TOKEN}",
                            "Content-Type": "application/json",
                        },
                        json=payload,
                        timeout=60,
                    )
                    import_results[f"{category}_{batch_start//100}"] = {
                        "status": response.status_code,
                        "count": len(batch),
                    }
                    if response.status_code != 201:
                        print(f"  ❌ HTTP {response.status_code}: {response.text[:200]}")
                    else:
                        print(f"  ✅ Importado")
                except requests.RequestException as e:
                    import_results[f"{category}_{batch_start//100}"] = {"status": "error", "error": str(e)}
                    print(f"  ❌ Erro: {e}")

        return import_results


# ============================================================
# MAIN
# ============================================================

def main():
    parser = argparse.ArgumentParser(
        description="Coletor de dados Imperatriz-MA (Overpass/Nominatim)",
    )
    parser.add_argument(
        "--category", "-c",
        choices=list(CATEGORIES.keys()) + ["all"],
        default="all",
        help="Categoria a coletar (padrão: all)",
    )
    parser.add_argument(
        "--import-api",
        action="store_true",
        help="Importar dados para API do backend",
    )
    parser.add_argument(
        "--export", "-e",
        choices=["json", "csv", "both"],
        default="both",
        help="Formato de exportação",
    )
    parser.add_argument(
        "--reverse-geocode", "-r",
        action="store_true",
        help="Fazer reverse geocoding dos lugares coletados",
    )
    parser.add_argument(
        "--reverse-limit", "-rl",
        type=int,
        default=50,
        help="Limite de reverse geocoding",
    )
    parser.add_argument(
        "--output", "-o",
        default=OUTPUT_DIR,
        help="Diretório de saída",
    )
    parser.add_argument(
        "--token", "-t",
        default=AUTH_TOKEN,
        help="Token da API VeloDireto",
    )

    args = parser.parse_args()

    print("=" * 60)
    print("🗺️  Coletor de Dados - Imperatriz-MA")
    print(f"   Categorias: {args.category}")
    print(f"   Exportação: {args.export}")
    print(f"   Saída: {args.output}")
    print(f"   Reverse geocode: {args.reverse_geocode}")
    print(f"   Bounds: {IMPERATRIZ_BOUNDS}")
    print("=" * 60)

    collector = DataCollector(args.output)
    collector.stats["start_time"] = datetime.now(timezone.utc).isoformat()

    all_data: dict[str, list[dict]] = {}

    if args.category == "all":
        for cat_key in CATEGORIES:
            places = collector.collect_category(cat_key)
            all_data[cat_key] = places

        service_places = collector.collect_services_search()
        all_data["service_search"] = service_places

        geo_places = collector.collect_geocoding()
        all_data["geocoding"] = geo_places

        poi_places = collector.collect_pois_overpass()
        all_data["detailed_pois"] = poi_places

    else:
        places = collector.collect_category(args.category)
        all_data[args.category] = places

    # Reverse geocoding
    if args.reverse_geocode:
        all_flat: list[dict] = []
        for places in all_data.values():
            all_flat.extend(places)
        all_flat = collector.reverse_geocode_batch(
            all_flat, max_=args.reverse_limit,
        )

    # Exportar
    for cat_key, places in all_data.items():
        if args.export in ("json", "both"):
            collector.save_json(places, f"{cat_key}.json")
        if args.export in ("csv", "both"):
            collector.save_csv(places, f"{cat_key}.csv")

    # Resumo e stats
    collector.save_summary(all_data)
    collector.save_stats()

    print(f"\n{'='*60}")
    print(f"📊 RESUMO DA COLETA")
    print(f"{'='*60}")
    print(f"   Total de lugares: {collector.stats['total_places']}")
    for cat, count in collector.stats["by_category"].items():
        label = CATEGORIES.get(cat, {}).get("label", cat)
        print(f"   • {label}: {count}")
    print(f"   Erros: {len(collector.stats['errors'])}")
    if collector.stats["errors"]:
        for err in collector.stats["errors"][:5]:
            print(f"   ❌ {err[:100]}")

    # Importar para API
    if args.import_api:
        results = collector.import_to_api(all_data)
        print(f"\n📤 Resultados da importação:")
        for cat, res in results.items():
            print(f"   {cat}: {res}")

    print(f"\n✅ Coleta concluída em {args.output}")


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        print("\n⏹️  Coleta cancelada pelo usuário")
        raise SystemExit(1)
