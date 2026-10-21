"""Testes do importador do Restaurant Guru: leitura, mapeamento e geocoding.

Nao tocam no D1 nem na rede — o cliente D1 e o requests sao simulados. Rode com:
    cd places_scraper && ./venv/bin/python -m pytest test_import_restaurantguru_to_d1.py -q
"""

import json
import os
import sqlite3
import sys
from pathlib import Path
from typing import Any, Dict, List

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import import_restaurantguru_to_d1 as rg  # noqa: E402


def record(**overrides: Any) -> Dict[str, Any]:
    base: Dict[str, Any] = {
        "position": 1,
        "rg_id": "112989701",
        "name": "1600 Pizza Napoletana",
        "type": "Pizzeria, Restaurant",
        "rating": 4.9,
        "votes": 981,
        "phone": "+5599985551010",
        "street_address": "R. Godofredo Viana, 193",
        "neighborhood": "Imperatriz",
        "region": "Maranhão",
        "country": "Brasil",
        "latitude": "-5.52787840",
        "longitude": "-47.48970410",
        "menu_url": "https://restaurantguru.com.br/menu",
        "opening_hours": "Tu 18:00-22:00; We 18:00-22:00",
        "same_as": "https://linktr.ee/1600pizzanapolitana",
        "image": "https://img02.restaurantguru.com/x.jpg",
    }
    base.update(overrides)
    return base


# --------------------------------------------------------------------------- leitura


def test_le_csv_com_bom_no_header(tmp_path: Path):
    path = tmp_path / "dados.csv"
    path.write_text(
        "﻿position,rg_id,name,type,latitude,longitude\n"
        '1,112989701,"1600 Pizza",Pizzeria,-5.52787840,-47.48970410\n',
        encoding="utf-8",
    )
    rows = rg.load_records(path)
    assert len(rows) == 1
    assert rows[0]["name"] == "1600 Pizza"   # BOM nao sujou o primeiro campo
    assert rows[0]["rg_id"] == "112989701"


def test_le_sqlite(tmp_path: Path):
    path = tmp_path / "dados.sqlite"
    connection = sqlite3.connect(path)
    connection.execute(
        "CREATE TABLE lugares (rg_id TEXT, name TEXT, type TEXT, latitude TEXT, longitude TEXT)"
    )
    connection.execute(
        "INSERT INTO lugares VALUES ('1', 'Pizzaria X', 'Pizzeria', '-5.5', '-47.4')"
    )
    connection.commit()
    connection.close()

    rows = rg.load_records(path)
    assert len(rows) == 1
    assert rows[0]["name"] == "Pizzaria X"


def test_le_json(tmp_path: Path):
    path = tmp_path / "dados.json"
    path.write_text(json.dumps([record()]), encoding="utf-8")
    assert len(rg.load_records(path)) == 1


# ---------------------------------------------------------------------- mapeamento


def test_place_id_usa_prefixo_rg():
    place = rg.place_from_record(record())
    assert place["placeId"] == "rg:112989701"
    assert not place["placeId"].startswith(("ChIJ", "geo:"))


def test_endereco_e_estado_normalizados():
    place = rg.place_from_record(record())
    assert place["address"] == "R. Godofredo Viana, 193"
    assert place["state"] == "Maranhão"      # build_row normaliza para MA
    assert place["neighborhood"] == "Imperatriz"
    assert place["city"] == "Imperatriz"


def test_same_as_vira_website():
    assert rg.place_from_record(record())["website"] == "https://linktr.ee/1600pizzanapolitana"


def test_categoria_usa_primeiro_rotulo():
    assert rg.place_from_record(record())["categoryName"] == "Pizzeria"


def test_categoria_cai_no_slug_do_backend():
    rows, skipped = rg.build_rows_from_places([rg.place_from_record(record())], "Imperatriz-MA")
    assert skipped == 0
    assert rows[0]["params"][10] == "pizza"   # slug consumido pelo worker.ts


def test_coordenada_invalida_nao_vira_location():
    assert "location" not in rg.place_from_record(record(latitude="", longitude=""))
    assert "location" not in rg.place_from_record(record(latitude="abc", longitude="-47.4"))
    assert "location" not in rg.place_from_record(record(latitude="999", longitude="-47.4"))


def test_coordenada_valida_vira_location():
    place = rg.place_from_record(record())
    assert place["location"] == {"lat": -5.5278784, "lng": -47.4897041}


def test_opening_hours_usa_dias_em_portugues():
    hours = rg.parse_opening_hours("Tu 18:00-22:00; We 18:00-22:00")
    assert hours == [
        {"day": "terça-feira", "hours": "18:00-22:00"},
        {"day": "quarta-feira", "hours": "18:00-22:00"},
    ]


def test_opening_hours_vazio():
    assert rg.parse_opening_hours("") == []
    assert rg.parse_opening_hours(None) == []


# --------------------------------------------------------------------------- dedup


def test_dedup_por_rg_id_entre_arquivos():
    places = [rg.place_from_record(record()), rg.place_from_record(record(name="Outro"))]
    unique, skipped = rg.dedup_places(places)
    assert len(unique) == 1
    assert skipped == 1

# ----------------------------------------------------------------------- geocoding


class FakeResponse:
    def __init__(self, payload: Any, status_code: int = 200):
        self._payload = payload
        self.status_code = status_code

    def raise_for_status(self) -> None:
        if self.status_code >= 400:
            raise RuntimeError(f"HTTP {self.status_code}")

    def json(self) -> Any:
        return self._payload


