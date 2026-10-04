#!/usr/bin/env python3
"""Mostra resumo + amostra dos dados salvos no Cloudflare D1 (ImportedPlace)."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from dotenv import load_dotenv
load_dotenv()
from cloudflare_d1 import CloudflareD1Store

s = CloudflareD1Store.from_env()
assert s.connect(), "Falha ao conectar no D1"
print("Destino:", s.describe())
print("TOTAL ImportedPlace:", s.client.scalar('SELECT COUNT(*) AS c FROM "ImportedPlace"'))
print()
print("== Por cidade (cityContext) ==")
rows = s.client.query('SELECT "cityContext" AS ctx, "category" AS cat, COUNT(*) AS c FROM "ImportedPlace" GROUP BY "cityContext", "category" ORDER BY c DESC LIMIT 30')
for r in (rows[0].get("results") if rows else []):
    print(f"  {r['ctx']} | {r['cat']}: {r['c']}")
print()
print("== Amostra (10 mais recentes) ==")
rows = s.client.query('SELECT "name","address","city","category","cityContext","createdAt" FROM "ImportedPlace" ORDER BY "createdAt" DESC LIMIT 10')
for r in (rows[0].get("results") if rows else []):
    print(f"  [{r['cityContext']}/{r['category']}] {r['name']} — {r['address']} ({r['city']})")
