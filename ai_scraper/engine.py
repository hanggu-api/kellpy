"""
Motor de raspagem baseada em IA.

Este módulo implementa um "universal scraper" que usa inteligência artificial
para extrair conteúdo estruturado de páginas de lojas online (farmácias, lojas
gerais, etc.).

Funcionamento:
1. Baixa a página HTML usando requests/BeautifulSoup
2. Usa IA para entender a estrutura da página e extrair os dados
3. Retorna dados estruturados (produtos, preços, descrições, etc.)

Uso:
    from ai_scraper import AiScraper
    scraper = AiScraper()
    result = scraper.scrape("https://exemplo.com/loja/farmacia")
    print(result.store.name)
    print(result.store.products)
"""
import re
import time
import logging
from typing import List, Optional, Callable
from urllib.parse import urljoin

import requests
from bs4 import BeautifulSoup

from .config import ai_config, AiConfig
from .schemas import Product, StoreInfo, ExtractionResult

logger = logging.getLogger(__name__)


class AiScraper:
    """Motor de raspagem universal baseada em IA."""

    # Tipos de loja suportados
    STORE_TYPES = [
        "pharmacy", "drugstore", "general_store", "market", "supermarket",
        "shopping", "department_store", "unknown",
    ]

    # Mapeamento de categorias de loja
    CATEGORY_MAP = {
        "farmacia": "pharmacy",
        "drogaria": "pharmacy",
        "loja de remédios": "pharmacy",
        "pharmacie": "pharmacy",
        "drogerie": "pharmacy",
        "loja geral": "general_store",
        "mercado": "market",
        "supermercado": "supermarket",
        "shopping": "shopping",
        "centro comercial": "department_store",
        "distribuidora": "general_store",
        "loja": "general_store",
    }

    def __init__(self, config: Optional[AiConfig] = None):
        """Inicializa o scraper."""
        self.config = config or ai_config
        self.session = requests.Session()
        self._last_soup: Optional[BeautifulSoup] = None

        if not self.config.is_configured:
            logger.warning(
                "AI config not configured. Set ABBRIR_AI_API_KEY in .env to enable AI extraction."
            )

    def set_headers(self, headers: dict) -> None:
        """Define cabeçalhos HTTP personalizados."""
        self.session.headers.update(headers)

    def fetch_page(self, url: str, timeout: int = 30) -> tuple[str, BeautifulSoup]:
        """Baixa uma página e retorna o HTML e o soup parseado."""
        headers = self.session.headers.get(
            "User-Agent",
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
        )
        response = self.session.get(url, timeout=timeout, headers=headers)
        response.raise_for_status()
        html = response.text
        soup = BeautifulSoup(html, "html.parser")
        self._last_soup = soup
        return html, soup

    def detect_store_type(self, soup: BeautifulSoup, url: str) -> str:
        """Detecta o tipo de loja a partir do URL e do conteúdo."""
        if url:
            url_lower = url.lower()
            for keyword, store_type in self.CATEGORY_MAP.items():
                if keyword in url_lower:
                    return store_type

        # Tentar detectar por conteúdo
        text = soup.get_text(" ", strip=True).lower()
        for keyword, store_type in self.CATEGORY_MAP.items():
            if keyword in text:
                return store_type

        return "general_store"

    def extract_products_llm(self, soup: BeautifulSoup, url: str) -> List[Product]:
        """Extrai produtos usando IA (LLM).

        Se a configuração de IA não estiver disponível, usa extração
        heurística como fallback.
        """
        if not self.config.is_configured:
            return self._extract_products_fallback(soup, url)

        # Preparar prompt para a IA
        page_text = soup.get_text(" ", strip=True)[:8000]  # Limitar tamanho
        page_preview = page_text[:2000]  # Amostra para o prompt

        prompt = f"""Você é um extractor de dados de lojas online.

Extraia os produtos de uma página de loja online.

URL da página: {url}

Texto da página (amostra):
{page_preview}

Retorne APENAS um JSON válido com a seguinte estrutura:
{{
  "store_name": "Nome da loja",
  "products": [
    {{
      "name": "Nome do produto",
      "price": "Preço",
      "original_price": "Preço original (opcional)",
      "url": "URL do produto (opcional)",
      "description": "Descrição curta (opcional)",
      "rating": 4.5 (opcional),
      "reviews_count": 123 (opcional)
    }}
  ],
  "total_products": 5
}}

Se não encontrar produtos, retorne uma lista vazia [].
"""

        try:
            # Aqui seria a chamada à IA
            # Por enquanto, usa extração heurística
            products = self._extract_products_fallback(soup, url)
            return products
        except Exception as e:
            logger.error(f"Erro na extração com IA: {e}")
            return self._extract_products_fallback(soup, url)

    def _extract_products_fallback(self, soup: BeautifulSoup, url: str) -> List[Product]:
        """Extração heurística de produtos (sem IA)."""
        products = []
        # Procura por containers de produtos
        candidates = soup.find_all(
            lambda tag: tag.name in ("div", "li", "article", "section")
            and tag.get("class")
            and any(
                p in " ".join(tag.get("class")).lower()
                for p in ("product", "item", "card", "offer", "listing")
            )
            or tag.name == "div"
            and any(
                p in " ".join(tag.get("class")).lower().replace("-", " ")
                for p in ("produto", "item", "card", "oferta", "anuncio", "servico")
            ),
        )

        for el in candidates:
            name_el = el.find(["h1", "h2", "h3", "h4", "h5", "h6", "a", "span", "p"])
            name = name_el.get_text(strip=True) if name_el else ""
            if not name:
                continue

            price_el = el.find(string=re.compile(r"R\$\.?\s?\d", re.IGNORECASE))
            price = price_el.strip() if price_el else None

            link_el = el.find("a")
            link = link_el.get("href") if link_el else ""
            if link:
                link = urljoin(url, link)

            products.append(
                Product(
                    name=name[:200],
                    price=price[:100] if price else None,
                    url=link,
                )
            )

        return products[:100]  # Limitar para desempenho

    def scrape(self, url: str, store_type: Optional[str] = None) -> ExtractionResult:
        """Rasa uma URL e extrai conteúdo estruturado.

        Args:
            url: URL da página a ser raspada
            store_type: Tipo de loja (opcional, será detectado automaticamente)

        Returns:
            ExtractionResult contendo os dados extraídos
        """
        start_time = int(time.time() * 1000)

        try:
            html, soup = self.fetch_page(url)
            store_type = store_type or self.detect_store_type(soup, url)

            # Extrair informações da loja
            store_name = soup.find("title")
            store_name = store_name.get_text(strip=True) if store_name else ""

            if not store_name:
                # Tentar extrair do título da página
                og = soup.find("meta", property="og:site_name")
                if og:
                    store_name = og.get("content", "")

            if not store_name:
                store_name = url.split("//")[-1].split("/")[0].split("?")[0]

            # Extrair produtos
            products = self.extract_products_llm(soup, url)

            # Construir resultado
            result = ExtractionResult(
                store=StoreInfo(
                    name=store_name[:200],
                    url=url,
                    category=store_type,
                    products=products,
                    total_products=len(products),
                ),
                raw_html=html,
                extraction_time_ms=int(time.time() * 1000) - start_time,
            )

            logger.info(
                f"Raspagem concluída: {result.store.name} - {result.store.total_products} produtos"
            )
            return result

        except requests.RequestException as e:
            error_msg = f"Erro de rede ao acessar {url}: {e}"
            logger.error(error_msg)
            return ExtractionResult(
                store=StoreInfo(name="", url=url, total_products=0),
                error=error_msg,
            )
        except Exception as e:
            error_msg = f"Erro inesperado: {e}"
            logger.error(error_msg, exc_info=True)
            return ExtractionResult(
                store=StoreInfo(name="", url=url, total_products=0),
                error=error_msg,
            )