class FakeSession:
    def __init__(self, payload: Any):
        self._payload = payload
        self.calls: List[Dict[str, Any]] = []

    def get(self, url: str, params: Dict[str, Any], timeout: int, headers: Dict[str, str]):
        self.calls.append({"url": url, "params": params, "headers": headers})
        return FakeResponse(self._payload)


def _geocoder(tmp_path: Path, payload: Any, geocoder_class: Any = None) -> Any:
    factory = rg.Geocoder if geocoder_class is None else geocoder_class
    geocoder = factory(tmp_path / "cache.json")
    geocoder._session = FakeSession(payload)
    geocoder._throttle = lambda: None  # sem esperar 1,1 s no teste
    return geocoder


def test_geocode_dentro_do_raio(tmp_path: Path):
    geocoder = _geocoder(tmp_path, [{"lat": "-5.52", "lon": "-47.49"}])
    hit = geocoder.geocode({"title": "Pizzaria X", "address": "R. A, 1"})
    assert hit == {"lat": -5.52, "lng": -47.49}
    assert geocoder.stats["ok"] == 1


def test_geocode_fora_do_raio_e_descartado(tmp_path: Path, monkeypatch):
    monkeypatch.delenv("GOOGLE_PLACES_API_KEY", raising=False)
    # Roma, Italia: homonimo que nao deve entrar com coordenada errada
    geocoder = _geocoder(tmp_path, [{"lat": "41.90", "lon": "12.49"}])
    assert geocoder.geocode({"title": "Pizzaria X", "address": "R. A, 1"}) is None
    assert geocoder.stats["fora_raio"] == 1


def test_geocode_sem_resultado(tmp_path: Path, monkeypatch):
    monkeypatch.delenv("GOOGLE_PLACES_API_KEY", raising=False)
    geocoder = _geocoder(tmp_path, [])
    assert geocoder.geocode({"title": "Pizzaria X", "address": "R. A, 1"}) is None
    assert geocoder.stats["sem_resultado"] == 1


def test_geocode_usa_user_agent_e_countrycodes(tmp_path: Path):
    geocoder = _geocoder(tmp_path, [])
    geocoder.geocode({"title": "Pizzaria X", "address": "R. A, 1"})
    call = geocoder._session.calls[0]
    assert "VeloDireto" in call["headers"]["User-Agent"]
    assert call["params"]["countrycodes"] == "br"
    assert call["params"]["q"].endswith("Imperatriz, MA, Brasil")


def test_geocode_usa_cache_e_nao_chama_rede(tmp_path: Path):
    cache_path = tmp_path / "cache.json"
    cache_path.write_text(
        json.dumps({"Pizzaria X, R. A, 1, Imperatriz, MA, Brasil": {"lat": -5.52, "lng": -47.49}}),
        encoding="utf-8",
    )
    geocoder = rg.Geocoder(cache_path)
    geocoder._session = FakeSession([])
    hit = geocoder.geocode({"title": "Pizzaria X", "address": "R. A, 1"})
    assert hit == {"lat": -5.52, "lng": -47.49}
    assert geocoder._session.calls == []
    assert geocoder.stats["cache"] == 1


def test_cache_guarda_tambem_as_falhas(tmp_path: Path, monkeypatch):
    monkeypatch.delenv("GOOGLE_PLACES_API_KEY", raising=False)
    cache_path = tmp_path / "cache.json"
    geocoder = _geocoder(tmp_path, [])
    geocoder.geocode({"title": "Pizzaria X", "address": "R. A, 1"})
    rg.save_cache(cache_path, geocoder.cache)

    reread = rg.load_cache(cache_path)
    assert "Pizzaria X, R. A, 1, Imperatriz, MA, Brasil" in reread
    assert reread["Pizzaria X, R. A, 1, Imperatriz, MA, Brasil"] is None


def test_apply_geocoding_roda_e_grava_cache(tmp_path: Path):
    cache_path = tmp_path / "cache.json"
    places = [
        {"title": "A", "address": "R. 1", "location": {"lat": -5.5, "lng": -47.4}},
        {"title": "B", "address": "R. 2"},
    ]
    original = rg.Geocoder
    try:
        rg.Geocoder = lambda path: _geocoder(tmp_path, [], original)  # sem rede no teste
        rg.apply_geocoding(places, cache_path)
    finally:
        rg.Geocoder = original
    # o registro que ja tinha coordenada nao foi tocado
    assert places[0]["location"] == {"lat": -5.5, "lng": -47.4}
    assert cache_path.is_file()


def test_haversine_distancia_conhecida():
    assert abs(rg.haversine_km(-5.5253, -47.4908, -5.5253, -47.4908)) < 0.001
    assert rg.haversine_km(-5.5253, -47.4908, 41.9028, 12.4964) > 8000

def test_dedup_completa_coordenada_vinda_de_outro_arquivo():
    sem_coord = rg.place_from_record(record(latitude="", longitude=""))
    com_coord = rg.place_from_record(record())
    unique, _skipped = rg.dedup_places([sem_coord, com_coord])
    assert len(unique) == 1
    assert unique[0]["location"] == {"lat": -5.5278784, "lng": -47.4897041}
def test_formato_desconhecido_falha(tmp_path: Path):
    path = tmp_path / "dados.txt"
    path.write_text("nada", encoding="utf-8")
    try:
        rg.load_records(path)
    except SystemExit as exc:
        assert "nao suportado" in str(exc)
    else:
        raise AssertionError("deveria ter falhado")