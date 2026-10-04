"""Testes do sync de datasets para o D1: mapeamento, schema evolutivo e dedup.

Nao tocam no D1 — o cliente e simulado. Rode com:
    cd places_scraper && ./venv/bin/python -m pytest test_sync_datasets_to_d1.py -q
"""

import json
import os
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import sync_datasets_to_d1 as sync  # noqa: E402


class FakeClient:
    """Cliente D1 minimo: PRAGMA, ALTER TABLE, UPSERT e batch."""

    def __init__(self, columns: Dict[str, str]):
        self.columns: Dict[str, str] = dict(columns)
        self.batches: List[List[Tuple[str, List[Any]]]] = []
        self.alters: List[str] = []

    def query(self, sql: str, params: Optional[List[Any]] = None) -> List[Dict[str, Any]]:
        # mesmo formato do D1RestClient: lista de resultados, um por statement
        if sql.startswith("PRAGMA table_info"):
            return [{"results": [{"name": n, "type": t} for n, t in self.columns.items()], "success": True}]
        if sql.startswith("ALTER TABLE"):
            self.alters.append(sql)
            parts = sql.split('"')
            self.columns[parts[3]] = parts[4].strip()
            return [{"results": [], "success": True}]
        return [{"results": [], "success": True}]

    def scalar(self, sql: str, params: Optional[List[Any]] = None) -> int:
        return 4621

    def batch(self, statements: List[Tuple[str, List[Any]]]) -> List[Dict[str, Any]]:
        self.batches.append(statements)
        return [{"success": True, "meta": {"changes": 1}} for _ in statements]


class FakeStore:
    def __init__(self, client: FakeClient):
        self.client = client

    def close(self) -> None:
        pass


def record(**overrides: Any) -> Dict[str, Any]:
    base: Dict[str, Any] = {
        "title": "Padaria do Pão",
        "placeId": "ChIJ123",
        "categoryName": "Padaria",
        "address": "R. A, 10 - Centro, Imperatriz - MA, 65900-000",
        "neighborhood": "Centro",
        "city": "Imperatriz",
        "postalCode": "65900-000",
        "state": "Maranhão",
        "location": {"lat": -5.52, "lng": -47.48},
        "openingHours": [{"day": "terça-feira", "hours": "06:00 to 11:00"}],
        "website": "https://exemplo.com",
        "phone": "+55 99 99999-0000",
        "totalScore": 4.8,
        "reviewsCount": 120,
        "imagesCount": 3,
        "description": "Padaria artesanal",
        "permanentlyClosed": False,
        "wasOpenAtScrapeTime": True,
    }
    base.update(overrides)
    return base


def test_record_values_mapeia_campos_do_crawler():
    values = sync.record_values(record(), "")
    assert values["name"] == "Padaria do Pão"
    assert values["googlePlaceId"] == "ChIJ123"
    assert values["state"] == "MA"             # "Maranhão" normalizado
    assert values["cityContext"] == "Imperatriz-MA"
    assert values["postcode"] == "65900-000"
    assert values["lat"] == -5.52
    assert values["category"] == "bakery"      # slug usado pelo backend
    assert values["openingHours"] == "terça-feira: 06:00 to 11:00"
    assert values["openNow"] == 1
    assert values["active"] == 1
    assert values["totalScore"] == 4.8
    assert values["reviewsCount"] == 120


def test_record_sem_placeid_recebe_id_estavel():
    first = sync.record_values(record(placeId=None), "")
    second = sync.record_values(record(placeId=None), "")
    assert first["googlePlaceId"].startswith("geo:")
    assert first["googlePlaceId"] == second["googlePlaceId"]


def test_record_sem_coordenada_e_descartado():
    assert sync.record_values(record(location=None), "") is None
    assert sync.record_values(record(location={"lat": 999, "lng": 0}), "") is None


def test_lista_vira_json_e_respeita_limite_de_tamanho():
    values = sync.record_values(record(additionalInfo={"Acessibilidade": [{"Entrada": True}]}), "")
    assert values["additionalInfo"] == '{"Acessibilidade":[{"Entrada":true}]}'
    values = sync.record_values(record(description="x" * 5000), "")
    assert len(values["description"]) == 1500


