#!/usr/bin/env python3
"""Remove lugares duplicados na ImportedPlace do D1 (mesmo nome, mesma coordenada).

O Google entrega o mesmo estabelecimento com `placeId` diferentes dependendo da
busca/página (ex.: `ChIJ...A` e `ChIJ...B` para o mesmo posto), então o indice
unico de `googlePlaceId` não basta. Aqui a chave é nome normalizado (sem acento,
caixa baixa) + coordenada dentro de `TOLERANCE_M`.

A linha mantida é a mais completa (telefone, site, horário, bairro, CEP); empate
desempata pela mais antiga. A removida é apagada de `ImportedPlace` (e de
`RideLocationSample`, se referenciar o mesmo id).

Uso:
    python dedupe_d1_places.py [--apply] [--tolerance-m 2]
"""

from __future__ import annotations

import argparse
import os
import sys
import unicodedata
from typing import Any, Dict, List, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from dotenv import load_dotenv  # noqa: E402

load_dotenv()

from cloudflare_d1 import CloudflareD1Store, D1RequestError  # noqa: E402

M_PER_DEG = 111320.0
FILL_COLUMNS = ("phone", "website", "openingHours", "neighborhood", "postcode")


def normalize_name(name: Any) -> str:
    text = unicodedata.normalize("NFD", str(name or "").lower())
    return "".join(c for c in text if unicodedata.category(c) != "Mn").strip()


def completeness(row: Dict[str, Any]) -> int:
    return sum(1 for column in FILL_COLUMNS if row.get(column))


def find_duplicates(rows: List[Dict[str, Any]], tolerance_m: float) -> List[Tuple[Dict[str, Any], Dict[str, Any], float]]:
    """Pares (mantida, removida, distancia_m) com mesmo nome normalizado e mesma posicao."""
    by_name: Dict[str, List[Dict[str, Any]]] = {}
    for row in rows:
        try:
            float(row.get("lat")), float(row.get("lng"))
        except (TypeError, ValueError):
            continue
        by_name.setdefault(normalize_name(row.get("name")), []).append(row)

    pairs = []
    for name, group in by_name.items():
        if len(group) < 2:
            continue
        group.sort(key=lambda r: (-completeness(r), str(r.get("createdAt") or ""), str(r.get("id"))))
        keep, rest = group[0], group[1:]
        for other in rest:
            distance = (
                (float(keep["lat"]) - float(other["lat"])) ** 2
                + (float(keep["lng"]) - float(other["lng"])) ** 2
            ) ** 0.5 * M_PER_DEG
            if distance <= tolerance_m:
                pairs.append((keep, other, distance))
    return pairs


def delete_place(store: CloudflareD1Store, place_id: str) -> None:
    for table in ("RideLocationSample",):
        try:
            store.client.query(f'DELETE FROM "{table}" WHERE "placeId" = ?', [place_id])
        except D1RequestError:
            pass  # tabela pode nao existir neste banco
    store.client.query('DELETE FROM "ImportedPlace" WHERE "id" = ?', [place_id])


def main() -> int:
    parser = argparse.ArgumentParser(description="Deduplica ImportedPlace no D1")
    parser.add_argument("--apply", action="store_true", help="aplica as remocoes (padrao: so o relatorio)")
    parser.add_argument("--tolerance-m", type=float, default=2.0, help="distancia maxima entre o mesmo lugar (metros)")
    args = parser.parse_args()

    store = CloudflareD1Store.from_env()
    if not store.connect():
        print("Falha ao conectar no D1", file=sys.stderr)
        return 1
    try:
        before = store.client.scalar('SELECT COUNT(*) AS c FROM "ImportedPlace"')
        rows = (store.client.query('SELECT * FROM "ImportedPlace"')[0].get("results") or [])
        pairs = find_duplicates(rows, args.tolerance_m)
        for keep, drop, distance in pairs:
            print(f"{'REMOVE' if args.apply else 'DUPLICADO'}: {drop.get('name')} "
                  f"[{drop.get('googlePlaceId')}] | manter [{keep.get('googlePlaceId')}] "
                  f"({distance:.1f} m, {distance <= args.tolerance_m})")
        if args.apply:
            for keep, drop, _distance in pairs:
                delete_place(store, str(drop.get("id")))
        after = store.client.scalar('SELECT COUNT(*) AS c FROM "ImportedPlace"')
    finally:
        store.client.close()

    print(f"\nDuplicados: {len(pairs)} | total antes: {before} | depois: {after}")
    if not args.apply and pairs:
        print("(reexecute com --apply para remover)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
