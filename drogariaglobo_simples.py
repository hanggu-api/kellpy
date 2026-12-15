#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Drogaria Globo Scraper - Simples (Notebook / Projeto)
=====================================================

Raspa produtos da Drogaria Globo e salva TUDO na pasta do projeto,
apenas as URLs das fotos (sem baixar imagens).

Estrutura de saída:
  <projeto>/drogariaglobo_dados/
    produtos_YYYYMMDD_HHMMSS.csv
    produtos_YYYYMMDD_HHMMSS.json
    produtos_drogariaglobo.csv     (consolidado)
    produtos_drogariaglobo.json    (consolidado)

Uso:
  python3 drogariaglobo_simples.py
  python3 drogariaglobo_simples.py --cluster 7455 --max-paginas 10
  python3 drogariaglobo_simples.py --categorias medicamentos --max-produtos 50
"""

from __future__ import annotations

import argparse
import csv
import json
import logging
import os
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Set
from urllib.parse import urlparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from drogariaglobo_scraper import (  # noqa: E402
    BASE_URL,
    OUTPUT_DIR,
    ScraperState,
    Browser,
    descobrir_categorias,
    extrair_detalhe_produto,
    processar_categoria,
    processar_cluster_paginado,
    utc_now,
    logger,
)

LOG_FORMAT = "%(asctime)s [%(levelname)s] %(message)s"
logging.basicConfig(level=logging.INFO, format=LOG_FORMAT)
logger = logging.getLogger("drogariaglobo_simples")

SAIDA_DIR = Path("drogariaglobo_dados")
CSV_CONSOLIDADO = "produtos_drogariaglobo.csv"
JSON_CONSOLIDADO = "produtos_drogariaglobo.json"

COLUNAS_CSV = [
    "url", "nome", "categoria", "breadcrumb", "preco", "preco_original",
    "desconto_percentual", "economia", "sku", "marca", "descricao",
    "imagem_principal_url", "imagens_urls", "estoque", "avaliacao",
    "num_avaliacoes", "gtin", "mpn", "vendedor", "scraped_at",
]


def salvar_dados(
    produtos: List[Dict[str, Any]],
    pasta_saida: Path,
    prefixo: str = "",
) -> None:
    """Salva produtos em CSV e JSON na pasta do projeto."""
    pasta_saida.mkdir(parents=True, exist_ok=True)
    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")

    # CSV com timestamp
    csv_ts = pasta_saida / f"{prefixo}produtos_{timestamp}.csv"
    with open(csv_ts, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUNAS_CSV, extrasaction="ignore")
        writer.writeheader()
        for p in produtos:
            linha = {}
            for k in COLUNAS_CSV:
                v = p.get(k, "")
                if isinstance(v, (list, dict)):
                    v = json.dumps(v, ensure_ascii=False)
                linha[k] = v
            writer.writerow(linha)
    logger.info(f"CSV salvo: {csv_ts} ({len(produtos)} produtos)")

    # CSV consolidado (sempre sobrescreve)
    csv_cons = pasta_saida / CSV_CONSOLIDADO
    with open(csv_cons, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUNAS_CSV, extrasaction="ignore")
        writer.writeheader()
        for p in produtos:
            linha = {}
            for k in COLUNAS_CSV:
                v = p.get(k, "")
                if isinstance(v, (list, dict)):
                    v = json.dumps(v, ensure_ascii=False)
                linha[k] = v
            writer.writerow(linha)
    logger.info(f"CSV consolidado salvo: {csv_cons}")

    # JSON com timestamp
    json_ts = pasta_saida / f"{prefixo}produtos_{timestamp}.json"
    with open(json_ts, "w", encoding="utf-8") as f:
        json.dump(produtos, f, ensure_ascii=False, indent=2)
    logger.info(f"JSON salvo: {json_ts} ({len(produtos)} produtos)")

    # JSON consolidado
    json_cons = pasta_saida / JSON_CONSOLIDADO
    with open(json_cons, "w", encoding="utf-8") as f:
        json.dump(produtos, f, ensure_ascii=False, indent=2)
    logger.info(f"JSON consolidado salvo: {json_cons}")


def extrair_urls_produto(produto: Dict[str, Any]) -> Dict[str, Any]:
    """Normaliza URLs de imagens para salvar apenas os endereços."""
    imagens = produto.get("imagens", [])
    if isinstance(imagens, str):
        try:
            imagens = json.loads(imagens)
        except Exception:
            imagens = [imagens] if imagens else []
    elif not isinstance(imagens, list):
        imagens = []

    imagem_principal = produto.get("imagem_principal", "") or ""
    if not imagem_principal and imagens:
        imagem_principal = imagens[0]

    produto["imagem_principal_url"] = imagem_principal
    produto["imagens_urls"] = imagens
    return produto


def executar_scraping(
    browser: Browser,
    modo: str,
    cluster_id: Optional[str],
    categorias_filtro: Optional[str],
    max_paginas: Optional[int],
    max_produtos: Optional[int],
    estado: ScraperState,
    pagina_inicial: int = 1,
) -> List[Dict[str, Any]]:
    """Executa o scraping e extrai apenas URLs das fotos."""
    todos_produtos: List[Dict[str, Any]] = []

    if modo == "cluster":
        if not cluster_id:
            logger.error("ID do cluster é obrigatório no modo cluster.")
            return []
        try:
            prods = processar_cluster_paginado(
                browser,
                cluster_id,
                estado,
                max_paginas=max_paginas,
                max_produtos=max_produtos,
                pagina_inicial=pagina_inicial,
            )
            todos_produtos.extend(prods)
        except Exception as exc:
            logger.error(f"Erro ao processar cluster {cluster_id}: {exc}")
    else:
        todas_categorias = descobrir_categorias()

        if categorias_filtro:
            filtro = [c.strip() for c in categorias_filtro.split(",") if c.strip()]
            todas_categorias = [c for c in todas_categorias if any(f in c for f in filtro)]
            logger.info(f"Filtrado para {len(todas_categorias)} categorias.")

        pendentes = estado.categorias_pendentes(todas_categorias)
        logger.info(f"{len(pendentes)} categorias pendentes de {len(todas_categorias)} totais.")

        for categoria_url in pendentes:
            try:
                prods = processar_categoria(
                    browser,
                    categoria_url,
                    estado,
                    max_produtos=max_produtos,
                )
                todos_produtos.extend(prods)
            except Exception as exc:
                logger.error(f"Erro ao processar categoria {categoria_url}: {exc}")
                continue

    # Normaliza: apenas URLs das fotos (sem baixar)
    for p in todos_produtos:
        extrair_urls_produto(p)

    return todos_produtos


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Raspador Drogaria Globo - salva URLs de fotos na pasta do projeto."
    )
    parser.add_argument("--cluster", type=str, default="",
                        help="ID do product cluster (ex: 7455 para Todas as Categorias)")
    parser.add_argument("--categorias", type=str, default="",
                        help="Categorias específicas (separadas por vírgula)")
    parser.add_argument("--max-paginas", type=int, default=None,
                        help="Limite de páginas para modo cluster")
    parser.add_argument("--max-produtos", type=int, default=None,
                        help="Limite de produtos (para teste)")
    parser.add_argument("--headless", action="store_true", default=True,
                        help="Modo headless (padrão)")
    parser.add_argument("--headed", action="store_true",
                        help="Executar com janela visível")
    parser.add_argument("--resume", action="store_true",
                        help="Retomar a partir do estado salvo")
    args = parser.parse_args()

    headless = args.headless and not args.headed

    SAIDA_DIR.mkdir(parents=True, exist_ok=True)

    print("\n" + "=" * 60)
    print("DROGARIA GLOBO - SCRAPER SIMPLES (URLs das fotos)")
    print("=" * 60)

    estado = ScraperState() if args.resume else ScraperState()

    # Determina a pagina inicial para retomada eficiente
    pagina_inicial = 1
    if args.resume:
        pagina_inicial = estado.data.get("ultima_pagina_cluster", 0) + 1
        cluster_estado = estado.data.get("cluster_id")
        if cluster_estado and cluster_estado != args.cluster:
            # Se mudou o cluster, comeca do inicio
            pagina_inicial = 1
        logger.info(f"Retomando da pagina {pagina_inicial} do cluster {args.cluster}")

    # Carrega URLs existentes do CSV para evitar duplicatas ao retomar
    urls_existentes_csv: Set[str] = set()
    if args.resume:
        csv_existente = SAIDA_DIR / CSV_CONSOLIDADO
        if csv_existente.exists():
            try:
                with open(csv_existente, "r", encoding="utf-8", newline="") as f:
                    import csv as _csv
                    reader = _csv.DictReader(f)
                    for row in reader:
                        if row.get("url"):
                            urls_existentes_csv.add(row["url"])
                logger.info(f"Carregadas {len(urls_existentes_csv)} URLs existentes do CSV.")
            except Exception as exc:
                logger.warning(f"Não foi possível ler CSV existente: {exc}")

        # Marca as URLs do CSV como visitadas no estado
        for url in urls_existentes_csv:
            estado.marcar_visitado(url)
        estado.salvar()
        logger.info(f"Estado atualizado com {len(estado.data.get('produto_urls_visitadas', []))} URLs visitadas.")
    else:
        estado.data = {
            "categorias": [],
            "categoria_atual": None,
            "produtos_coletados": 0,
            "categorias_concluidas": [],
            "produto_urls_visitadas": [],
            "atualizado_em": utc_now(),
        }
        estado.salvar()

    browser = Browser(headless=headless)

    try:
        modo = "cluster" if args.cluster else "categorias"
        produtos = executar_scraping(
            browser,
            modo,
            args.cluster if args.cluster else None,
            args.categorias if args.categorias else None,
            args.max_paginas,
            args.max_produtos,
            estado,
            pagina_inicial=pagina_inicial,
        )

        if produtos:
            # No modo resume, mescla produtos existentes com os novos
            if args.resume:
                produtos_existentes: List[Dict[str, Any]] = []
                try:
                    json_existente = SAIDA_DIR / JSON_CONSOLIDADO
                    if json_existente.exists():
                        with open(json_existente, "r", encoding="utf-8") as f:
                            produtos_existentes = json.load(f)
                        logger.info(f"Carregados {len(produtos_existentes)} produtos existentes do JSON.")
                except Exception as exc:
                    logger.warning(f"Não foi possível ler JSON existente: {exc}")

                urls_novas = {p.get("url", "") for p in produtos}
                produtos_para_manter = [p for p in produtos_existentes if p.get("url", "") not in urls_novas]
                produtos_totais = produtos_para_manter + produtos
                logger.info(f"Total após mesclagem: {len(produtos_totais)} produtos "
                            f"({len(produtos_para_manter)} existentes + {len(produtos)} novos)")
            else:
                produtos_totais = produtos

            salvar_dados(produtos_totais, SAIDA_DIR)
            total_final = len(produtos_totais)
        else:
            total_final = 0

        print("\n" + "=" * 60)
        print("CONCLUÍDO!")
        print("=" * 60)
        print(f"Total de produtos salvos: {total_final}")
        print(f"Pasta de saída: {SAIDA_DIR.resolve()}")
        print(f"Arquivos: {CSV_CONSOLIDADO} e {JSON_CONSOLIDADO}")
        print("Coluna de foto: imagem_principal_url (apenas endereço)")
        print("=" * 60)

    finally:
        browser.quit()


if __name__ == "__main__":
    main()