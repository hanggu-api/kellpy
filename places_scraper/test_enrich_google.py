#!/usr/bin/env python3
"""Testes do stage `google` do enrich.py (Google Places, fonte paga).

Foco: garantir que a API so e chamada quando falta dado, e que um resultado
vazio nao vira re-consulta eterna. Roda sem rede: requests e D1 sao mockados.
"""
import os
import sys
import types
import unittest
from datetime import datetime, timedelta, timezone
from unittest import mock

import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

# A chave e lida na importacao; o stage so roda com ela presente.
os.environ.setdefault("GOOGLE_PLACES_API_KEY", "test-key")


class _Http(Exception):
    def __init__(self, code):
        super().__init__(f"HTTP {code}")
        self.response = types.SimpleNamespace(status_code=code)


class _FakeResponse:
    def __init__(self, status_code, payload=None):
        self.status_code = status_code
        self._payload = payload if payload is not None else {}
        self.text = ""

    def json(self):
        return self._payload


class FakeD1:
    """Registra os SQLs executados para o teste inspecionar."""

    def __init__(self, scalars=None):
        self.scalars = scalars or {}
        self.updates = []

    def query(self, sql, params=None):
        self.updates.append((sql, params))
        return []

    def scalar(self, sql, params=None):
        for key, value in self.scalars.items():
            if key in sql:
                return value
        return None


def _iso(days_ago=0):
    ts = datetime.now(timezone.utc) - timedelta(days=days_ago)
    return ts.strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


class _Base(unittest.TestCase):
    """Mocks comuns: D1 falso e sem sleep (as requests sao mockadas por teste)."""

    def setUp(self):
        import enrich
        self.enrich = enrich
        self.fake = FakeD1()
        for p in (mock.patch.object(enrich.store, "client", self.fake),
                  mock.patch.object(enrich.time, "sleep")):
            p.start()
            self.addCleanup(p.stop)


class GoogleGateTest(_Base):
    """O gate: quando NAO chamar a API."""

    def setUp(self):
        super().setUp()
        self.rows = [{
            "id": "p1", "name": "Lanchonete da Silva", "lat": -5.52, "lng": -47.47,
            "phone": "+559888887777", "website": "https://silva.com.br",
            "googlePlaceId": "X1", "googleEnrichedAt": None,
            "googleLookupStatus": None,
        }]
        p = mock.patch.object(self.enrich, "fetch_rows", lambda cols: self.rows)
        p.start()
        self.addCleanup(p.stop)

    def _run(self):
        """Falha alto se a API for chamada quando nao deveria."""
        with mock.patch.object(self.enrich, "google_get",
                               side_effect=AssertionError("API chamada")) as g, \
             mock.patch.object(self.enrich, "google_lookup_place_id") as lookup:
            self.enrich.stage_google()
        return g, lookup

    def test_lugar_completo_nao_chama_api(self):
        g, lookup = self._run()
        g.assert_not_called()
        lookup.assert_not_called()

    def test_consulta_recente_nao_chama_api(self):
        # Faltou website, mas a consulta happened recently: o cache vale.
        self.rows[0]["phone"] = None
        self.rows[0]["googleEnrichedAt"] = _iso(days_ago=1)
        self.rows[0]["googleLookupStatus"] = "empty"
        g, _ = self._run()
        g.assert_not_called()

    def test_consulta_antiga_precisa_reprocessar(self):
        self.rows[0]["phone"] = None
        self.rows[0]["googleEnrichedAt"] = _iso(days_ago=45)
        self.rows[0]["googleLookupStatus"] = "empty"
        with mock.patch.object(self.enrich, "google_get", return_value=None) as g:
            self.enrich.stage_google()
        g.assert_called_once_with("places/X1")

    def test_sem_chave_stage_e_ignorado(self):
        with mock.patch.object(self.enrich, "GOOGLE_KEY", ""), \
             mock.patch.object(self.enrich, "google_get") as g:
            self.enrich.stage_google()
        g.assert_not_called()


