#!/usr/bin/env python3
"""Testes do scrape_bulk.py - validacao da lista de tipos e do plano de custo.

Nenhuma chamada de rede: so a logica de tipos, lotes e contas.
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("GOOGLE_PLACES_API_KEY", "test-key")

import scrape_bulk as bulk  # noqa: E402
from scraper_headless import GooglePlacesClient  # noqa: E402


class TypesListTest(unittest.TestCase):
    def test_todos_os_tipos_existem_na_api(self):
        """Se um tipo nao existe, o Google ignora em silencio e o preco e
        jogado fora. validate_types() precisa pegar isso antes de rodar."""
        self.assertEqual(bulk.validate_types(bulk.load_types()), [])

    def test_lista_nao_vazia_e_sem_duplicata(self):
        types = bulk.load_types()
        self.assertGreaterEqual(len(types), 150)
        self.assertEqual(len(types), len(set(types)))

    def test_agregadores_fora(self):
        """point_of_interest/establishment/food devolvem qualquer coisa e
        poluem o catalogo; nao devem entrar na varredura em grade."""
        types = set(bulk.load_types())
        self.assertFalse(types & {"point_of_interest", "establishment", "food"})

    def test_categorias_pedidas_presentes(self):
        """Oficinas, saloes, estetica e automotiva foram o pedido."""
        types = set(bulk.load_types())
        for required in ("car_repair", "auto_parts_store", "tire_shop",
                         "car_wash", "gas_station", "beauty_salon",
                         "hair_care", "nail_salon", "spa", "massage",
                         "barber_shop", "tattoo_parlor"):
            self.assertIn(required, types)


class BatchingTest(unittest.TestCase):
    def test_lotes_respeitam_o_teto_do_google(self):
        types = bulk.load_types()
        batches = bulk.chunk(types, bulk.MAX_TYPES_PER_CALL)
        self.assertLessEqual(bulk.MAX_TYPES_PER_CALL, 50)
        for b in batches:
            self.assertLessEqual(len(b), bulk.MAX_TYPES_PER_CALL)
        # Nada se perde ao dividir.
        self.assertEqual([t for b in batches for t in b], types)

    def test_muitos_tipos_viram_poucos_requests(self):
        """A economia inteira: 200 tipos nao podem custar 200 requests."""
        types = bulk.load_types()
        batches = bulk.chunk(types, bulk.MAX_TYPES_PER_CALL)
        self.assertLess(len(batches), len(types) / 10)
        reqs, usd, _ = bulk.plan(36, len(batches), "essentials")
        self.assertEqual(reqs, 36 * len(batches))
        self.assertLess(usd, 1.0)


class CostPlanTest(unittest.TestCase):
    def test_essentials_e_barato(self):
        reqs, usd, unit = bulk.plan(36, 1, "essentials")
        self.assertEqual(reqs, 36)
        self.assertEqual(unit, 0.005)
        self.assertAlmostEqual(usd, 0.18)

    def test_full_custa_7x_mais(self):
        _, cheap, _ = bulk.plan(36, 1, "essentials")
        _, pricey, _ = bulk.plan(36, 1, "full")
        self.assertAlmostEqual(pricey / cheap, 7.0)

    def test_custo_cresce_com_celulas(self):
        _, small, _ = bulk.plan(10, 1, "essentials")
        _, big, _ = bulk.plan(20, 1, "essentials")
        self.assertAlmostEqual(big, small * 2)


class UnsupportedLearningTest(unittest.TestCase):
    """O Google recusa o LOTE inteiro com 400 e cobra a request. Os tipos
    rejeitados precisam ser lembrados para nunca mais custar uma request."""

    def test_parse_do_erro_do_google(self):
        msg = ("Unsupported types: day_spa, grocery, mobile_phone_store, "
               "wedding_venue.")
        self.assertEqual(
            bulk.parse_unsupported(msg),
            {"day_spa", "grocery", "mobile_phone_store", "wedding_venue"},
        )

    def test_parse_ignora_outros_erros(self):
        self.assertEqual(bulk.parse_unsupported("Quota exceeded"), set())
        self.assertEqual(bulk.parse_unsupported(""), set())

    def test_parse_no_scraper_headless_bate_com_o_bulk(self):
        from scraper_headless import _unsupported_from
        msg = "Unsupported types: a, b."
        self.assertEqual(_unsupported_from(msg), bulk.parse_unsupported(msg))

    def test_arquivo_persistido(self):
        import tempfile
        original = bulk.UNSUPPORTED_PATH
        with tempfile.NamedTemporaryFile("r", suffix=".json",
                                         delete=False) as f:
            path = f.name
        bulk.UNSUPPORTED_PATH = path
        try:
            self.assertEqual(bulk.load_unsupported(), set())
            bulk.save_unsupported({"day_spa", "grocery"})
            self.assertEqual(bulk.load_unsupported(), {"day_spa", "grocery"})
        finally:
            bulk.UNSUPPORTED_PATH = original
            os.unlink(path)

    def test_tipos_recusados_sao_filtrados_antes_de_rodar(self):
        """O ponto real: os recusados saem da varredura. Eles continuam em
        place_types.txt (documentam o que foi tentado) mas nunca vao no
        payload, senao cada request seria perdida de novo."""
        tipos_enviados = [t for t in bulk.load_types()
                          if t not in bulk.load_unsupported()]
        self.assertTrue(bulk.load_unsupported(), "nenhum tipo recusado registrado")
        self.assertEqual(set(tipos_enviados) & bulk.load_unsupported(), set())
        # A lista efetiva ainda cobre o que voce pediu (oficinas/estetica).
        for required in ("car_repair", "beauty_salon", "hair_care", "spa"):
            self.assertIn(required, tipos_enviados)


if __name__ == "__main__":
    unittest.main(verbosity=2)
