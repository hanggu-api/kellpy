#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Drogaria Globo Scraper - Pesquisa
==================================

Script para fins de pesquisa que raspa TODOS os produtos da
https://www.drogariaglobo.com.br organizados por categoria,
extraindo todas as informações detalhadas (nome, preço, preço
original, desconto, descricao completa, SKU, marca, imagens,
breadcrumb, categoria, avaliacao, estoque, etc.).

Fluxo:
  1. Descobre categorias via sitemap (sem JS).
  2. Para cada categoria, navega com Selenium (modo stealth),
     faz scroll para carregar produtos lazy-load e coleta URLs.
  3. Para cada produto, acessa a pagina de detalhe e extrai todos
     os campos disponiveis.
  4. Salva incrementalmente em CSV e JSON.

Requisitos:
  pip install selenium beautifulsoup4 lxml requests

Uso:
  python3 drogariaglobo_scraper.py
  python3 drogariaglobo_scraper.py --categorias medicamentos,saude --max-produtos 50
  python3 drogariaglobo_scraper.py --resume
"""

from __future__ import annotations

import argparse
import csv
import json
import logging
import os
import random
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Set
from urllib.parse import urljoin, urlparse
import xml.etree.ElementTree as ET

import requests
from bs4 import BeautifulSoup
from selenium import webdriver
from selenium.common.exceptions import (
    JavascriptException,
    NoSuchElementException,
    StaleElementReferenceException,
    TimeoutException,
    WebDriverException,
)
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.common.by import By
from selenium.webdriver.support import expected_conditions as EC
from selenium.webdriver.support.ui import WebDriverWait

# ---------------------------------------------------------------------------
# Configuracao
# ---------------------------------------------------------------------------
BASE_URL = "https://www.drogariaglobo.com.br"
CATEGORY_SITEMAP = f"{BASE_URL}/sitemap/category-0.xml"
OUTPUT_DIR = Path("drogariaglobo_dados")
STATE_FILE = OUTPUT_DIR / "scraper_state.json"

LOG_FORMAT = "%(asctime)s [%(levelname)s] %(message)s"
logging.basicConfig(level=logging.INFO, format=LOG_FORMAT)
logger = logging.getLogger("drogariaglobo_scraper")

USER_AGENTS = [
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36",
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/121.0.0.0 Safari/537.36",
]

DELAY_MIN = float(os.getenv("DG_DELAY_MIN", "2"))
DELAY_MAX = float(os.getenv("DG_DELAY_MAX", "5"))
PAGE_LOAD_TIMEOUT = 30
SCROLL_PAUSE = 2.0
MAX_SCROLLS = 50
MAX_RETRIES = 3


def delay() -> None:
    """Espera aleatoria entre requisicoes."""
    time.sleep(random.uniform(DELAY_MIN, DELAY_MAX))


def clean_text(text: Optional[str]) -> str:
    if not text:
        return ""
    return re.sub(r"\s+", " ", text).strip()


def clean_price(text: Optional[str]) -> Optional[str]:
    """Converte texto de preço (formato brasileiro: 1.234,56) para string decimal."""
    if not text:
        return None
    cleaned = re.sub(r"[^\d.,]", "", text)
    # Se tem virgula, formato brasileiro: remove pontos (milhares), troca virgula por ponto
    if "," in cleaned:
        cleaned = cleaned.replace(".", "").replace(",", ".")
    # Se so tem ponto, pode ser decimal (JSON-LD) ou milhares; assume decimal se <= 2 casas após o ponto
    else:
        parts = cleaned.split(".")
        if len(parts) == 2 and len(parts[1]) <= 2:
            pass  # ja está no formato decimal
        else:
            cleaned = cleaned.replace(".", "")
    try:
        return f"{float(cleaned):.2f}"
    except ValueError:
        return None


def ensure_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()

# ---------------------------------------------------------------------------
# Estado (checkpoint / resume)
# ---------------------------------------------------------------------------


class ScraperState:
    def __init__(self, path: Path = STATE_FILE):
        self.path = path
        self.data: Dict[str, Any] = {
            "categorias": [],
            "categoria_atual": None,
            "produtos_coletados": 0,
            "categorias_concluidas": [],
            "produto_urls_visitadas": [],
            "atualizado_em": utc_now(),
        }
        self._carregar()

    def _carregar(self) -> None:
        if self.path.exists():
            try:
                with open(self.path, "r", encoding="utf-8") as f:
                    self.data = json.load(f)
                logger.info(f"Estado carregado: {self.path}")
            except (json.JSONDecodeError, OSError) as exc:
                logger.warning(f"Nao foi possivel carregar estado: {exc}")

    def salvar(self) -> None:
        ensure_dir(self.path.parent)
        self.data["atualizado_em"] = utc_now()
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump(self.data, f, ensure_ascii=False, indent=2)

    def categorias_pendentes(self, todas: List[str]) -> List[str]:
        concluidas = set(self.data.get("categorias_concluidas", []))
        return [c for c in todas if c not in concluidas]

    def ja_visitado(self, url: str) -> bool:
        return url in set(self.data.get("produto_urls_visitadas", []))

    def marcar_visitado(self, url: str) -> None:
        visitadas = set(self.data.get("produto_urls_visitadas", []))
        visitadas.add(url)
        self.data["produto_urls_visitadas"] = list(visitadas)
        self.data["produtos_coletados"] = len(visitadas)

    def concluir_categoria(self, categoria: str) -> None:
        concluidas = set(self.data.get("categorias_concluidas", []))
        concluidas.add(categoria)
        self.data["categorias_concluidas"] = list(concluidas)
        self.data["categoria_atual"] = None
        self.salvar()


# ---------------------------------------------------------------------------
# Descoberta de categorias via sitemap
# ---------------------------------------------------------------------------


def descobrir_categorias() -> List[str]:
    """Baixa o sitemap de categorias e retorna a lista de URLs."""
    logger.info(f"Baixando sitemap de categorias: {CATEGORY_SITEMAP}")
    try:
        resp = requests.get(CATEGORY_SITEMAP, timeout=30, headers={
            "User-Agent": random.choice(USER_AGENTS),
            "Accept-Language": "pt-BR,pt;q=0.9",
        })
        resp.raise_for_status()
    except requests.RequestException as exc:
        logger.error(f"Falha ao baixar sitemap: {exc}")
        return []

    try:
        root = ET.fromstring(resp.content)
    except ET.ParseError as exc:
        logger.error(f"Falha ao fazer parse do sitemap: {exc}")
        return []

    ns = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9"}
    urls: List[str] = []
    for url_el in root.findall("s:url", ns):
        loc = url_el.find("s:loc", ns)
        if loc is not None and loc.text:
            urls.append(loc.text.strip())

    logger.info(f"{len(urls)} categorias encontradas no sitemap.")
    return urls

# ---------------------------------------------------------------------------
# Browser (Selenium com stealth)
# ---------------------------------------------------------------------------


def _stealth_script() -> str:
    return (
        "Object.defineProperty(navigator, 'webdriver', {get: () => undefined});"
        "Object.defineProperty(navigator, 'languages', {get: () => ['pt-BR', 'pt', 'en']});"
        "Object.defineProperty(navigator, 'plugins', {get: () => [1, 2, 3, 4, 5]});"
        "window.chrome = {runtime: {}};"
    )


class Browser:
    """Gerencia o Chrome com medidas anti-detecao."""

    def __init__(self, headless: bool = True):
        self.headless = headless
        self.driver: Optional[webdriver.Chrome] = None

    @property
    def active(self) -> webdriver.Chrome:
        if self.driver is None:
            self.driver = self._build_driver()
        return self.driver

    def _build_driver(self) -> webdriver.Chrome:
        options = Options()
        if self.headless:
            options.add_argument("--headless=new")
        options.add_argument("--window-size=1366,768")
        options.add_argument("--lang=pt-BR")
        options.add_argument("--disable-blink-features=AutomationControlled")
        options.add_argument("--disable-dev-shm-usage")
        options.add_argument("--no-sandbox")
        options.add_argument(f"--user-agent={random.choice(USER_AGENTS)}")
        options.add_experimental_option("excludeSwitches", ["enable-automation"])
        options.add_experimental_option("useAutomationExtension", False)
        options.page_load_strategy = "normal"

        driver = webdriver.Chrome(options=options)
        driver.set_page_load_timeout(PAGE_LOAD_TIMEOUT)
        try:
            driver.execute_cdp_cmd(
                "Page.addScriptToEvaluateOnNewDocument",
                {"source": _stealth_script()},
            )
        except WebDriverException:
            pass
        return driver

    def get(self, url: str, retries: int = MAX_RETRIES) -> str:
        driver = self.active
        last_error: Optional[Exception] = None
        for attempt in range(retries + 1):
            if attempt > 0:
                self._recycle()
                driver = self.active
            try:
                driver.get(url)
            except TimeoutException:
                logger.warning(f"Timeout ao carregar {url}")
            except WebDriverException as exc:
                last_error = exc
                logger.warning(f"WebDriver erro ({attempt + 1}/{retries + 1}): {exc}")
            else:
                self._settle()
                return driver.current_url
            if attempt < retries:
                backoff = 5 * (2 ** min(attempt, 3))
                time.sleep(backoff + random.uniform(0, 3))
        raise RuntimeError(f"Falha ao carregar {url} apos {retries + 1} tentativas (ultimo erro: {last_error})")

    def _recycle(self) -> None:
        self.quit()
        self.driver = self._build_driver()

    def _settle(self) -> None:
        time.sleep(random.uniform(0.5, 1.5))

    def quit(self) -> None:
        if self.driver is not None:
            try:
                self.driver.quit()
            except WebDriverException:
                pass
            self.driver = None

    def scroll_to_bottom(self, max_scrolls: int = MAX_SCROLLS, pause: float = SCROLL_PAUSE) -> int:
        """Faz scroll lento para carregar produtos lazy-load."""
        driver = self.active
        previous_height = driver.execute_script("return document.body.scrollHeight")
        scrolls = 0
        for _ in range(max_scrolls):
            driver.execute_script("window.scrollBy(0, window.innerHeight * 0.8);")
            time.sleep(pause)
            try:
                current_height = driver.execute_script("return document.body.scrollHeight")
            except JavascriptException:
                break
            scrolls += 1
            if current_height <= previous_height:
                break
            previous_height = current_height
        driver.execute_script("window.scrollTo(0, 0);")
        return scrolls

    def find_elements_safe(self, selector: str):
        try:
            return self.active.find_elements(By.CSS_SELECTOR, selector)
        except (NoSuchElementException, StaleElementReferenceException, WebDriverException):
            return []

    def find_element_safe(self, selector: str):
        try:
            return self.active.find_element(By.CSS_SELECTOR, selector)
        except (NoSuchElementException, StaleElementReferenceException, WebDriverException):
            return None

# ---------------------------------------------------------------------------
# Extracao de URLs de produtos da listagem de categoria
# ---------------------------------------------------------------------------


def extrair_urls_produtos_categoria(browser: Browser, categoria_url: str) -> List[str]:
    """Acessa a pagina de categoria, faz scroll e coleta URLs de produtos (/p)."""
    logger.info(f"Coletando produtos da categoria: {categoria_url}")
    browser.get(categoria_url)
    n_scrolls = browser.scroll_to_bottom()
    logger.info(f"Scrolls realizados: {n_scrolls}")

    urls: Set[str] = set()
    # Páginas de produto têm URLs terminadas em /p (ex: .../tamiflu-75mg-10-capsulas/p)
    import re as _re
    produto_re = _re.compile(r"/[^/]+/p$")
    seletores = [
        'a[href*="/p"]',
        'a[href*="/produto"]',
        'a[href*="/item"]',
    ]
    for sel in seletores:
        for el in browser.find_elements_safe(sel):
            href = el.get_attribute("href")
            if not href:
                continue
            href = href.split("?")[0].split("#")[0]
            if produto_re.search(href):
                urls.add(href)

    logger.info(f"{len(urls)} URLs de produtos encontradas na categoria.")
    return sorted(urls)


# ---------------------------------------------------------------------------
# Extracao de detalhes de um produto (parte 1)
# ---------------------------------------------------------------------------


def _extrair_json_ld_produto(soup: BeautifulSoup) -> Optional[Dict[str, Any]]:
    """Extrai o bloco JSON-LD de tipo Product da pagina."""
    for script in soup.find_all("script", type="application/ld+json"):
        try:
            data = json.loads(script.string or "{}")
            if isinstance(data, list):
                for item in data:
                    if isinstance(item, dict) and item.get("@type") == "Product":
                        return item
            elif isinstance(data, dict) and data.get("@type") == "Product":
                return data
        except (json.JSONDecodeError, ValueError, AttributeError):
            continue
    return None


def extrair_detalhe_produto(browser: Browser, produto_url: str) -> Dict[str, Any]:
    """Acessa a pagina do produto e extrai todos os dados disponiveis."""
    browser.get(produto_url)
    driver = browser.active
    html = driver.page_source
    soup = BeautifulSoup(html, "html.parser")

    dados: Dict[str, Any] = {
        "url": produto_url,
        "scraped_at": utc_now(),
        "categoria": "",
        "categoria_url": "",
    }

    # --- JSON-LD (fonte primária e mais confiável) ---
    json_ld = _extrair_json_ld_produto(soup) or {}

    # Nome
    nome = clean_text(json_ld.get("name", ""))
    if not nome:
        for sel in ["h1", "[itemprop='name']", ".product-name", ".product-title"]:
            el = soup.select_one(sel)
            if el:
                nome = clean_text(el.get_text())
                break
    if not nome:
        title = soup.find("title")
        if title:
            nome = clean_text(title.get_text())
    dados["nome"] = nome

    # Breadcrumb / Categoria
    breadcrumb_parts: List[str] = []
    for sel in ["nav ol li a", ".breadcrumb a", "[itemprop='breadcrumb'] a", ".breadcrumbs a"]:
        for el in soup.select(sel):
            t = clean_text(el.get_text())
            if t and t.lower() not in ("inicio", "home", "categorias"):
                breadcrumb_parts.append(t)
    if not breadcrumb_parts:
        cat_json = json_ld.get("category", "")
        if cat_json:
            breadcrumb_parts = [cat_json] if isinstance(cat_json, str) else list(cat_json)
        else:
            parsed = urlparse(produto_url)
            partes = [p for p in parsed.path.split("/") if p and p != "p"]
            if len(partes) > 1:
                breadcrumb_parts = partes[:-1]
    dados["breadcrumb"] = " > ".join(breadcrumb_parts)
    dados["categoria"] = breadcrumb_parts[-1] if breadcrumb_parts else ""
    if not dados["categoria"] and json_ld.get("category"):
        dados["categoria"] = json_ld["category"] if isinstance(json_ld["category"], str) else ""

    # Preco
    preco = None
    preco_original = None
    offers = json_ld.get("offers", {})
    if isinstance(offers, dict):
        offer_list = offers.get("offers", [])
        if isinstance(offer_list, list) and offer_list:
            first_offer = offer_list[0]
            if isinstance(first_offer, dict):
                preco = clean_price(str(first_offer.get("price", "")))
                preco_original = clean_price(str(first_offer.get("price", "")))
        if preco is None:
            preco = clean_price(str(offers.get("lowPrice", "")))
            preco_original = clean_price(str(offers.get("highPrice", "")))

    if preco is None:
        for sel in ["[itemprop='price']", ".price", ".product-price", ".preco", ".valor",
                    '[data-testid*="price"]', 'span[class*="price"]', 'div[class*="price"]']:
            el = soup.select_one(sel)
            if el:
                preco = clean_price(el.get_text())
                if preco:
                    break

    if preco_original is None:
        for sel in [".original-price", ".preco-original", ".price-original", ".preco-de", ".de"]:
            el = soup.select_one(sel)
            if el:
                preco_original = clean_price(el.get_text())
                if preco_original:
                    break

    dados["preco"] = preco
    dados["preco_original"] = preco_original
    if preco and preco_original:
        try:
            p = float(preco)
            po = float(preco_original)
            if po > p:
                dados["desconto_percentual"] = round(((po - p) / po) * 100, 2)
                dados["economia"] = round(po - p, 2)
        except ValueError:
            pass
    elif preco:
        dados["desconto_percentual"] = 0
        dados["economia"] = 0

    # SKU
    sku = clean_text(json_ld.get("sku", "") or json_ld.get("mpn", "") or json_ld.get("gtin", ""))
    if not sku:
        for sel in ["[itemprop='sku']", ".sku", ".referencia", ".product-sku", "[data-testid*='sku']"]:
            el = soup.select_one(sel)
            if el:
                sku = clean_text(el.get_text())
                break
    if not sku:
        m = re.search(r"(?:referencia|sku|ref\.?)\s*[:#]?\s*([\w-]+)", html, re.IGNORECASE)
        if m:
            sku = m.group(1).strip()
    dados["sku"] = sku

    # Marca
    marca = ""
    brand = json_ld.get("brand", {})
    if isinstance(brand, dict):
        marca = clean_text(brand.get("name", ""))
    elif isinstance(brand, str):
        marca = clean_text(brand)
    if not marca:
        for sel in ["[itemprop='brand']", ".brand", ".marca", ".product-brand", "[data-testid*='brand']"]:
            el = soup.select_one(sel)
            if el:
                marca = clean_text(el.get_text())
                break
    dados["marca"] = marca

    # Descricao completa
    descricao = clean_text(json_ld.get("description", ""))
    if not descricao or len(descricao) < 20:
        for sel in ["[itemprop='description']", ".product-description", ".descricao-produto",
                    ".descricao", ".description", '[data-testid*="description"]',
                    ".product-details", ".detalhes-produto"]:
            el = soup.select_one(sel)
            if el:
                descricao = clean_text(el.get_text(" ", strip=True))
                if len(descricao) > 20:
                    break
    if not descricao:
        meta = soup.find("meta", attrs={"name": "description"}) or soup.find("meta", property="og:description")
        if meta:
            descricao = clean_text(meta.get("content", ""))
    dados["descricao"] = descricao

    # Imagens
    imagens: List[str] = []
    img_json = json_ld.get("image", "")
    if img_json:
        if isinstance(img_json, str):
            imagens.append(urljoin(BASE_URL, img_json))
        elif isinstance(img_json, list):
            for im in img_json:
                if isinstance(im, str):
                    imagens.append(urljoin(BASE_URL, im))
                elif isinstance(im, dict) and im.get("url"):
                    imagens.append(urljoin(BASE_URL, im["url"]))
    for img in soup.find_all("img"):
        src = img.get("src") or img.get("data-src") or img.get("data-lazy") or img.get("data-original")
        if src:
            src = urljoin(BASE_URL, src)
            if src not in imagens and any(ext in src.lower() for ext in (".jpg", ".jpeg", ".png", ".webp", ".avif")):
                imagens.append(src)
    dados["imagens"] = imagens
    dados["imagem_principal"] = imagens[0] if imagens else ""

    # Estoque / Disponibilidade
    estoque = ""
    offer_availability = ""
    if isinstance(offers, dict):
        offer_list = offers.get("offers", [])
        if isinstance(offer_list, list) and offer_list:
            first_offer = offer_list[0]
            if isinstance(first_offer, dict):
                offer_availability = first_offer.get("availability", "")
        if not offer_availability:
            offer_availability = offers.get("availability", "")
    if offer_availability:
        if "InStock" in offer_availability:
            estoque = "Disponível"
        elif "OutOfStock" in offer_availability:
            estoque = "Indisponível"
    if not estoque:
        for sel in ["[itemprop='availability']", ".stock", ".estoque", ".disponibilidade", ".availability"]:
            el = soup.select_one(sel)
            if el:
                estoque = clean_text(el.get_text())
                break
    if not estoque:
        texto_body = soup.get_text(" ", strip=True).lower()
        if "indisponível" in texto_body or "esgotado" in texto_body or "sem estoque" in texto_body:
            estoque = "Indisponível"
        elif "disponível" in texto_body or "em estoque" in texto_body:
            estoque = "Disponível"
    dados["estoque"] = estoque

    # GTIN / MPN
    dados["gtin"] = clean_text(json_ld.get("gtin", ""))
    dados["mpn"] = clean_text(json_ld.get("mpn", ""))

    # Avaliacao
    avaliacao = None
    num_avaliacoes = 0
    agg_rating = json_ld.get("aggregateRating", {})
    if isinstance(agg_rating, dict):
        try:
            avaliacao = float(agg_rating.get("ratingValue", 0))
        except (TypeError, ValueError):
            pass
        try:
            num_avaliacoes = int(agg_rating.get("reviewCount", 0))
        except (TypeError, ValueError):
            pass
    if avaliacao is None:
        for sel in ["[itemprop='ratingValue']", ".rating", ".avaliacao", ".estrelas", "[data-testid*='rating']"]:
            el = soup.select_one(sel)
            if el:
                m = re.search(r"([\d,]+(?:\.\d+)?)", el.get_text())
                if m:
                    try:
                        avaliacao = float(m.group(1).replace(",", "."))
                    except ValueError:
                        pass
                break
    dados["avaliacao"] = avaliacao

    if num_avaliacoes == 0:
        for sel in ["[itemprop='reviewCount']", ".review-count", ".num-avaliacoes", "[data-testid*='review-count']"]:
            el = soup.select_one(sel)
            if el:
                m = re.search(r"(\d+)", el.get_text())
                if m:
                    num_avaliacoes = int(m.group(1))
                break
    dados["num_avaliacoes"] = num_avaliacoes

    # Vendedor / Loja
    seller = ""
    if isinstance(offers, dict):
        offer_list = offers.get("offers", [])
        if isinstance(offer_list, list) and offer_list:
            first_offer = offer_list[0]
            if isinstance(first_offer, dict):
                s = first_offer.get("seller", {})
                if isinstance(s, dict):
                    seller = clean_text(s.get("name", ""))
    dados["vendedor"] = seller

    # Dados brutos JSON-LD
    json_ld_blocks: List[Dict[str, Any]] = []
    for script in soup.find_all("script", type="application/ld+json"):
        try:
            data = json.loads(script.string or "{}")
            json_ld_blocks.append(data)
        except (json.JSONDecodeError, ValueError):
            continue
    dados["json_ld"] = json_ld_blocks

    return dados

# ---------------------------------------------------------------------------
# Exportacao
# ---------------------------------------------------------------------------


def salvar_csv(produtos: List[Dict[str, Any]], caminho: Path) -> None:
    if not produtos:
        return
    ensure_dir(caminho.parent)
    todas_chaves: Set[str] = set()
    for p in produtos:
        todas_chaves.update(p.keys())
    colunas = sorted(todas_chaves)

    with open(caminho, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=colunas, extrasaction="ignore")
        writer.writeheader()
        for p in produtos:
            linha = {}
            for k in colunas:
                v = p.get(k, "")
                if isinstance(v, (list, dict)):
                    v = json.dumps(v, ensure_ascii=False)
                linha[k] = v
            writer.writerow(linha)
    logger.info(f"CSV salvo: {caminho} ({len(produtos)} produtos)")


def salvar_json(produtos: List[Dict[str, Any]], caminho: Path) -> None:
    if not produtos:
        return
    ensure_dir(caminho.parent)
    with open(caminho, "w", encoding="utf-8") as f:
        json.dump(produtos, f, ensure_ascii=False, indent=2)
    logger.info(f"JSON salvo: {caminho} ({len(produtos)} produtos)")

# ---------------------------------------------------------------------------
# Fluxo principal
# ---------------------------------------------------------------------------


# ---------------------------------------------------------------------------
# Raspagem via Product Cluster com paginacao (alternativa ao sitemap)
# ---------------------------------------------------------------------------


def extrair_urls_produtos_cluster_pagina(browser: Browser, cluster_url: str) -> List[str]:
    """Coleta URLs de produtos de uma única pagina de product cluster."""
    browser.get(cluster_url)
    browser.scroll_to_bottom()

    urls: Set[str] = set()
    produto_re = re.compile(r"/[^/]+/p$")
    for el in browser.find_elements_safe('a[href*="/p"]'):
        href = el.get_attribute("href")
        if not href:
            continue
        href = href.split("?")[0].split("#")[0]
        if produto_re.search(href):
            urls.add(href)

    logger.info(f"{len(urls)} URLs de produtos nesta pagina do cluster.")
    return sorted(urls)


def extrair_total_paginas_cluster(browser: Browser, cluster_url: str) -> int:
    """Tenta detectar o numero total de paginas do cluster."""
    browser.get(cluster_url)
    html = browser.active.page_source
    matches = re.findall(r"(\d+)\s*Produtos", html)
    if matches:
        try:
            total = int(matches[0])
            # Assume 12 produtos por pagina (padrao VTEX)
            return max(1, (total // 12) + 1)
        except ValueError:
            pass
    # Fallback: procura por numeros de paginacao
    matches = re.findall(r"page[=/](\d+)", html)
    if matches:
        paginas = [int(m) for m in matches]
        return max(paginas) + 1
    return 1


def processar_cluster_paginado(
    browser: Browser,
    cluster_id: str,
    estado: ScraperState,
    max_paginas: Optional[int] = None,
    max_produtos: Optional[int] = None,
    pagina_inicial: int = 1,
) -> List[Dict[str, Any]]:
    """Processa um product cluster completo com paginacao.

    Navega pagina por pagina, salvando o progresso para retomada eficiente.
    Evita reprocessar paginas ja concluidas.

    URL padrao: https://www.drogariaglobo.com.br/{cluster_id}?map=productClusterIds&order=OrderByTopSaleDESC&page=N
    """
    base_cluster_url = f"{BASE_URL}/{cluster_id}?map=productClusterIds&order=OrderByTopSaleDESC"

    # Limite de seguranca para nao loopar indefinidamente
    limite_seguranca = max_paginas if max_paginas else 1000

    logger.info("=" * 60)
    logger.info(f"PRODUCT CLUSTER: {cluster_id}")
    logger.info(f"Pagina inicial: {pagina_inicial} | Limite: {limite_seguranca}")
    logger.info("=" * 60)

    produtos: List[Dict[str, Any]] = []
    pagina = pagina_inicial
    paginas_concluidas: List[int] = []

    while pagina <= limite_seguranca:
        pagina_url = f"{base_cluster_url}&page={pagina}"
        logger.info(f"--- Pagina {pagina}: {pagina_url} ---")

        urls_produtos = extrair_urls_produtos_cluster_pagina(browser, pagina_url)

        if not urls_produtos:
            logger.warning(f"Nenhum produto na pagina {pagina}, parando.")
            break

        novos_na_pagina = 0
        ja_visitados_na_pagina = 0

        for i, url in enumerate(urls_produtos, 1):
            if max_produtos and len(produtos) >= max_produtos:
                break
            if estado.ja_visitado(url):
                ja_visitados_na_pagina += 1
                continue

            logger.info(f"  [{i}/{len(urls_produtos)}] Extraindo: {url}")
            try:
                dados = extrair_detalhe_produto(browser, url)
                dados["categoria"] = f"cluster-{cluster_id}"
                dados["categoria_url"] = pagina_url
                produtos.append(dados)
                estado.marcar_visitado(url)
                estado.salvar()
                novos_na_pagina += 1
                delay()
            except Exception as exc:
                logger.error(f"  Erro ao extrair {url}: {exc}")
                continue

        logger.info(f"Pagina {pagina}: {novos_na_pagina} novos, {ja_visitados_na_pagina} ja visitados")
        paginas_concluidas.append(pagina)

        # Salva o progresso da pagina no estado
        estado.data["ultima_pagina_cluster"] = pagina
        estado.data["cluster_id"] = cluster_id
        estado.salvar()

        if max_produtos and len(produtos) >= max_produtos:
            break

        # Tenta navegar para a proxima pagina clicando em "Proximo"
        proximo_encontrado = False
        try:
            # Usa XPath para encontrar link com texto "Próximo"
            botoes_proximo = browser.active.find_elements(
                "xpath", "//a[contains(translate(text(), 'PRÓXIMO', 'proximo'), 'proximo') or contains(@aria-label, 'próximo') or contains(@title, 'próximo')]"
            )
            for btn in botoes_proximo:
                texto = (btn.text or "").strip().lower()
                href = btn.get_attribute("href") or ""
                if "próximo" in texto or "proximo" in texto or "next" in texto:
                    try:
                        btn.click()
                        time.sleep(2)
                        proximo_encontrado = True
                        break
                    except Exception:
                        continue
        except Exception:
            pass

        if not proximo_encontrado:
            # Fallback: tenta acessar a proxima pagina pelo URL direto
            proxima_url = f"{base_cluster_url}&page={pagina + 1}"
            try:
                browser.get(proxima_url)
                urls_teste = extrair_urls_produtos_cluster_pagina(browser, proxima_url)
                if urls_teste:
                    proximo_encontrado = True
                    pagina += 1
                    continue
            except Exception:
                pass

        if not proximo_encontrado:
            logger.info(f"Nao ha mais paginas apos a pagina {pagina}. Fim do cluster.")
            break

        pagina += 1

    # Marca cluster como concluido
    estado.concluir_categoria(base_cluster_url + f"&page={pagina}")
    return produtos


def processar_categoria(
    browser: Browser,
    categoria_url: str,
    estado: ScraperState,
    max_produtos: Optional[int] = None,
) -> List[Dict[str, Any]]:
    """Processa uma categoria completa: coleta URLs e extrai detalhes."""
    logger.info("=" * 60)
    logger.info(f"CATEGORIA: {categoria_url}")
    logger.info("=" * 60)

    urls_produtos = extrair_urls_produtos_categoria(browser, categoria_url)

    if max_produtos:
        urls_produtos = urls_produtos[:max_produtos]

    produtos: List[Dict[str, Any]] = []
    categoria_nome = categoria_url.replace(BASE_URL, "").strip("/") or "raiz"

    for i, url in enumerate(urls_produtos, 1):
        if estado.ja_visitado(url):
            logger.info(f"  [{i}/{len(urls_produtos)}] Pulando (ja visitado): {url}")
            continue

        logger.info(f"  [{i}/{len(urls_produtos)}] Extraindo: {url}")
        try:
            dados = extrair_detalhe_produto(browser, url)
            dados["categoria"] = categoria_nome
            dados["categoria_url"] = categoria_url
            produtos.append(dados)
            estado.marcar_visitado(url)
            estado.salvar()
            delay()
        except Exception as exc:
            logger.error(f"  Erro ao extrair {url}: {exc}")
            continue

    estado.concluir_categoria(categoria_url)
    return produtos


def main() -> None:
    parser = argparse.ArgumentParser(description="Raspador de produtos da Drogaria Globo (pesquisa).")
    parser.add_argument("--categorias", type=str, default="",
                        help="Categorias específicas (separadas por virgula). Ex: medicamentos,saude")
    parser.add_argument("--cluster", type=str, default="",
                        help="ID do product cluster para raspar com paginacao. Ex: 7455")
    parser.add_argument("--max-paginas", type=int, default=None,
                        help="Limite de paginas para o modo cluster (para teste).")
    parser.add_argument("--max-produtos", type=int, default=None,
                        help="Limite de produtos por categoria/cluster (para teste).")
    parser.add_argument("--resume", action="store_true",
                        help="Retomar a partir do estado salvo.")
    parser.add_argument("--headless", action="store_true", default=True,
                        help="Executar em modo headless (padrao).")
    parser.add_argument("--headed", action="store_true",
                        help="Executar com janela visivel (util para debug/CAPTCHA).")
    args = parser.parse_args()

    headless = args.headless and not args.headed

    ensure_dir(OUTPUT_DIR)
    estado = ScraperState() if args.resume else ScraperState()
    if not args.resume:
        estado.data = {
            "categorias": [],
            "categoria_atual": None,
            "produtos_coletados": 0,
            "categorias_concluidas": [],
            "produto_urls_visitadas": [],
            "atualizado_em": utc_now(),
        }
        estado.salvar()

    todas_categorias = descobrir_categorias()

    if args.categorias:
        filtro = [c.strip() for c in args.categorias.split(",") if c.strip()]
        todas_categorias = [c for c in todas_categorias if any(f in c for f in filtro)]
        logger.info(f"Filtrado para {len(todas_categorias)} categorias.")

    pendentes = estado.categorias_pendentes(todas_categorias)
    logger.info(f"{len(pendentes)} categorias pendentes de {len(todas_categorias)} totais.")

    browser = Browser(headless=headless)
    todos_produtos: List[Dict[str, Any]] = []

    try:
        # Modo cluster (paginacao por productClusterIds)
        if args.cluster:
            try:
                prods = processar_cluster_paginado(
                    browser,
                    args.cluster,
                    estado,
                    max_paginas=args.max_paginas,
                    max_produtos=args.max_produtos,
                )
                todos_produtos.extend(prods)
            except Exception as exc:
                logger.error(f"Erro ao processar cluster {args.cluster}: {exc}")
        else:
            # Modo categorias via sitemap
            for categoria_url in pendentes:
                try:
                    prods = processar_categoria(
                        browser,
                        categoria_url,
                        estado,
                        max_produtos=args.max_produtos,
                    )
                    todos_produtos.extend(prods)
                except Exception as exc:
                    logger.error(f"Erro ao processar categoria {categoria_url}: {exc}")
                    continue

        if todos_produtos:
            timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
            salvar_csv(todos_produtos, OUTPUT_DIR / f"todos_produtos_{timestamp}.csv")
            salvar_json(todos_produtos, OUTPUT_DIR / f"todos_produtos_{timestamp}.json")

        logger.info("=" * 60)
        logger.info(f"RESUMO: {len(todos_produtos)} produtos extraídos nesta execução.")
        logger.info(f"Total de produtos únicos coletados: {estado.data['produtos_coletados']}")
        logger.info(f"Categorias concluídas: {len(estado.data.get('categorias_concluidas', []))}")
        logger.info(f"Dados salvos em: {OUTPUT_DIR.resolve()}")
        logger.info("=" * 60)

    finally:
        browser.quit()


if __name__ == "__main__":
    main()