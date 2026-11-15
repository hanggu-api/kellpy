#!/usr/bin/env python3
"""Pre-popula tiles offline para a região de Imperatriz (±50 km).

Baixa tiles do CartoDB dark_all, salva no disco local no formato do cache do
flutter_map: {cacheDir}/{z}/{x}/{y}.png

Uso:
    python3 tools/fetch_imperatriz_tiles.py [--zoom-min 12] [--zoom-max 16] [--limit 3000] [--dry-run]
"""
import argparse
import math
import os
import sys

import requests

CENTER_LAT = -5.2911702
CENTER_LNG = -47.5528533
RADIUS_KM = 50


def default_cache_dir() -> str:
    """Diretório padrão de cache do app.

    O app usa o diretório de documentos do aplicativo, mas em ambiente local o
    download manual fica mais simples em `~/.flowai/...`; esse valor pode ser
    sobrescrito via `--cache-dir` ou `FLOWAI_TILE_CACHE_DIR`.
    """
    return os.environ.get(
        "FLOWAI_TILE_CACHE_DIR",
        os.path.expanduser("~/.flowai/tiles/imperatriz-50km"),
    )


CACHE_DIR = default_cache_dir()


def latlng_to_pixel(lat: float, lng: float, zoom: int) -> tuple[int, int]:
    """Converte latitude/longitude para pixel centrado em 0 no zoom 0."""
    n = 2 ** zoom
    x = (lng + 180.0) / 360.0 * n
    lat_rad = math.radians(lat)
    y = (1.0 - math.asinh(math.tan(lat_rad)) / math.pi) / 2.0 * n
    return x, y


def pixel_to_tile(px: float) -> int:
    return int(math.floor(px))


def fetch_tile(z: int, x: int, y: int, cache_dir: str, dry_run: bool = False) -> bool:
    url = f"https://a.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png"
    if dry_run:
        print(f"  [dry-run] {url}")
        return True
    try:
        r = requests.get(url, timeout=10)
        if r.status_code == 200:
            path = os.path.join(cache_dir, f"{z}/{x}/{y}.png")
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as f:
                f.write(r.content)
            return True
        else:
            print(f"    erro {r.status_code} para {url}", file=sys.stderr)
            return False
    except requests.RequestException as exc:
        print(f"    erro rede: {exc}", file=sys.stderr)
        return False


def cover_radius(center_lat: float, center_lng: float, zoom: int,
                 radius_km: float = RADIUS_KM) -> list[tuple[int, int]]:
    """Retorna lista de tiles (x, y) que cobrem o raio em um zoom."""
    # Constante: 1 grau de latitude ~= 111.32 km
    # Para cada grau de latitude, calcula a largura da grade
    tiles = []
    px_lat, px_lng = latlng_to_pixel(center_lat, center_lng, zoom)
    # 1 km em graus de latitude
    km_per_deg_lat = 1 / 111.32
    # 1 km em graus de longitude (ajustado por cosseno da latitude)
    km_per_deg_lng = 1 / (111.32 * max(abs(math.cos(math.radians(center_lat))), 0.01))

    # Raio em graus
    kms = radius_km
    dlat = kms * km_per_deg_lat
    dlng = kms * km_per_deg_lng

    # Cobertura em pixels
    px_dlat = dlat * (2 ** zoom) / km_per_deg_lat
    px_dlng = dlng * (2 ** zoom) / km_per_deg_lng

    x0 = pixel_to_tile(px_lat - px_dlng)
    x1 = pixel_to_tile(px_lat + px_dlng)
    y0 = pixel_to_tile(px_lat - px_dlat)
    y1 = pixel_to_tile(px_lat + px_dlat)

    for x in range(x0, x1 + 1):
        for y in range(y0, y1 + 1):
            tiles.append((zoom, x, y))
    return tiles


def main() -> int:
    parser = argparse.ArgumentParser(description="Busca tiles offline para Imperatriz")
    parser.add_argument("--zoom-min", type=int, default=12, help="Zoom mínimo (12 = visão ampla)")
    parser.add_argument("--zoom-max", type=int, default=16, help="Zoom máximo (16 = detalhe)")
    parser.add_argument("--limit", type=int, default=3000, help="Máximo de tiles a buscar")
    parser.add_argument(
        "--cache-dir",
        default=default_cache_dir(),
        help="Diretório de saída do cache. Padrão: FLOWAI_TILE_CACHE_DIR ou ~/.flowai/tiles/imperatriz-50km.",
    )
    parser.add_argument("--dry-run", action="store_true", help="Só simula, não baixa")
    args = parser.parse_args()

    cache_dir = args.cache_dir
    os.makedirs(cache_dir, exist_ok=True)
    print(f"Region: Imperatriz (±{RADIUS_KM} km) | zoom {args.zoom_min}-{args.zoom_max}")
    print(f"Cache:   {cache_dir}")
    print(f"Dry-run: {args.dry_run}")
    print()

    total = 0
    for z in range(args.zoom_min, args.zoom_max + 1):
        tiles = cover_radius(CENTER_LAT, CENTER_LNG, z, RADIUS_KM)
        fetched = 0
        for (tile_z, tile_x, tile_y) in tiles:
            if args.dry_run:
                fetch_tile(tile_z, tile_x, tile_y, cache_dir, dry_run=True)
            elif fetch_tile(tile_z, tile_x, tile_y, cache_dir):
                fetched += 1
            total += 1
            if total >= args.limit:
                print(f"  ⏹ limite ({args.limit}) atingido")
                break
        print(f"Zoom {z}: {fetched} tiles novas")
        if total >= args.limit:
            break

    print(f"\nTotal: {total} tiles")
    return 0


if __name__ == "__main__":
    sys.exit(main())