def test_ensure_columns_cria_so_o_que_falta():
    client = FakeClient({"id": "TEXT", "googlePlaceId": "TEXT", "totalScore": "REAL"})
    created = sync.ensure_columns(FakeStore(client), {
        "googlePlaceId": "TEXT", "totalScore": "REAL",
        "description": "TEXT", "reviewsCount": "INTEGER",
    })
    assert created == ["description TEXT", "reviewsCount INTEGER"]
    assert client.alters and "description" in client.alters[0]


def test_plan_columns_detecta_campo_novo_com_tipo_correto():
    wanted = sync.plan_columns([record(), record()], {"id": "TEXT", "name": "TEXT"})
    assert wanted["totalScore"] == "REAL"
    assert wanted["reviewsCount"] == "INTEGER"
    assert wanted["description"] == "TEXT"
    assert wanted["id"] == "TEXT"  # colunas atuais entram no plano


def test_upsert_so_grava_colunas_presentes_no_registro():
    values = sync.record_values(record(), "")
    del values["description"]
    sql, params = sync.upsert_statement(values)
    assert '"description"' not in sql
    assert "ON CONFLICT" in sql and '"googlePlaceId"' in sql
    assert len(params) == len(values)


def test_coluna_interna_underscore_nao_vai_pro_sql():
    values = sync.record_values(record(), "")
    values["_spot"] = ("x", 1.0, 2.0)
    sql, _params = sync.upsert_statement(values)
    assert "_spot" not in sql


def test_placeid_conhecido_vira_upsert_e_lugar_repetido_vira_update():
    known_spots = {("padaria do pao", -5.52, -47.48): {"googlePlaceId": "ChIJOUTRO"}}

    pending = [sync.record_values(record(), "")]
    pending[0]["_spot"] = sync.spot_key("Padaria do Pão", -5.52, -47.48)
    _statements, kinds = sync.plan_statements(pending, {"ChIJ123"}, known_spots)
    assert kinds == ["upsert"]

    pending = [sync.record_values(record(placeId="ChIJ999"), "")]
    pending[0]["_spot"] = sync.spot_key("Padaria do Pão", -5.52, -47.48)
    statements, kinds = sync.plan_statements(pending, set(), known_spots)
    assert kinds == ["update"]
    assert statements[0][0].startswith('UPDATE "ImportedPlace"')
    assert statements[0][1][-1] == "ChIJOUTRO"  # linha alvo do update


def test_dedup_dentro_do_arquivo_por_placeid_e_por_coordenada():
    outra_coordenada = record(placeId="ChIJ999", location={"lat": -5.5200004, "lng": -47.48})
    pending, skipped = sync.collect([record(), record(), outra_coordenada], "", set(), set())
    assert len(pending) == 1
    assert skipped == 2


def test_find_nearby_spot_usa_tolerancia_de_2m():
    index = sync.spot_index({("padaria", -5.52, -47.48): {"googlePlaceId": "A"}}.items())
    assert sync.find_nearby_spot(("padaria", -5.5200004, -47.48), index) is not None  # ~0.04 m
    assert sync.find_nearby_spot(("padaria", -5.5210, -47.48), index) is None         # ~110 m
    assert sync.find_nearby_spot(("outro", -5.52, -47.48), index) is None            # nome diferente


def test_load_records_ignora_resumo_do_scraper(tmp_path: Path):
    path = tmp_path / "dataset_x.json"
    path.write_text(json.dumps([record(), {"__runSummary": True, "listed": 10}]), encoding="utf-8")
    records, ignored = sync.load_records(path)
    assert len(records) == 1
    assert ignored == 1


def test_discover_files_aceita_qualquer_data_e_nome_com_sufixo(tmp_path: Path):
    for name in ("dataset_google-maps-extractor_2026-09-30_13-02-41-362.json",
                 "dataset_google-maps-extractor_2026-10-02_08-00-00-001.json",
                 "dataset_google-maps-extractor_2026-10-02_08-00-00-001 (1).json",
                 "firebase-adminsdk.json"):
        (tmp_path / name).write_text("[]", encoding="utf-8")
    found = [p.name for p in sync.discover_files(tmp_path, "dataset_*.json", [])]
    assert len(found) == 3
    assert all(name.startswith("dataset_") for name in found)