class GoogleEnrichTest(_Base):
    """O caminho feliz: resolve placeId, busca detalhes, preenche campos."""

    def setUp(self):
        super().setUp()
        self.rows = [{
            "id": "p1", "name": "Lanchonete da Silva", "lat": -5.52, "lng": -47.47,
            "phone": None, "website": None, "googlePlaceId": None,
            "googleEnrichedAt": None, "googleLookupStatus": None,
        }]
        p = mock.patch.object(self.enrich, "fetch_rows", lambda cols: self.rows)
        p.start()
        self.addCleanup(p.stop)

    def _stage(self, detail, place_id="X1"):
        with mock.patch.object(self.enrich, "google_lookup_place_id",
                               return_value=place_id), \
             mock.patch.object(self.enrich, "google_get", return_value=detail), \
             mock.patch.object(self.enrich, "store_detail") as cache, \
             mock.patch.object(self.enrich, "upd") as upd:
            self.enrich.stage_google()
        return cache, {c.args[0]: c.args[1] for c in upd.call_args_list}

    def test_preenche_telefone_site_horarios(self):
        detail = {
            "id": "X1",
            "displayName": {"text": "Lanchonete da Silva"},
            "nationalPhoneNumber": "(98) 98888-7777",
            "websiteUri": "https://lanchonetesilva.com.br/",
            "currentOpeningHours": {"weekdayDescriptions": ["segunda: 07:00-18:00"]},
            "location": {"latitude": -5.52, "longitude": -47.47},
        }
        cache, filled = self._stage(detail)
        cache.assert_called_once_with("X1", detail)
        self.assertEqual(filled["phone"], "+5598988887777")
        self.assertEqual(filled["website"], "https://lanchonetesilva.com.br/")
        self.assertEqual(filled["openingHours"], "segunda: 07:00-18:00")

    def test_site_de_diretorio_e_descartado(self):
        detail = {"id": "X1", "nationalPhoneNumber": "(98) 3333-4444",
                  "websiteUri": "https://www.ifood.com.br/loja/x",
                  "location": {"latitude": -5.52, "longitude": -47.47}}
        _, filled = self._stage(detail)
        self.assertNotIn("website", filled)
        self.assertEqual(filled["phone"], "+559833334444")

    def test_404_marca_not_found_e_nao_insiste(self):
        with mock.patch.object(self.enrich, "google_lookup_place_id", return_value="X1"), \
             mock.patch.object(self.enrich, "google_get", return_value=None):
            self.enrich.stage_google()
        # O desfecho vai por parametro (o SQL e o mesmo template).
        statuses = {p[0] for sql, p in self.fake.updates
                    if sql and "googleLookupStatus" in sql and p}
        self.assertEqual(statuses, {"not_found"})
        self.assertIn("X1", [p[0] for sql, p in self.fake.updates
                             if sql and "googlePlaceId" in sql and p])

    def test_resposta_vazia_nao_vira_reconsulta(self):
        detail = {"id": "X1", "location": {"latitude": -5.52, "longitude": -47.47}}
        with mock.patch.object(self.enrich, "google_lookup_place_id", return_value="X1"), \
             mock.patch.object(self.enrich, "google_get", return_value=detail), \
             mock.patch.object(self.enrich, "store_detail"):
            self.enrich.stage_google()
        statuses = {p[0] for sql, p in self.fake.updates
                    if sql and "googleLookupStatus" in sql and p}
        self.assertEqual(statuses, {"empty"})
        # O gate reconhece essa linha como fresca na proxima execucao.
        self.assertTrue(self.enrich.cache_is_fresh({
            "googleLookupStatus": "empty", "googleEnrichedAt": _iso(0)}))

    def test_place_id_ja_conhecido_pula_busca_textual(self):
        detail = {"id": "X1", "nationalPhoneNumber": "(98) 3333-4444",
                  "location": {"latitude": -5.52, "longitude": -47.47}}
        self.rows[0]["googlePlaceId"] = "X1"
        with mock.patch.object(self.enrich, "google_lookup_place_id") as lookup, \
             mock.patch.object(self.enrich, "google_get", return_value=detail), \
             mock.patch.object(self.enrich, "store_detail"), \
             mock.patch.object(self.enrich, "upd"):
            self.enrich.stage_google()
        lookup.assert_not_called()   # economiza 1 request em lugar ja resolvido


class GoogleHelpersTest(_Base):
    """Normalizacao de telefone, casamento por distancia e gasto de request."""

    def test_normalize_telefone_br(self):
        n = self.enrich.normalize_br_phone
        # (98) 98888-7777 -> celular BR: 2 (DDD) + 9 digitos comecando em 9.
        self.assertEqual(n("(98) 98888-7777"), "+5598988887777")
        self.assertEqual(n("+55 98 98888-7777"), "+5598988887777")
        self.assertEqual(n("98 3333-4444"), "+559833334444")   # fixo
        self.assertIsNone(n("123"))
        self.assertIsNone(n(None))

    def test_match_distante_e_recusado(self):
        with mock.patch.object(self.enrich, "google_post", return_value={"places": [
            {"id": "X9", "location": {"latitude": -5.40, "longitude": -47.47}}]}):
            self.assertIsNone(self.enrich.google_lookup_place_id("X", -5.52, -47.47))

    def test_match_proximo_e_aceito(self):
        with mock.patch.object(self.enrich, "google_post", return_value={"places": [
            {"id": "X9", "location": {"latitude": -5.5201, "longitude": -47.4701}}]}):
            self.assertEqual(self.enrich.google_lookup_place_id("X", -5.52, -47.47), "X9")

    def test_erro_500_respeita_teto_de_tentativas(self):
        calls = []

        def _boom(*a, **k):
            calls.append(1)
            raise requests.HTTPError("HTTP 500", response=_FakeResponse(500))

        with mock.patch.object(self.enrich.requests, "get", side_effect=_boom):
            self.assertIsNone(self.enrich.google_get("places/X1"))
        self.assertEqual(len(calls), self.enrich.GOOGLE_MAX_ATTEMPTS)

    def test_404_nao_faz_retry(self):
        calls = []
        with mock.patch.object(self.enrich.requests, "get",
                               side_effect=lambda *a, **k: calls.append(1) or _FakeResponse(404)):
            self.assertIsNone(self.enrich.google_get("places/X1"))
        self.assertEqual(len(calls), 1)


class CacheFreshTest(_Base):
    """O que ainda pode gastar credito: so o que caducou ou nunca foi consultado."""

    def test_consulta_velha_precisa_reprocessar(self):
        self.assertFalse(self.enrich.cache_is_fresh({
            "googleLookupStatus": "ok", "googleEnrichedAt": _iso(days_ago=45)}))

    def test_status_desconhecido_precisa_consultar(self):
        self.assertFalse(self.enrich.cache_is_fresh({
            "googleLookupStatus": None, "googleEnrichedAt": _iso(0)}))

    def test_data_invalida_precisa_consultar(self):
        self.assertFalse(self.enrich.cache_is_fresh({
            "googleLookupStatus": "ok", "googleEnrichedAt": "lixo"}))


if __name__ == "__main__":
    unittest.main(verbosity=2)
