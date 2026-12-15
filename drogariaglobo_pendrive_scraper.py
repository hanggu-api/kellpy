#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Drogaria Globo Scraper - Versão Pendrive USB
==============================================

Raspa TODOS os produtos da Drogaria Globo, baixa as imagens e salva
tudo em um pendrive USB para economizar espaço em disco no PC.

Fluxo:
  1. Detecta pendrives USB conectados
  2. Pede ao usuário para selecionar/confirmar o pendrive
  3. Verifica se já existem dados no pendrive (atualiza ou sobrescreve)
  4. Executa o scraping (categorias via sitema ou product cluster)
  5. Baixa as imagens dos produtos para a pasta no pendrive
  6. Salva CSV e JSON com o caminho das imagens no pendrive

Estrutura no pendrive:
  <pendrive>/drogariaglobo/
    imagens/        <- fotos dos produtos
    dados/          <- CSV e JSON
    estado.json     <- checkpoint para resume

Uso:
  python3 drogariaglobo_pendrive_scraper.py
  python3 drogariaglobo_pendrive_scraper.py --cluster 7455 --max-paginas 10
  python3 drogariaglobo_pendrive_scraper.py --categorias medicamentos --max-produtos 50
"""

from __future__ import annotations

import argparse
import csv
import json
import logging
import os
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple
from urllib.parse import urljoin, urlparse
import requests

# Importa funções do scraper existente
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from drogariaglobo_scraper import (  # noqa: E402
    BASE_URL,
    OUTPUT_DIR,
    ScraperState,
    Browser,
    descobrir_categorias,
    extrair_detalhe_produto,
    extrair_urls_produtos_categoria,
    extrair_urls_produtos_cluster_pagina,
    extrair_total_paginas_cluster,
    processar_categoria,
    processar_cluster_paginado,
    clean_price,
    clean_text,
    delay,
    utc_now,
    ensure_dir,
    logger,
)

# ---------------------------------------------------------------------------
# Configuração do pendrive
# ---------------------------------------------------------------------------
PENDRIVE_APP_DIR_NAME = "drogariaglobo"
IMAGES_SUBDIR = "imagens"
DATA_SUBDIR = "dados"
CSV_FILENAME = "produtos_drogariaglobo.csv"
JSON_FILENAME = "produtos_drogariaglobo.json"
STATE_FILENAME = "estado_pendrive.json"

LOG_FORMAT = "%(asctime)s [%(levelname)s] %(message)s"
logging.basicConfig(level=logging.INFO, format=LOG_FORMAT)
logger = logging.getLogger("drogariaglobo_pendrive")


# ---------------------------------------------------------------------------
# Detecção de pendrives USB
# ---------------------------------------------------------------------------


def detectar_pendrives() -> List[Dict[str, str]]:
    """Detecta pendrives USB montados usando lsblk."""
    pendrives: List[Dict[str, str]] = []
    try:
        resultado = subprocess.run(
            ["lsblk", "-J", "-o", "NAME,SIZE,TYPE,MOUNTPOINT,RM,MODEL"],
            capture_output=True,
            text=True,
            timeout=10,
        )
        if resultado.returncode != 0:
            logger.warning("lsblk não disponível ou falhou.")
            return pendrives

        import json as _json
        data = _json.loads(resultado.stdout)

        for dev in data.get("blockdevices", []):
            if dev.get("rm") == "1" or dev.get("rm") is True:
                nome = dev.get("name", "")
                tamanho = dev.get("size", "")
                modelo = dev.get("model", "")
                mountpoint = dev.get("mountpoint")

                for part in dev.get("children", []):
                    part_mount = part.get("mountpoint")
                    part_name = part.get("name", "")
                    part_size = part.get("size", "")
                    if part_mount:
                        pendrives.append({
                            "disco": f"/dev/{nome}",
                            "particao": f"/dev/{part_name}",
                            "tamanho": part_size,
                            "modelo": modelo,
                            "montado_em": part_mount,
                            "livre": espaco_livre(part_mount),
                        })
                if not dev.get("children") and mountpoint:
                    pendrives.append({
                        "disco": f"/dev/{nome}",
                        "particao": f"/dev/{nome}",
                        "tamanho": tamanho,
                        "modelo": modelo,
                        "montado_em": mountpoint,
                        "livre": espaco_livre(mountpoint),
                    })

    except Exception as exc:
        logger.warning(f"Erro ao detectar pendrives: {exc}")

    return pendrives


def espaco_livre(caminho: str) -> str:
    """Retorna espaço livre em formato legível."""
    try:
        uso = shutil.disk_usage(caminho)
        livre_gb = uso.free / (1024 ** 3)
        return f"{livre_gb:.1f} GB livre"
    except Exception:
        return "desconhecido"


def selecionar_pendrive(pendrives: List[Dict[str, str]]) -> Optional[str]:
    """Exibe lista de pendrives e pede ao usuário para selecionar um."""
    if not pendrives:
        logger.error("Nenhum pendrive USB detectado.")
        logger.error("Conecte um pendrive e execute novamente.")
        return None

    print("\n" + "=" * 60)
    print("PENDRIVES USB DETECTADOS")
    print("=" * 60)
    for i, p in enumerate(pendrives, 1):
        print(f"  [{i}] {p['particao']} - {p['modelo']} - {p['tamanho']}")
        print(f"      Montado em: {p['montado_em']} ({p['livre']})")

    print("\n  [0] Cancelar e sair")
    print("=" * 60)

    while True:
        escolha = input("\nEscolha o número do pendrive para usar: ").strip()
        if escolha == "0":
            return None
        try:
            idx = int(escolha) - 1
            if 0 <= idx < len(pendrives):
                selecionado = pendrives[idx]
                print(f"\n>>> Selecionado: {selecionado['particao']} em {selecionado['montado_em']}")
                confirmar = input("Confirma este pendrive? (s/n): ").strip().lower()
                if confirmar == "s":
                    return selecionado["montado_em"]
                else:
                    continue
            else:
                print("Número inválido. Tente novamente.")
        except ValueError:
            print("Entrada inválida. Digite um número.")


# ---------------------------------------------------------------------------
# Gerenciamento de pastas no pendrive
# ---------------------------------------------------------------------------


def criar_estrutura_pendrive(
    ponto_montagem: str,
    atualizar: bool = False,
) -> Tuple[Path, Path, Path]:
    """Cria a estrutura de pastas no pendrive.

    Retorna: (raiz_app, pasta_imagens, pasta_dados)
    """
    raiz_app = Path(ponto_montagem) / PENDRIVE_APP_DIR_NAME
    pasta_imagens = raiz_app / IMAGES_SUBDIR
    pasta_dados = raiz_app / DATA_SUBDIR

    if raiz_app.exists():
        if not atualizar:
            print(f"\n>>> Já existem dados em: {raiz_app}")
            print("    Opções:")
            print("    [1] Atualizar (adicionar novos produtos, não sobrescrever)")
            print("    [2] Sobrescrever (apagar tudo e recomeçar)")
            print("    [0] Cancelar e sair")
            while True:
                op = input("\nEscolha: ").strip()
                if op == "1":
                    atualizar = True
                    break
                elif op == "2":
                    logger.info(f"Removendo dados antigos em {raiz_app}")
                    shutil.rmtree(raiz_app)
                    atualizar = False
                    break
                elif op == "0":
                    print("Saindo...")
                    sys.exit(0)
                else:
                    print("Opção inválida.")
        else:
            logger.info(f"Atualizando dados existentes em {raiz_app}")

    pasta_imagens.mkdir(parents=True, exist_ok=True)
    pasta_dados.mkdir(parents=True, exist_ok=True)

    logger.info(f"Estrutura criada no pendrive: {raiz_app}")
    logger.info(f"Imagens: {pasta_imagens}")
    logger.info(f"Dados: {pasta_dados}")

    return raiz_app, pasta_imagens, pasta_dados


# ---------------------------------------------------------------------------
# Download de imagens
# ---------------------------------------------------------------------------


def baixar_imagem(url: str, caminho_destino: Path, timeout: int = 30) -> bool:
    """Baixa uma imagem e salva no caminho destino. Retorna True se sucesso."""
    try:
        resp = requests.get(
            url,
            timeout=timeout,
            headers={
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
                "Accept": "image/webp,image/*,*/*;q=0.8",
                "Accept-Language": "pt-BR,pt;q=0.9",
            },
        )
        resp.raise_for_status()
        caminho_destino.parent.mkdir(parents=True, exist_ok=True)
        with open(caminho_destino, "wb") as f:
            f.write(resp.content)
        return True
    except Exception as exc:
        logger.warning(f"Falha ao baixar imagem {url}: {exc}")
        return False


def nome_arquivo_imagem(url: str, produto_id: str, indice: int) -> str:
    """Gera um nome de arquivo seguro para a imagem."""
    extensao = ".jpg"
    try:
        parsed = urlparse(url)
        _, ext = os.path.splitext(parsed.path)
        if ext and len(ext) <= 5:
            extensao = ext.lower()
    except Exception:
        pass
    nome_seguro = re.sub(r"[^\w\-_]", "_", produto_id)[:50]
    return f"{nome_seguro}_{indice:03d}{extensao}"


# ---------------------------------------------------------------------------
# Carregamento / salvamento de dados existentes (atualização)
# ---------------------------------------------------------------------------


def carregar_produtos_existentes(pasta_dados: Path) -> Tuple[List[Dict[str, Any]], Set[str]]:
    """Carrega produtos já salvos no pendrive (para atualização incremental)."""
    produtos: List[Dict[str, Any]] = []
    urls_existentes: Set[str] = set()

    csv_path = pasta_dados / CSV_FILENAME
    json_path = pasta_dados / JSON_FILENAME

    if json_path.exists():
        try:
            with open(json_path, "r", encoding="utf-8") as f:
                produtos = json.load(f)
            for p in produtos:
                if p.get("url"):
                    urls_existentes.add(p["url"])
            logger.info(f"Carregados {len(produtos)} produtos existentes do JSON.")
            return produtos, urls_existentes
        except (json.JSONDecodeError, OSError) as exc:
            logger.warning(f"Não foi possível ler JSON existente: {exc}")

    if csv_path.exists():
        try:
            with open(csv_path, "r", encoding="utf-8", newline="") as f:
                reader = csv.DictReader(f)
                for row in reader:
                    produtos.append(dict(row))
                    if row.get("url"):
                        urls_existentes.add(row["url"])
            logger.info(f"Carregados {len(produtos)} produtos existentes do CSV.")
        except OSError as exc:
            logger.warning(f"Não foi possível ler CSV existente: {exc}")

    return produtos, urls_existentes


def salvar_dados_pendrive(
    produtos: List[Dict[str, Any]],
    pasta_dados: Path,
    pasta_imagens: Path,
    prefixo: str = "",
) -> None:
    """Salva produtos em CSV e JSON na pasta de dados do pendrive."""
    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")

    colunas_csv = [
        "url", "nome", "categoria", "breadcrumb", "preco", "preco_original",
        "desconto_percentual", "economia", "sku", "marca", "descricao",
        "imagem_principal", "imagens", "estoque", "avaliacao", "num_avaliacoes",
        "gtin", "mpn", "vendedor", "scraped_at", "caminho_imagem_principal",
        "pasta_imagens",
    ]

    # CSV com timestamp
    csv_path = pasta_dados / f"{prefixo}produtos_{timestamp}.csv"
    with open(csv_path, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=colunas_csv, extrasaction="ignore")
        writer.writeheader()
        for p in produtos:
            linha = {}
            for k in colunas_csv:
                v = p.get(k, "")
                if isinstance(v, (list, dict)):
                    v = json.dumps(v, ensure_ascii=False)
                linha[k] = v
            writer.writerow(linha)
    logger.info(f"CSV salvo: {csv_path} ({len(produtos)} produtos)")

    # CSV consolidado (sempre sobrescreve o último)
    csv_consolidado = pasta_dados / CSV_FILENAME
    with open(csv_consolidado, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=colunas_csv, extrasaction="ignore")
        writer.writeheader()
        for p in produtos:
            linha = {}
            for k in colunas_csv:
                v = p.get(k, "")
                if isinstance(v, (list, dict)):
                    v = json.dumps(v, ensure_ascii=False)
                linha[k] = v
            writer.writerow(linha)
    logger.info(f"CSV consolidado salvo: {csv_consolidado}")

    # JSON completo com timestamp
    json_path = pasta_dados / f"{prefixo}produtos_{timestamp}.json"
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(produtos, f, ensure_ascii=False, indent=2)
    logger.info(f"JSON salvo: {json_path} ({len(produtos)} produtos)")

    # JSON consolidado
    json_consolidado = pasta_dados / JSON_FILENAME
    with open(json_consolidado, "w", encoding="utf-8") as f:
        json.dump(produtos, f, ensure_ascii=False, indent=2)
    logger.info(f"JSON consolidado salvo: {json_consolidado}")


# ---------------------------------------------------------------------------
# Fluxo principal de scraping com download de imagens
# ---------------------------------------------------------------------------


def processar_e_baixar_imagens(
    browser: Browser,
    produtos: List[Dict[str, Any]],
    pasta_imagens: Path,
    urls_ja_processadas: Set[str],
    limite_produtos: Optional[int] = None,
) -> List[Dict[str, Any]]:
    """Para cada produto, baixa as imagens e adiciona caminhos locais aos dados."""
    produtos_atualizados: List[Dict[str, Any]] = []

    for i, produto in enumerate(produtos, 1):
        url = produto.get("url", "")
        if not url:
            continue

        if limite_produtos and i > limite_produtos:
            break

        if url in urls_ja_processadas:
            logger.info(f"  [{i}] Pulando (já processado): {url}")
            produtos_atualizados.append(produto)
            continue

        logger.info(f"  [{i}] Baixando imagens: {produto.get('nome', 'sem nome')[:60]}")

        caminho_url = urlparse(url).path
        partes = [p for p in caminho_url.split("/") if p]
        produto_id = partes[-2] if len(partes) >= 2 else "produto"
        produto_id = re.sub(r"[^\w\-_]", "_", produto_id)[:40]

        imagens_locais: List[str] = []
        imagem_principal_local: str = ""

        imagens_remotas = produto.get("imagens", [])
        if isinstance(imagens_remotas, str):
            try:
                imagens_remotas = json.loads(imagens_remotas)
            except Exception:
                imagens_remotas = [imagens_remotas] if imagens_remotas else []

        for idx, img_url in enumerate(imagens_remotas, 1):
            if not img_url:
                continue
            nome_arquivo = nome_arquivo_imagem(img_url, produto_id, idx)
            caminho_local = pasta_imagens / nome_arquivo

            if not caminho_local.exists():
                sucesso = baixar_imagem(img_url, caminho_local)
                if not sucesso:
                    continue
            else:
                logger.debug(f"  Imagem já existe: {nome_arquivo}")

            caminho_relativo = f"imagens/{nome_arquivo}"
            imagens_locais.append(caminho_relativo)

            if idx == 1 and not imagem_principal_local:
                imagem_principal_local = caminho_relativo

            delay()

        produto["imagens_locais"] = imagens_locais
        produto["imagem_principal_local"] = imagem_principal_local
        produto["pasta_imagens"] = str(pasta_imagens)
        produto["caminho_imagem_principal"] = imagem_principal_local

        produtos_atualizados.append(produto)
        delay()

    return produtos_atualizados


def executar_scraping(
    browser: Browser,
    modo: str,
    cluster_id: Optional[str],
    categorias_filtro: Optional[str],
    max_paginas: Optional[int],
    max_produtos: Optional[int],
    estado: ScraperState,
) -> List[Dict[str, Any]]:
    """Executa o scraping de acordo com o modo escolhido."""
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

    return todos_produtos


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Raspador Drogaria Globo com salvamento em pendrive USB."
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
    parser.add_argument("--nao-baixar-imagens", action="store_true",
                        help="Não baixar imagens (apenas metadados)")
    parser.add_argument("--atualizar", action="store_true",
                        help="Atualizar dados existentes no pendrive")
    args = parser.parse_args()

    headless = args.headless and not args.headed

    # --- Passo 1: Detectar pendrive ---
    print("\n" + "=" * 60)
    print("DROGARIA GLOBO - SCRAPER PARA PENDRIVE USB")
    print("=" * 60)
    print("Detectando pendrives USB...")
    pendrives = detectar_pendrives()

    ponto_montagem = selecionar_pendrive(pendrives)
    if not ponto_montagem:
        print("Operação cancelada.")
        return

    # --- Passo 2: Verificar / criar estrutura ---
    print(f"\nPendrive selecionado: {ponto_montagem}")
    raiz_app, pasta_imagens, pasta_dados = criar_estrutura_pendrive(
        ponto_montagem,
        atualizar=args.atualizar,
    )

    # Carrega produtos existentes se for atualização
    produtos_existentes: List[Dict[str, Any]] = []
    urls_existentes: Set[str] = set()
    if args.atualizar:
        produtos_existentes, urls_existentes = carregar_produtos_existentes(pasta_dados)
        logger.info(f"{len(produtos_existentes)} produtos já existem no pendrive.")

    # --- Passo 3: Executar scraping ---
    print("\nIniciando navegador (Selenium Chrome stealth)...")
    estado = ScraperState() if args.atualizar else ScraperState()
    if not args.atualizar:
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
        novos_produtos = executar_scraping(
            browser,
            modo,
            args.cluster if args.cluster else None,
            args.categorias if args.categorias else None,
            args.max_paginas,
            args.max_produtos,
            estado,
        )

        # Combina com existentes (atualização)
        if produtos_existentes:
            urls_novas = {p.get("url", "") for p in novos_produtos}
            produtos_para_manter = [p for p in produtos_existentes if p.get("url", "") not in urls_novas]
            todos_produtos = produtos_para_manter + novos_produtos
            logger.info(f"Total após mesclagem: {len(todos_produtos)} produtos "
                        f"({len(produtos_para_manter)} existentes + {len(novos_produtos)} novos)")
        else:
            todos_produtos = novos_produtos

        # --- Passo 4: Baixar imagens ---
        if not args.nao_baixar_imagens and todos_produtos:
            print("\n" + "=" * 60)
            print("BAIXANDO IMAGENS PARA O PENDRIVE")
            print("=" * 60)
            produtos_com_imagens = processar_e_baixar_imagens(
                browser,
                todos_produtos,
                pasta_imagens,
                urls_existentes,
                limite_produtos=args.max_produtos,
            )
        else:
            produtos_com_imagens = todos_produtos

        # --- Passo 5: Salvar dados ---
        print("\n" + "=" * 60)
        print("SALVANDO DADOS NO PENDRIVE")
        print("=" * 60)
        salvar_dados_pendrive(
            produtos_com_imagens,
            pasta_dados,
            pasta_imagens,
        )

        # Salva estado do pendrive
        estado_pendrive = {
            "ponto_montagem": ponto_montagem,
            "raiz_app": str(raiz_app),
            "pasta_imagens": str(pasta_imagens),
            "pasta_dados": str(pasta_dados),
            "total_produtos": len(produtos_com_imagens),
            "ultima_execucao": utc_now(),
            "modo": modo,
            "cluster": args.cluster,
            "categorias": args.categorias,
        }
        estado_pendrive_path = raiz_app / STATE_FILENAME
        with open(estado_pendrive_path, "w", encoding="utf-8") as f:
            json.dump(estado_pendrive, f, ensure_ascii=False, indent=2)
        logger.info(f"Estado do pendrive salvo: {estado_pendrive_path}")

        print("\n" + "=" * 60)
        print("CONCLUÍDO!")
        print("=" * 60)
        print(f"Total de produtos: {len(produtos_com_imagens)}")
        print(f"Pasta de imagens: {pasta_imagens}")
        print(f"Pasta de dados: {pasta_dados}")
        print(f"Espaço livre no pendrive: {espaco_livre(ponto_montagem)}")
        print("=" * 60)

    finally:
        browser.quit()


if __name__ == "__main__":
    main()