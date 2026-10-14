#!/usr/bin/env python3
"""Scraper do TripAdvisor para Imperatriz-MA (restaurantes e hoteis).

Uso:
    ./venv/bin/python scrape_tripadvisor.py --type restaurant --dry-run
    ./venv/bin/python scrape_tripadvisor.py --type both --max-pages 2
    ./venv/bin/python scrape_tripadvisor.py --type hotel --resume

Fluxo:
    1. Listagens paginadas (Restaurants-g303334 / Hotels-g303334)
    2. Pagina de detalhe de cada lugar (info, coordenadas, ranking)
    3. Reviews (todas as paginas, com expansao "More")
    4. Fotos (lazy-load por scroll)
    5. Menu (restaurantes, se houver aba Menu)
    6. Comodidades (hoteis)

Escrita: tripadvisor_d1.TripAdvisorD1Writer (batch no D1 remoto).
Estado: .ta_state.json (retomada com --resume).

Anti-bot:
- Chrome real (headless), UA rotacionada, flags anti-automation
- Deteccao do desafio DataDome (geo.captcha-delivery.com):
  espera, recarrega e desiste apos TRIPADVISOR_MAX_RETRIES
- Delays aleatorios entre paginas (TRIPADVISOR_DELAY_MIN/MAX)

A estrutura HTML do TripAdvisor muda com frequencia. Toda extracao
usa JSON-LD (application/ld+json) e meta tags primeiro, com
seletores CSS de fallback; falhas de secao sao registradas em
WARNING e nao interrompem o lugar.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import logging
import math
import os
import random
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Generator, Iterable, List, Optional, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from dotenv import load_dotenv  # noqa: E402

load_dotenv()

from selenium import webdriver  # noqa: E402
from selenium.common.exceptions import (  # noqa: E402
    JavascriptException,
    NoSuchElementException,
    StaleElementReferenceException,
    TimeoutException,
    WebDriverException,
)
from selenium.webdriver.common.by import By  # noqa: E402
from selenium.webdriver.remote.webelement import WebElement  # noqa: E402
from selenium.webdriver.support import expected_conditions as EC  # noqa: E402
from selenium.webdriver.support.ui import WebDriverWait  # noqa: E402

from tripadvisor_d1 import TripAdvisorD1Writer  # noqa: E402

logger = logging.getLogger("scrape_tripadvisor")

BASE_DIR = Path(__file__).resolve().parent
STATE_PATH = BASE_DIR / ".ta_state.json"
FIXTURE_DIR = BASE_DIR / "ta_fixture"

CITY = "Imperatriz"
STATE = "MA"
CITY_CONTEXT = f"{CITY}-{STATE}"
# Geocode do TripAdvisor para Imperatriz-MA (filtra
# recomendacoes de outras cidades nas listagens).
CITY_GEOCODE = "g303334"

LISTING_URLS = {
    "restaurant": (
        "https://www.tripadvisor.com.br/"
        "Restaurants-g303334-Imperatriz_State_of_Maranhao.html"
    ),
    "hotel": (
        "https://www.tripadvisor.com.br/"
        "Hotels-g303334-Imperatriz_State_of_Maranhao-Hotels.html"
    ),
}

REVIEW_URL_PART = "-Reviews-"
GALLERY_PREFIX = "PhotoGallery-"
DETAIL_PREFIXES = ("Restaurant_Review-", "Hotel_Review-")

TA_ID_RE = re.compile(r"-d(\d+)-")
REVIEW_ID_RE = re.compile(r"-r(\d+)-")
PHOTO_ID_RE = re.compile(r"-p(\d{6,})-")

USER_AGENTS = [
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/151.0.0.0 Safari/537.36",
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36",
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36",
]

DELAY_MIN = float(os.getenv("TRIPADVISOR_DELAY_MIN", "3"))
DELAY_MAX = float(os.getenv("TRIPADVISOR_DELAY_MAX", "8"))
MAX_RETRIES = int(os.getenv("TRIPADVISOR_MAX_RETRIES", "3"))
HEADLESS = os.getenv("TRIPADVISOR_HEADLESS", "true").lower() == "true"
PAGE_TIMEOUT = 30
BLOCK_WAIT_S = 15
CHALLENGE_WAIT_S = float(os.getenv("TRIPADVISOR_CHALLENGE_WAIT", "45"))
MANUAL_CAPTCHA_WAIT_S = float(os.getenv("TRIPADVISOR_MANUAL_CAPTCHA_WAIT", "300"))

# Seletores com fallbacks (a estrutura do TA muda; a ordem e a prioridade).
SELECTORS = {
    "listing_card": [
        '[data-testid="property-card"]',
        ".property-card",
        ".listing",
        '[data-testid="listing-info"]',
    ],
    "listing_link": [
        'a[data-testid="title-link"]',
        ".property-title a",
        'a[href*="/Restaurant_Review-"]',
        'a[href*="/Hotel_Review-"]',
    ],
    "pagination_next": [
        'a[data-testid="pagination-next"]',
        ".pagination a.next",
        'a.nav.next[href*="-oa"]',
    ],
    "review_card": [
        '[data-testid="review-card"]',
        ".review-container",
        "div.reviewSelector",
        '[data-testid="REVIEW"]',
    ],
    "review_text": [
        '[data-testid="review-text"]',
        ".review-text",
        "p.partial_entry",
        '[data-testid="review-body"]',
    ],
    "review_more": [
        '[data-testid="review-text"] button',
        ".expandInline",
    ],
    "review_rating": [
        '[data-testid="bubble-rating"]',
        ".bubble_rating",
        '[class*="bubble_"]',
        "span.ui_bubble_rating",
    ],
    "review_title": [
        '[data-testid="review-title"]',
        ".review-title",
        "span.noQuotes",
    ],
    "review_date": [
        '[data-testid="review-date"]',
        ".ratingDate",
        '[data-testid="REVIEW_TITLE_DATE"]',
    ],
    "review_author": [
        '[data-testid="author-name"]',
        ".author-name",
        "div.info_text > div:first-child",
    ],
    "review_author_location": [
        '[data-testid="author-location"]',
        ".author-location",
        "div.info_text > div:nth-child(2)",
    ],
    "photo_image": [
        'img[data-testid="photo-image"]',
        ".photo-grid img",
        'img[src*="media-cdn.tripadvisor.com"]',
        "div.photo_container img",
    ],
    "photo_grid": [
        '[data-testid="photo-grid"]',
        ".photo-grid",
        "#photos",
    ],
    "menu_section": [
        '[data-testid="menu-section"]',
        ".menu-section",
        "div.menuSection",
    ],
    "menu_item": [
        '[data-testid="menu-item"]',
        ".menu-item",
        "div.menuItem",
    ],
    "amenity_category": [
        '[data-testid="amenity-category"]',
        ".amenities_category",
        "div.amenitiesSection h3",
    ],
}


class BlockedError(RuntimeError):
    """TripAdvisor (DataDome) bloqueou o browser apos todas as tentativas."""


class ScraperStop(Exception):
    """Parada graciosa: estado salvo para retomada."""


# --------------------------------------------------------------------------- urls


def add_offset(url: str, offset: int) -> str:
    """Restaurants-g303334-X.html -> Restaurants-g303334-oa30-X.html."""
    if not offset:
        return url
    return re.sub(r"(-g\d+)", rf"\1-oa{offset}", url, count=1)


def review_page_url(detail_url: str, offset: int) -> str:
    """...-Reviews-Name.html -> ...-Reviews-or10-Name.html."""
    if not offset:
        return detail_url
    return detail_url.replace(
        REVIEW_URL_PART, f"-Reviews-or{offset}-", 1
    )


def gallery_url(detail_url: str) -> Optional[str]:
    for prefix in DETAIL_PREFIXES:
        if prefix in detail_url:
            return detail_url.replace(prefix, GALLERY_PREFIX, 1)
    return None


def menu_urls(detail_url: str) -> List[str]:
    """URLs candidatos a pagina de menu (o TA reestrutura com frequencia)."""
    candidates: List[str] = []
    if "Restaurant_Review-" in detail_url:
        candidates.append(
            detail_url.replace("Restaurant_Review-", "Restaurant_Menu-", 1)
        )
        candidates.append(
            detail_url.replace(REVIEW_URL_PART, "-Menu-", 1)
        )
    return candidates


def parse_ta_id(url: str) -> Optional[str]:
    match = TA_ID_RE.search(url)
    return match.group(1) if match else None


def parse_review_id(url: str) -> Optional[str]:
    match = REVIEW_ID_RE.search(url)
    return match.group(1) if match else None


def photo_id_from(url: str, index: int) -> str:
    match = PHOTO_ID_RE.search(url)
    if match:
        return match.group(1)
    digest = hashlib.sha1(url.encode("utf-8")).hexdigest()[:12]
    return f"i{index:05d}{digest}"


# ------------------------------------------------------------------------ browser


def _stealth_script() -> str:
    return (
        "Object.defineProperty(navigator, 'webdriver', {get: () => undefined});"
        "Object.defineProperty(navigator, 'languages', "
        "{get: () => ['pt-BR', 'pt', 'en']});"
        "Object.defineProperty(navigator, 'plugins', "
        "{get: () => [1, 2, 3, 4, 5]});"
        "window.chrome = {runtime: {}};"
    )


class TripAdvisorClient:
    """Gerencia o Chrome (Selenium) com medidas anti-deteccao.

    Modo com janela (headed) + perfil persistente imita uma pessoa
    real: quando o DataDome apresenta CAPTCHA, o scraper pausa e
    espera ate 5 minutos para que voce o resolva na propria janela
    do Chrome (log instrui o que fazer).
    """

    def __init__(self, headless: bool = HEADLESS,
                 delay_min: float = DELAY_MIN,
                 delay_max: float = DELAY_MAX,
                 user_data_dir: Optional[str] = None):
        self.headless = headless
        self.delay_min = delay_min
        self.delay_max = delay_max
        self.user_data_dir = user_data_dir
        self.driver: Optional[webdriver.Chrome] = None
        self.blocks = 0
        self._last_url: Optional[str] = None

    def _build_driver(self) -> webdriver.Chrome:
        options = webdriver.ChromeOptions()
        if self.headless:
            options.add_argument("--headless=new")
        else:
            options.add_argument("--start-maximized")
        options.add_argument("--window-size=1366,768")
        options.add_argument("--lang=pt-BR")
        options.add_argument("--disable-blink-features=AutomationControlled")
        options.add_argument("--disable-dev-shm-usage")
        options.add_argument(f"--user-agent={random.choice(USER_AGENTS)}")
        if self.user_data_dir:
            options.add_argument(f"--user-data-dir={self.user_data_dir}")
        options.add_experimental_option(
            "excludeSwitches", ["enable-automation"]
        )
        options.add_experimental_option("useAutomationExtension", False)
        options.page_load_strategy = "normal"
        driver = webdriver.Chrome(options=options)
        driver.set_page_load_timeout(PAGE_TIMEOUT)
        try:
            driver.execute_cdp_cmd(
                "Page.addScriptToEvaluateOnNewDocument",
                {"source": _stealth_script()},
            )
        except WebDriverException:
            pass
        return driver

    @property
    def active(self) -> webdriver.Chrome:
        if self.driver is None:
            self.driver = self._build_driver()
        return self.driver

    def quit(self) -> None:
        if self.driver is not None:
            try:
                self.driver.quit()
            except WebDriverException:
                pass
            self.driver = None

    def get(self, url: str, retries: int = MAX_RETRIES) -> str:
        """Carrega a URL; detecta e espera o desafio DataDome.

        O DataDome avalia fingerprint + reputacao do IP. Entre as
        tentativas reciclamos o browser (novo UA/fingerprint) e
        esperamos o desafio se resolver sozinho (ele roda JS).
        """
        driver = self.active
        last_error: Optional[Exception] = None
        for attempt in range(retries + 1):
            if attempt > 0:
                self._recycle()
                driver = self.active
            try:
                driver.get(url)
            except TimeoutException:
                logger.warning("Timeout ao carregar %s", url)
            except WebDriverException as exc:
                last_error = exc
                logger.warning("WebDriver erro (%d/%d): %s",
                               attempt + 1, retries + 1, exc)
            else:
                self._last_url = url
                if self._wait_challenge_clear():
                    self._settle()
                    return driver.current_url
                self.blocks += 1
                logger.warning(
                    "DataDome bloqueio em %s (tentativa %d/%d)",
                    url, attempt + 1, retries + 1,
                )
            if attempt < retries:
                backoff = BLOCK_WAIT_S * (2 ** min(attempt, 3))
                time.sleep(backoff + random.uniform(0, 5))
        raise BlockedError(
            f"TripAdvisor bloqueou apos {retries + 1} tentativas"
            f" (ultimo erro: {last_error})"
        )

    def _try_auto_solve_captcha(self) -> bool:
        """Tenta clicar no checkbox do DataDome (funciona
        quando o desafio e so o checkbox, sem prova visual).

        O DataDome analisa o movimento do mouse, entao usamos
        um movimento curvado via Actions para parecer humano.
        """
        driver = self.driver
        if driver is None:
            return False
        frames = driver.find_elements(
            By.XPATH, '//iframe[contains(@title, "CAPTCHA")]'
        )
        if not frames:
            return False
        try:
            driver.switch_to.frame(frames[0])
            checkbox = None
            for selector in ('input[type="checkbox"]',
                               'button', 'span', 'label'):
                try:
                    checkbox = driver.find_element(
                        By.CSS_SELECTOR, selector
                    )
                    if checkbox:
                        break
                except NoSuchElementException:
                    continue
            if checkbox is None:
                driver.switch_to.default_content()
                return False
            from selenium.webdriver.common.action_chains import (
                ActionChains,
            )
            actions = ActionChains(driver)
            actions.move_to_element(checkbox)
            actions.pause(0.3)
            actions.move_by_offset(2, 2)
            actions.pause(0.2)
            actions.move_by_offset(-2, -2)
            actions.click()
            actions.perform()
            driver.switch_to.default_content()
            return True
        except (WebDriverException, Exception):
            try:
                driver.switch_to.default_content()
            except WebDriverException:
                pass
            return False

    def _wait_challenge_clear(self) -> bool:
        """Espera o desafio DataDome se resolver.

        Tenta o click no checkbox primeiro; headless espera o
        JS do desafio (ate CHALLENGE_WAIT_S); com janela
        espera ate MANUAL_CAPTCHA_WAIT_S para que voce resolva
        o CAPTCHA na propria janela do Chrome.
        """
        self._try_auto_solve_captcha()
        if not self._is_blocked():
            return True
        if not self.headless:
            timeout = MANUAL_CAPTCHA_WAIT_S
            logger.warning(
                "=" * 60
            )
            logger.warning(
                "DataDome: resolva o CAPTCHA na janela do Chrome"
                " (até %d s). O scraper continua sozinho depois.",
                int(timeout),
            )
            logger.warning("=" * 60)
        else:
            timeout = CHALLENGE_WAIT_S
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if not self._is_blocked():
                if not self.headless:
                    logger.info("Desafio resolvido, continuando.")
                return True
            time.sleep(3)
        return False

    def _recycle(self) -> None:
        """Browser novo com outro user-agent (fingerprint novo)."""
        self.quit()
        self.driver = self._build_driver()

    def _is_blocked(self) -> bool:
        driver = self.driver
        if driver is None:
            return False
        try:
            title = (driver.title or "").strip().lower()
            if title == "tripadvisor.com.br":
                return True
            source = driver.page_source[:8000].lower()
            if "captcha-delivery.com" in source or "please enable js" in source:
                return True
            if driver.find_elements(By.CSS_SELECTOR, "#cmsg"):
                return True
            if driver.find_elements(
                By.XPATH, '//iframe[contains(@title, "CAPTCHA")]'
            ):
                return True
        except WebDriverException:
            return True
        return False

    def _settle(self) -> None:
        time.sleep(random.uniform(0.5, 1.5))

    def delay(self) -> None:
        time.sleep(random.uniform(self.delay_min, self.delay_max))

    def scroll_to_bottom(self, pause: float = 1.5) -> bool:
        """Scroll lento; True se apareceram novos elementos."""
        driver = self.active
        previous = driver.execute_script(
            "return document.body.scrollHeight"
        )
        grew = False
        for _ in range(12):
            driver.execute_script(
                "window.scrollBy(0, window.innerHeight * 0.8)"
            )
            time.sleep(pause)
            try:
                current = driver.execute_script(
                    "return document.body.scrollHeight"
                )
            except JavascriptException:
                break
            if current > previous:
                grew = True
                previous = current
            else:
                break
        driver.execute_script("window.scrollTo(0, 0)")
        return grew


# --------------------------------------------------------------------- extraction


def find_first(driver, selectors: List[str],
               timeout: int = 0) -> Optional[WebElement]:
    for selector in selectors:
        try:
            if timeout:
                element = WebDriverWait(driver, timeout).until(
                    EC.presence_of_element_located((By.CSS_SELECTOR, selector))
                )
                if element:
                    return element
            else:
                return driver.find_element(By.CSS_SELECTOR, selector)
        except (NoSuchElementException, TimeoutException):
            continue
    return None


def find_all(driver, selectors: List[str]) -> List[WebElement]:
    for selector in selectors:
        try:
            elements = driver.find_elements(By.CSS_SELECTOR, selector)
            if elements:
                return elements
        except WebDriverException:
            continue
    return []


def text_of(element: Optional[WebElement]) -> str:
    if element is None:
        return ""
    try:
        return (element.text or "").strip()
    except StaleElementReferenceException:
        return ""


def attr_of(element: Optional[WebElement], name: str) -> str:
    if element is None:
        return ""
    try:
        return (element.get_attribute(name) or "").strip()
    except StaleElementReferenceException:
        return ""


def href_of(element: Optional[WebElement]) -> str:
    return attr_of(element, "href")


def meta_content(driver, property_name: str) -> str:
    for attr in ("property", "name", "itemprop"):
        try:
            element = driver.find_element(
                By.CSS_SELECTOR, f'meta[{attr}="{property_name}"]'
            )
            content = attr_of(element, "content")
            if content:
                return content
        except (NoSuchElementException, WebDriverException):
            continue
    return ""


def parse_json_ld(driver) -> List[Dict[str, Any]]:
    """Todos os blocos application/ld+json (pode ser uma lista/@graph)."""
    blocks: List[Dict[str, Any]] = []
    try:
        scripts = driver.find_elements(
            By.CSS_SELECTOR, 'script[type="application/ld+json"]'
        )
    except WebDriverException:
        return blocks
    for script in scripts:
        raw = attr_of(script, "textContent")
        if not raw:
            continue
        try:
            data = json.loads(raw)
        except (json.JSONDecodeError, ValueError):
            continue
        if isinstance(data, dict):
            graph = data.get("@graph")
            if isinstance(graph, list):
                blocks.extend(
                    item for item in graph if isinstance(item, dict)
                )
            else:
                blocks.append(data)
        elif isinstance(data, list):
            blocks.extend(item for item in data if isinstance(item, dict))
    return blocks


def json_ld_of_type(blocks: List[Dict[str, Any]],
                    types: Tuple[str, ...]) -> Optional[Dict[str, Any]]:
    for block in blocks:
        block_type = block.get("@type") or ""
        if isinstance(block_type, list):
            block_type = block_type[0] if block_type else ""
        normalized = str(block_type).strip().lower().rstrip("s")
        for wanted in types:
            if normalized == wanted.lower():
                return block
    return None


def rating_from_class(element: Optional[WebElement]) -> Optional[int]:
    """bubble_rating / ui_bubble_rating bubble_45 -> 5."""
    if element is None:
        return None
    classes = attr_of(element, "class")
    if not classes:
        return None
    for token in classes.split():
        match = re.search(r"bubble_(\d+)", token)
        if match:
            return max(1, min(5, int(int(match.group(1)) / 10 + 0.5)))
    return None


def extract_coords(driver, blocks: List[Dict[str, Any]]
                   ) -> Tuple[Optional[float], Optional[float]]:
    lat = lng = None
    try:
        lat = float(meta_content(driver, "og:latitude"))
        lng = float(meta_content(driver, "og:longitude"))
        return lat, lng
    except (TypeError, ValueError):
        pass
    for block in blocks:
        geo = block.get("geo")
        if isinstance(geo, dict):
            try:
                lat = float(geo.get("latitude"))
                lng = float(geo.get("longitude"))
            except (TypeError, ValueError):
                continue
            if lat is not None and lng is not None:
                return lat, lng
    return None, None


def extract_opening_hours(blocks: List[Dict[str, Any]]) -> Optional[str]:
    """JSON-LD openingHoursSpecification -> 'segunda-feira: 11:00-15:00; ...'."""
    days_pt = {
        "monday": "segunda-feira", "tuesday": "terça-feira",
        "wednesday": "quarta-feira", "thursday": "quinta-feira",
        "friday": "sexta-feira", "saturday": "sábado", "sunday": "domingo",
    }
    for block in blocks:
        specs = block.get("openingHoursSpecification")
        if not isinstance(specs, list):
            continue
        parts: List[str] = []
        for spec in specs:
            if not isinstance(spec, dict):
                continue
            day = spec.get("dayOfWeek")
            if isinstance(day, list):
                day = day[0] if day else ""
            day_name = days_pt.get(str(day).strip().lower().rsplit("/", 1)[-1])
            opens = str(spec.get("opens") or "").strip()
            closes = str(spec.get("closes") or "").strip()
            if day_name and opens and closes:
                parts.append(f"{day_name}: {opens}-{closes}")
        if parts:
            return "; ".join(parts)[:300]
    return None


def extract_ranking(driver) -> Optional[str]:
    """'#5 of 120 Restaurants in Imperatriz' em qualquer lugar da pagina."""
    try:
        body_text = driver.find_element(By.TAG_NAME, "body").text
    except WebDriverException:
        return None
    match = re.search(
        r"#\d+\s+of\s+[\d.,]+\s+(Restaurants|Hotels|Things to Do)[^.\n]*",
        body_text,
    )
    return match.group(0).strip()[:300] if match else None


def extract_permanently_closed(driver) -> bool:
    if find_first(driver, ['[data-testid="permanently-closed"]']):
        return True
    try:
        body_text = driver.find_element(By.TAG_NAME, "body").text.lower()
    except WebDriverException:
        return False
    return ("permanently closed" in body_text
            or "permanentemente fechado" in body_text)


# ------------------------------------------------------------------- listing


def scrape_listing(
    client: TripAdvisorClient,
    place_type: str,
    max_pages: int = 0,
) -> Generator[Tuple[str, str], None, None]:
    """(tripadvisorId, detailUrl) de toda a listagem, pagina a pagina."""
    base_url = LISTING_URLS[place_type]
    link_hint = ("Restaurant_Review" if place_type == "restaurant"
                 else "Hotel_Review")
    seen: Dict[str, str] = {}
    page = 0
    while True:
        url = add_offset(base_url, page * 30)
        logger.info("[%s] listagem pagina %d (%s)", place_type, page + 1, url)
        client.get(url)
        driver = client.active
        links: List[str] = []
        for element in find_all(driver, SELECTORS["listing_link"]):
            href = href_of(element)
            if href and link_hint in href:
                links.append(href.split("?")[0].split("#")[0])
        if not links:
            cards = find_all(driver, SELECTORS["listing_card"])
            for card in cards:
                href = href_of(find_first(card, ["a"]))
                if href and link_hint in href:
                    links.append(href.split("?")[0].split("#")[0])
        new = 0
        for href in links:
            ta_id = parse_ta_id(href)
            if not ta_id or ta_id in seen:
                continue
            seen[ta_id] = href
            new += 1
            yield ta_id, href
        page += 1
        if max_pages and page >= max_pages:
            logger.info("[%s] limite de paginas atingido (%d)",
                        place_type, max_pages)
            return
        if new == 0:
            logger.info("[%s] nenhuma entrada nova na pagina %d; fim",
                        place_type, page)
            return
        client.delay()


# -------------------------------------------------------------------- reviews


def _expand_more(driver, card: WebElement) -> None:
    """Clica no botao 'More'/'Leia mais' para revelar o texto completo."""
    for selector in SELECTORS["review_more"]:
        try:
            buttons = card.find_elements(By.CSS_SELECTOR, selector)
        except (NoSuchElementException, StaleElementReferenceException,
                WebDriverException):
            continue
        for button in buttons:
            try:
                if button.is_displayed():
                    driver.execute_script("arguments[0].click();", button)
            except (StaleElementReferenceException, WebDriverException):
                continue


def scrape_reviews(
    client: TripAdvisorClient,
    detail_url: str,
    ta_id: str,
    max_reviews: int = 0,
    max_pages: int = 200,
) -> List[Dict[str, Any]]:
    """Reviews de todas as paginas (URL orN determinista)."""
    reviews: List[Dict[str, Any]] = []
    seen_ids: set = set()
    offset = 0
    while offset < max_pages * 5:
        url = review_page_url(detail_url, offset)
        try:
            client.get(url)
        except BlockedError:
            raise
        driver = client.active
        cards = find_all(driver, SELECTORS["review_card"])
        if not cards:
            logger.info("[%s] nenhuma review na pagina or%d; fim", ta_id, offset)
            break
        page_new = 0
        for card in cards:
            review = _parse_review_card(driver, card, url)
            if not review:
                continue
            review_id = str(review.get("reviewId") or "")
            if review_id in seen_ids:
                continue
            seen_ids.add(review_id)
            reviews.append(review)
            page_new += 1
            if max_reviews and len(reviews) >= max_reviews:
                break
        if page_new == 0:
            logger.info("[%s] reviews repetidas em or%d; fim", ta_id, offset)
            break
        if max_reviews and len(reviews) >= max_reviews:
            break
        offset += 5
        client.delay()
    return reviews


def _parse_review_card(driver, card: WebElement,
                       page_url: str) -> Optional[Dict[str, Any]]:
    _expand_more(driver, card)
    link = href_of(find_first(card, ['a[href*="ShowUserReviews"]']))
    review_id = parse_review_id(link) or attr_of(card, "data-reviewid")
    if not review_id:
        fingerprint = f"{author_name}|{title}|{body[:200]}"
        review_id = "unknown-" + hashlib.sha1(
            fingerprint.encode("utf-8")
        ).hexdigest()[:12]

    author_el = find_first(card, SELECTORS["review_author"])
    author_name = text_of(author_el)
    author_location = text_of(
        find_first(card, SELECTORS["review_author_location"])
    )
    contributions = None
    helpful = None
    try:
        footer_text = text_of(find_first(card, ["div.member_info"]))
    except WebDriverException:
        footer_text = ""
    if footer_text:
        contrib_match = re.search(r"([\d.,]+)\s+contributions?", footer_text,
                                  re.I)
        if contrib_match:
            contributions = _to_int(contrib_match.group(1))
        helpful_match = re.search(r"([\d.,]+)\s+helpful votes?", footer_text,
                                  re.I)
        if helpful_match:
            helpful = _to_int(helpful_match.group(1))

    rating = rating_from_class(find_first(card, SELECTORS["review_rating"]))
    title = text_of(find_first(card, SELECTORS["review_title"]))
    text_el = find_first(card, SELECTORS["review_text"])
    body = text_of(text_el)
    date_text = text_of(find_first(card, SELECTORS["review_date"]))
    visit_date = _extract_visit_date(body)
    if not visit_date and date_text:
        visit_date = _extract_visit_date(date_text)

    photo_urls: List[str] = []
    for img in find_all(card, ['img[src*="media-cdn.tripadvisor.com"]'])[:6]:
        src = attr_of(img, "src") or attr_of(img, "data-src")
        if src:
            photo_urls.append(src)

    verified = bool(
        find_first(card, ['[data-testid="verified-review"]', ".verified"])
    )
    language = attr_of(text_el, "lang") or "pt"

    return {
        "reviewId": review_id,
        "authorName": author_name or None,
        "authorLocation": author_location or None,
        "authorContributionCount": contributions,
        "authorHelpfulVotes": helpful,
        "rating": rating or 0,
        "title": title or None,
        "text": body[:10000] or None,
        "date": _normalize_date(date_text) or None,
        "visitDate": visit_date or None,
        "photos": photo_urls or None,
        "isVerified": verified,
        "language": language[:10] or "pt",
        "rawData": {"pageUrl": page_url},
    }


def _to_int(value: str) -> Optional[int]:
    cleaned = re.sub(r"[^\d]", "", value or "")
    return int(cleaned) if cleaned else None


def _extract_visit_date(text: str) -> Optional[str]:
    """'Visited October 2024' / 'Visite outubro 2024' -> '2024-10'."""
    months_pt = {
        "janeiro": 1, "fevereiro": 2, "março": 3, "abril": 4,
        "maio": 5, "junho": 6, "julho": 7, "agosto": 8,
        "setembro": 9, "outubro": 10, "novembro": 11, "dezembro": 12,
    }
    months_en = {
        "january": 1, "february": 2, "march": 3, "april": 4, "may": 5,
        "june": 6, "july": 7, "august": 8, "september": 9,
        "october": 10, "november": 11, "december": 12,
    }
    match = re.search(
        r"(?:visited|visite|visitou)\s+([a-záàâãéêíóôõúç]+)\s+(\d{4})",
        (text or "").lower(),
    )
    if not match:
        return None
    month_name, year = match.group(1), int(match.group(2))
    month = months_pt.get(month_name) or months_en.get(month_name)
    if not month:
        return None
    return f"{year:04d}-{month:02d}"


def _normalize_date(text: str) -> Optional[str]:
    """'Written October 15, 2024' -> '2024-10-15'."""
    months = {
        "january": 1, "february": 2, "march": 3, "april": 4, "may": 5,
        "june": 6, "july": 7, "august": 8, "september": 9,
        "october": 10, "november": 11, "december": 12,
        "janeiro": 1, "fevereiro": 2, "março": 3, "abril": 4,
        "maio": 5, "junho": 6, "julho": 7, "agosto": 8,
        "setembro": 9, "outubro": 10, "novembro": 11, "dezembro": 12,
    }
    match = re.search(
        r"(?:written|escrito|escreveu)\s+([a-záàâãéêíóôõúç]+)\s+(\d{1,2}),?\s+(\d{4})",
        (text or "").lower(),
    )
    if not match:
        return None
    month = months.get(match.group(1))
    if not month:
        return None
    return f"{int(match.group(3)):04d}-{month:02d}-{int(match.group(2)):02d}"


# -------------------------------------------------------------------- photos


def scrape_photos(
    client: TripAdvisorClient,
    detail_url: str,
    ta_id: str,
    max_photos: int = 0,
) -> List[Dict[str, Any]]:
    """Galeria de fotos (lazy-load por scroll)."""
    url = gallery_url(detail_url)
    if not url:
        return []
    try:
        client.get(url)
    except BlockedError:
        raise
    driver = client.active
    client.scroll_to_bottom(pause=2.0)
    photos: List[Dict[str, Any]] = []
    seen_urls: set = set()
    for index, element in enumerate(find_all(driver,
                                             SELECTORS["photo_image"])):
        if max_photos and len(photos) >= max_photos:
            break
        src = attr_of(element, "src") or attr_of(element, "data-src")
        if not src or src in seen_urls:
            continue
        seen_urls.add(src)
        caption = attr_of(element, "alt") or attr_of(element, "title")
        photo_id = photo_id_from(src, index)
        parent_link = _parent_href(element)
        if parent_link:
            photo_id = photo_id_from(parent_link, index)
        photos.append({
            "photoId": photo_id,
            "url": _full_image_url(src),
            "thumbnailUrl": src,
            "caption": caption or None,
            "authorName": None,
            "authorLocation": None,
            "date": None,
            "type": _photo_type(caption),
            "width": None,
            "height": None,
            "rawData": {"galleryUrl": url},
        })
    return photos


def _parent_href(element: WebElement) -> str:
    try:
        anchor = element.find_element(
            By.XPATH, "./ancestor::a[1]"
        )
        return attr_of(anchor, "href")
    except (NoSuchElementException, StaleElementReferenceException,
            WebDriverException):
        return ""


def _full_image_url(src: str) -> str:
    """photo-cdn thumbnails: pede a versao maior quando possivel."""
    if "media-cdn.tripadvisor.com" not in src:
        return src
    return re.sub(r"/photo-[sm]/(?=[^/]+\.(jpg|jpeg|png))", "/photo-w/",
                  src) or src


def _photo_type(caption: str) -> Optional[str]:
    text = (caption or "").lower()
    if "menu" in text:
        return "menu"
    if any(word in text for word in ("quarto", "room", "suite")):
        return "room"
    if any(word in text for word in ("comida", "prato", "food", "dish")):
        return "food"
    if any(word in text for word in ("exterior", "fachada")):
        return "exterior"
    if any(word in text for word in ("interior", "sala")):
        return "interior"
    return None


# ---------------------------------------------------------------------- menu


def scrape_menu(
    client: TripAdvisorClient,
    detail_url: str,
    ta_id: str,
) -> List[Dict[str, Any]]:
    """Itens de menu (restaurantes); vazio se nao houver pagina de menu."""
    for url in menu_urls(detail_url):
        try:
            client.get(url)
        except BlockedError:
            raise
        driver = client.active
        items = _parse_menu(driver)
        if items:
            logger.info("[%s] menu: %d itens", ta_id, len(items))
            return items
        logger.info("[%s] sem itens de menu em %s", ta_id, url)
    return []


def _extract_menu(driver) -> List[Dict[str, Any]]:
    """Menu contido na propria pagina de detalhe (modo local)."""
    return _parse_menu(driver)


def _parse_menu(driver) -> List[Dict[str, Any]]:
    items: List[Dict[str, Any]] = []
    sections = find_all(driver, SELECTORS["menu_section"])
    if not sections:
        sections = [driver.find_element(By.TAG_NAME, "body")]
    for section in sections:
        section_name = text_of(find_first(section, ["h2", "h3", "h4"]))
        for element in find_all(section, SELECTORS["menu_item"]):
            name = text_of(find_first(element, ["h3", "h4", "h5",
                                                ".name", ".item-name"]))
            if not name:
                name = text_of(element).split("\n")[0] if element else ""
            name = name.strip()
            if not name:
                continue
            price = _extract_price(text_of(element))
            description_el = find_first(element, [".description", ".desc",
                                                  "p"])
            description = text_of(description_el)
            if description == name:
                description = ""
            items.append({
                "sectionName": section_name or None,
                "itemName": name[:300],
                "description": description[:1000] or None,
                "price": price,
                "currency": "BRL",
                "isVegetarian": False,
                "isVegan": False,
                "isGlutenFree": False,
                "isSpicy": False,
                "photoUrl": None,
                "sortOrder": len(items),
                "rawData": None,
            })
    return items


def _extract_price(text: str) -> Optional[str]:
    match = re.search(r"(R\$\s*[\d.,]+|RS\s*[\d.,]+|\$\s*[\d.,]+)",
                      text or "")
    return match.group(1).strip() if match else None


# ------------------------------------------------------------------ hotel bits


def scrape_amenities(
    driver,
    ta_id: str,
) -> List[Dict[str, Any]]:
    """Comodidades do hotel organizadas por categoria."""
    amenities: List[Dict[str, Any]] = []
    seen: set = set()
    blocks = parse_json_ld(driver)
    hotel_block = json_ld_of_type(blocks, ("hotel",))
    if hotel_block:
        features = hotel_block.get("amenityFeature")
        if isinstance(features, list):
            for feature in features:
                if isinstance(feature, dict):
                    name = str(feature.get("name") or "").strip()
                    if name and (name, True) not in seen:
                        seen.add((name, True))
                        amenities.append({
                            "category": "Amenities",
                            "amenity": name[:300],
                            "details": None,
                            "isIncluded": True,
                            "rawData": feature,
                        })
                elif isinstance(feature, str) and feature.strip():
                    name = feature.strip()
                    if (name, True) not in seen:
                        seen.add((name, True))
                        amenities.append({
                            "category": "Amenities",
                            "amenity": name[:300],
                            "details": None,
                            "isIncluded": True,
                            "rawData": None,
                        })
    if amenities:
        return amenities

    for category_el in find_all(driver, SELECTORS["amenity_category"]):
        category = text_of(category_el) or "Amenities"
        container = None
        try:
            parent = category_el.find_element(By.XPATH, "..")
            container = parent
        except (NoSuchElementException, WebDriverException):
            container = driver.find_element(By.TAG_NAME, "body")
        if container is None:
            continue
        for item in find_all(container, ["li", "span", "div"]):
            name = text_of(item)
            if not name or len(name) > 80 or name.lower() == category.lower():
                continue
            key = (category, name)
            if key in seen:
                continue
            seen.add(key)
            amenities.append({
                "category": category[:100],
                "amenity": name[:300],
                "details": None,
                "isIncluded": True,
                "rawData": None,
            })
    return amenities


def _hotel_fields(blocks: List[Dict[str, Any]],
                  driver) -> Dict[str, Any]:
    """Campos especificos de hotel via JSON-LD + DOM."""
    fields: Dict[str, Any] = {}
    hotel_block = json_ld_of_type(blocks, ("hotel",))
    if hotel_block:
        star = hotel_block.get("starRating")
        if isinstance(star, dict):
            fields["hotelClass"] = str(star.get("ratingValue") or "")[:50]
        elif star:
            fields["hotelClass"] = str(star)[:50]
        fields["checkInTime"] = str(hotel_block.get("checkinTime")
                                    or "")[:50] or None
        fields["checkOutTime"] = str(hotel_block.get("checkoutTime")
                                     or "")[:50] or None
    checkin = find_first(driver, ['[data-testid="CHECK_IN"]',
                                  ".checkin-time"])
    checkout = find_first(driver, ['[data-testid="CHECK_OUT"]',
                                   ".checkout-time"])
    if not fields.get("checkInTime") and checkin:
        fields["checkInTime"] = text_of(checkin)[:50] or None
    if not fields.get("checkOutTime") and checkout:
        fields["checkOutTime"] = text_of(checkout)[:50] or None
    return fields


# ----------------------------------------------------------------- restaurant


def scrape_restaurant(
    client: TripAdvisorClient,
    url: str,
    ta_id: str,
    opts: argparse.Namespace,
) -> Dict[str, Any]:
    client.get(url)
    return _extract_restaurant(client.active, url, ta_id, opts)


def _extract_restaurant(
    driver,
    url: str,
    ta_id: str,
    opts: argparse.Namespace,
) -> Dict[str, Any]:
    """Extrai dados de restaurante de um driver ja carregado
    (pagina ao vivo ou arquivo local)."""
    blocks = parse_json_ld(driver)
    restaurant = json_ld_of_type(blocks, ("restaurant", "foodestablishment",
                                          "localbusiness"))

    name = _clean_name(meta_content(driver, "og:title"))
    if not name and restaurant:
        name = _clean_name(restaurant.get("name"))
    if not name:
        heading = find_first(driver, ["h1"])
        name = _clean_name(text_of(heading))

    address_text = _address_text(driver, restaurant)
    phone = _phone(driver, restaurant)
    website = _website(driver, restaurant)
    lat, lng = extract_coords(driver, blocks)
    rating = _aggregate_rating(driver, restaurant)
    review_count = _review_count(driver, restaurant)
    price_range = _price_range(driver, restaurant)
    cuisines = _cuisines(driver, restaurant)
    features = _features(driver)
    meals = _meals(driver)
    dietary = _dietary(driver)
    ranking = extract_ranking(driver)
    hours = extract_opening_hours(blocks)
    if not hours:
        hours = _hours_from_dom(driver)
    awards = _awards(driver)
    permanently_closed = extract_permanently_closed(driver)

    place: Dict[str, Any] = {
        "tripadvisorId": ta_id,
        "url": url,
        "placeType": "restaurant",
        "name": name,
        "address": address_text,
        "neighborhood": None,
        "city": CITY,
        "state": STATE,
        "postcode": None,
        "lat": lat,
        "lng": lng,
        "category": "restaurant",
        "phone": phone,
        "website": website,
        "rating": rating,
        "reviewCount": review_count,
        "priceRange": price_range,
        "cuisines": cuisines,
        "meals": meals,
        "features": features,
        "dietaryRestrictions": dietary,
        "awards": awards,
        "ranking": ranking,
        "openingHours": hours,
        "permanentlyClosed": permanently_closed,
        "rawData": None,
    }
    place["menu"] = (
        _extract_menu(driver) if opts.menus else []
    )
    return place


def scrape_hotel(
    client: TripAdvisorClient,
    url: str,
    ta_id: str,
    opts: argparse.Namespace,
) -> Dict[str, Any]:
    client.get(url)
    return _extract_hotel(client.active, url, ta_id, opts)


def _extract_hotel(
    driver,
    url: str,
    ta_id: str,
    opts: argparse.Namespace,
) -> Dict[str, Any]:
    """Extrai dados de hotel de um driver ja carregado
    (pagina ao vivo ou arquivo local)."""
    blocks = parse_json_ld(driver)
    hotel = json_ld_of_type(blocks, ("hotel", "lodgingbusiness"))

    name = _clean_name(meta_content(driver, "og:title"))
    if not name and hotel:
        name = _clean_name(hotel.get("name"))
    if not name:
        heading = find_first(driver, ["h1"])
        name = _clean_name(text_of(heading))

    address_text = _address_text(driver, hotel)
    phone = _phone(driver, hotel)
    website = _website(driver, hotel)
    lat, lng = extract_coords(driver, blocks)
    rating = _aggregate_rating(driver, hotel)
    review_count = _review_count(driver, hotel)
    price_range = _price_range(driver, hotel)
    ranking = extract_ranking(driver)
    hours = extract_opening_hours(blocks)
    permanently_closed = extract_permanently_closed(driver)
    hotel_fields = _hotel_fields(blocks, driver)

    place: Dict[str, Any] = {
        "tripadvisorId": ta_id,
        "url": url,
        "placeType": "hotel",
        "name": name,
        "address": address_text,
        "neighborhood": None,
        "city": CITY,
        "state": STATE,
        "postcode": None,
        "lat": lat,
        "lng": lng,
        "category": "hotel",
        "phone": phone,
        "website": website,
        "rating": rating,
        "reviewCount": review_count,
        "priceRange": price_range,
        "cuisines": None,
        "meals": None,
        "features": None,
        "dietaryRestrictions": None,
        "awards": None,
        "ranking": ranking,
        "openingHours": hours,
        "permanentlyClosed": permanently_closed,
        "hotelClass": hotel_fields.get("hotelClass"),
        "checkInTime": hotel_fields.get("checkInTime"),
        "checkOutTime": hotel_fields.get("checkOutTime"),
        "hotelStyle": None,
        "languagesSpoken": None,
        "rawData": None,
    }
    place["amenities"] = (
        scrape_amenities(driver, ta_id) if opts.amenities else []
    )
    return place


def _clean_name(value: Any) -> Optional[str]:
    text = str(value or "").strip()
    text = re.sub(r"\s+", " ", text)
    return text[:300] or None


def _address_text(driver, block: Optional[Dict[str, Any]]
                  ) -> Optional[str]:
    if block and isinstance(block.get("address"), dict):
        addr = block["address"]
        parts = [
            addr.get("streetAddress"),
            addr.get("addressLocality"),
            addr.get("addressRegion"),
            addr.get("postalCode"),
            addr.get("addressCountry"),
        ]
        text = ", ".join(str(p) for p in parts if p)
        if text:
            return text[:500]
    address_meta = meta_content(driver, "og:description")
    if address_meta:
        lines = [ln.strip() for ln in address_meta.split("|") if ln.strip()]
        if lines:
            return " | ".join(lines)[:500]
    element = find_first(
        driver,
        ['[data-testid="address"]', ".address",
         'span[class*="street-address"]', ".contact-info"],
    )
    return text_of(element)[:500] or None


def _phone(driver, block: Optional[Dict[str, Any]]) -> Optional[str]:
    if block and block.get("telephone"):
        phone = str(block["telephone"]).strip()
        if phone:
            return phone[:50]
    phone_meta = meta_content(driver, "og:phone")
    if phone_meta:
        return phone_meta[:50]
    element = find_first(driver, ['[data-testid="phone"]',
                                  'a[href^="tel:"]', ".phone"])
    if element is not None:
        text = text_of(element) or attr_of(element, "href")
        return text.replace("tel:", "").strip()[:50] or None
    return None


def _website(driver, block: Optional[Dict[str, Any]]) -> Optional[str]:
    if block and block.get("url"):
        return str(block["url"])[:500]
    element = find_first(driver, ['[data-testid="website"]',
                                  'a[class*="website"]', 'a[rel="nofollow"]'])
    href = href_of(element)
    if href and "tripadvisor.com" not in href:
        return href[:500]
    return None


def _aggregate_rating(driver, block: Optional[Dict[str, Any]]
                      ) -> Optional[float]:
    if block and isinstance(block.get("aggregateRating"), dict):
        try:
            return float(block["aggregateRating"].get("ratingValue"))
        except (TypeError, ValueError):
            pass
    element = find_first(driver, ['[data-testid="rating-bubble"]',
                                  ".bubble_rating",
                                  '[class*="bubble_"]'])
    rating = rating_from_class(element)
    return float(rating) if rating else None


def _review_count(driver, block: Optional[Dict[str, Any]]
                  ) -> Optional[int]:
    if block and isinstance(block.get("aggregateRating"), dict):
        try:
            count = int(block["aggregateRating"].get("reviewCount") or 0)
            if count:
                return count
        except (TypeError, ValueError):
            pass
    text = ""
    element = find_first(driver, ['[data-testid="review-count"]',
                                  ".review-count",
                                  'a[href$="#REVIEWS"]',
                                  'a[href*="REVIEWS"]'])
    text = text_of(element)
    if not text:
        try:
            text = driver.find_element(By.TAG_NAME, "body").text
        except WebDriverException:
            return None
    match = re.search(r"([\d.,]+)\s+(reviews|avaliações|aval\.?)", text, re.I)
    if not match:
        match = re.search(r"([\d.,]+)\s+avaliações", text, re.I)
    if not match:
        return None
    return _to_int(match.group(1))


def _price_range(driver, block: Optional[Dict[str, Any]]
                 ) -> Optional[str]:
    if block and block.get("priceRange"):
        return str(block["priceRange"])[:50]
    for selector in ('[data-testid="price-range"]', ".price-range",
                     'span[class*="price"]'):
        element = find_first(driver, [selector])
        text = text_of(element)
        if text and ("$" in text or "R$" in text):
            return text[:50]
    return None


def _cuisines(driver, block: Optional[Dict[str, Any]]) -> Optional[List[str]]:
    if block and block.get("servesCuisine"):
        cuisines = block["servesCuisine"]
        if isinstance(cuisines, list):
            return [str(c)[:100] for c in cuisines if c][:20]
        if cuisines:
            return [str(cuisines)[:100]]
    element = find_first(driver, ['[data-testid="cuisines"]',
                                  ".cuisines", 'span[class*="cuisine"]'])
    text = text_of(element)
    if not text:
        return None
    items = [item.strip() for item in re.split(r"[,;]", text) if item.strip()]
    return items[:20] or None


def _features(driver) -> Optional[List[str]]:
    element = find_first(driver, ['[data-testid="features"]',
                                  ".features", ".details",
                                  '[class*="amenit"]'])
    text = text_of(element)
    if not text:
        return None
    items = [item.strip() for item in re.split(r"[,;•\n]", text)
             if item.strip()]
    return items[:30] or None


def _meals(driver) -> Optional[List[str]]:
    """'Breakfast, Lunch, Dinner' -> lista."""
    known = ("breakfast", "lunch", "dinner", "brunch", "late night",
             "café da manhã", "almoço", "jantar", "lanche")
    try:
        body_text = driver.find_element(By.TAG_NAME, "body").text.lower()
    except WebDriverException:
        return None
    found = [meal for meal in known if meal in body_text]
    return found[:10] or None


def _dietary(driver) -> Optional[List[str]]:
    known = ("vegetarian", "vegan", "gluten free", "halal", "kosher",
             "vegetariano", "vegano", "sem glúten")
    try:
        body_text = driver.find_element(By.TAG_NAME, "body").text.lower()
    except WebDriverException:
        return None
    found = [meal for meal in known if meal in body_text]
    return found[:10] or None


def _awards(driver) -> Optional[List[str]]:
    elements = find_all(driver, ['[data-testid="award"]',
                                 ".award", '[class*="badge"]',
                                 '[class*="travellers_choice"]'])
    awards = [text_of(el) for el in elements[:10]]
    awards = [a for a in awards if a]
    return awards[:10] or None


def _hours_from_dom(driver) -> Optional[str]:
    element = find_first(driver, ['[data-testid="hours"]', ".hours",
                                  '[class*="opening-hours"]',
                                  'table[class*="hours"]'])
    text = text_of(element)
    return text[:300] or None


# ---------------------------------------------------------------------- state


class ScraperState:
    """Progresso em .ta_state.json (retomada com --resume)."""

    VERSION = 1

    def __init__(self, path: Path = STATE_PATH):
        self.path = path
        self.data: Dict[str, Any] = {
            "version": self.VERSION,
            "startedAt": _now_iso(),
            "listing": {},
            "places": {},
            "stats": {"places": 0, "reviews": 0, "photos": 0,
                      "menus": 0, "amenities": 0, "errors": 0},
        }

    def load(self) -> bool:
        if not self.path.is_file():
            return False
        try:
            with self.path.open(encoding="utf-8") as handle:
                loaded = json.load(handle)
        except (OSError, json.JSONDecodeError):
            logger.warning("Estado ilegivel, recomecando: %s", self.path)
            return False
        if isinstance(loaded, dict) and loaded.get("version") == self.VERSION:
            self.data = loaded
            return True
        return False

    def save(self) -> None:
        self.data["lastUpdate"] = _now_iso()
        tmp = self.path.with_suffix(".json.tmp")
        with tmp.open("w", encoding="utf-8") as handle:
            json.dump(self.data, handle, ensure_ascii=False, indent=2)
        tmp.replace(self.path)

    def mark_listing_done(self, place_type: str, url: str) -> None:
        entry = self.data["listing"].setdefault(
            place_type, {"pages": [], "urls": []}
        )
        if url not in entry["pages"]:
            entry["pages"].append(url)

    def listing_url_done(self, place_type: str, url: str) -> bool:
        entry = self.data["listing"].get(place_type)
        return bool(entry and url in entry.get("pages", []))

    def is_place_done(self, ta_id: str) -> bool:
        return ta_id in self.data["places"]

    def mark_place(self, ta_id: str, place: Dict[str, Any]) -> None:
        self.data["places"][ta_id] = {
            "name": place.get("name"),
            "url": place.get("url"),
            "placeType": place.get("placeType"),
            "reviews": len(place.get("reviews") or []),
            "photos": len(place.get("photos") or []),
            "menu": len(place.get("menu") or []),
            "amenities": len(place.get("amenities") or []),
            "doneAt": _now_iso(),
        }
        stats = self.data["stats"]
        stats["places"] += 1
        stats["reviews"] += len(place.get("reviews") or [])
        stats["photos"] += len(place.get("photos") or [])
        stats["menus"] += len(place.get("menu") or [])
        stats["amenities"] += len(place.get("amenities") or [])

    def mark_error(self, ta_id: str, error: str) -> None:
        self.data["places"][ta_id] = {
            "error": error[:500], "failedAt": _now_iso()
        }
        self.data["stats"]["errors"] += 1


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


# -------------------------------------------------------------------- local


def extract_canonical_url(driver) -> Optional[str]:
    """URL real da pagina salva (canonical ou og:url)."""
    element = find_first(driver, ['link[rel="canonical"]'])
    href = attr_of(element, "href")
    if href and href.startswith("http"):
        return href
    content = meta_content(driver, "og:url")
    if content and content.startswith("http"):
        return content
    return None


def classify_local_page(driver) -> Tuple[str, Optional[str]]:
    """Classifica um arquivo salvo:
    ('listing', None) | ('detail', 'restaurant'|'hotel') | ('unknown', None)."""
    canonical = extract_canonical_url(driver) or ""
    blocks = parse_json_ld(driver)
    if json_ld_of_type(blocks, ("restaurant", "foodestablishment")):
        return "detail", "restaurant"
    if json_ld_of_type(blocks, ("hotel", "lodgingbusiness")):
        return "detail", "hotel"
    if "Restaurant_Review-" in canonical:
        return "detail", "restaurant"
    if "Hotel_Review-" in canonical:
        return "detail", "hotel"
    restaurant_links = driver.find_elements(
        By.CSS_SELECTOR, 'a[href*="/Restaurant_Review-"]'
    )
    hotel_links = driver.find_elements(
        By.CSS_SELECTOR, 'a[href*="/Hotel_Review-"]'
    )
    if len(restaurant_links) + len(hotel_links) >= 5:
        return "listing", None
    return "unknown", None


def extract_listing_links(driver) -> List[Tuple[str, str, str]]:
    """(ta_id, url, place_type) de uma listagem salva,
    sem duplicados, na ordem da pagina."""
    results: List[Tuple[str, str, str]] = []
    seen: set = set()
    selectors = (
        'a[href*="/Restaurant_Review-"]',
        'a[href*="/Hotel_Review-"]',
    )
    for selector in selectors:
        place_type = ("restaurant" if "Restaurant" in selector
                      else "hotel")
        for element in driver.find_elements(By.CSS_SELECTOR, selector):
            href = (attr_of(element, "href") or "").split("?")[0]
            href = href.split("#")[0]
            if not href or not href.startswith("http"):
                continue
            if f"-{CITY_GEOCODE}-" not in href:
                continue
            ta_id = parse_ta_id(href)
            if not ta_id or ta_id in seen:
                continue
            seen.add(ta_id)
            results.append((ta_id, href, place_type))
    return results


def extract_listing_items(driver) -> List[Dict[str, Any]]:
    """Itens do JSON-LD ItemList de uma listagem salva.

    O "OS 10 MELHORES" traz, por lugar: position (ranking),
    name, address, geo (lat/lng), url e aggregateRating
    (ratingValue, reviewCount) — dados suficientes para
    gravar o lugar sem abrir a pagina de detalhe.
    """
    items: List[Dict[str, Any]] = []
    try:
        scripts = driver.find_elements(
            By.CSS_SELECTOR, 'script[type="application/ld+json"]'
        )
    except WebDriverException:
        return items
    for script in scripts:
        raw = attr_of(script, "textContent")
        if not raw:
            continue
        try:
            data = json.loads(raw)
        except (json.JSONDecodeError, ValueError):
            continue
        if not isinstance(data, dict):
            continue
        if data.get("@type") != "ItemList":
            continue
        for entry in data.get("itemListElement") or []:
            if not isinstance(entry, dict):
                continue
            place = entry.get("item")
            if not isinstance(place, dict):
                continue
            ta_id = parse_ta_id(str(place.get("url") or ""))
            if not ta_id:
                continue
            rating = place.get("aggregateRating") or {}
            geo = place.get("geo") or {}
            addr = place.get("address") or {}
            street = str(addr.get("streetAddress") or "").strip()
            locality = str(addr.get("addressLocality") or "").strip()
            region = str(addr.get("addressRegion") or "").strip()
            address = ", ".join(p for p in (street, locality,
                                                region) if p)
            items.append({
                "ta_id": ta_id,
                "position": entry.get("position"),
                "name": str(place.get("name") or "").strip(),
                "address": address or None,
                "lat": _to_float(geo.get("latitude")),
                "lng": _to_float(geo.get("longitude")),
                "rating": _to_float(rating.get("ratingValue")),
                "reviewCount": _to_int(
                    str(rating.get("reviewCount") or "")
                ),
                "url": str(place.get("url") or "").split("?")[0],
            })
    return items


def _to_float(value: Any) -> Optional[float]:
    try:
        return float(str(value).strip())
    except (TypeError, ValueError):
        return None


def _place_from_listing_item(
    item: Dict[str, Any],
) -> Optional[Dict[str, Any]]:
    """Monta o lugar a partir de um item do ItemList
    da listagem (dados parciais: sem telefone,
    reviews completos, fotos ou amenidades)."""
    name = item.get("name")
    lat = item.get("lat")
    lng = item.get("lng")
    if not name or lat is None or lng is None:
        return None
    position = item.get("position")
    ranking = None
    if position is not None:
        ranking = f"#{position} em Imperatriz (top TripAdvisor)"
    url = item.get("url") or ""
    if "HotelHighlight-" in url:
        url = url.replace("HotelHighlight-", "Hotel_Review-", 1)
    elif "RestaurantHighlight-" in url:
        url = url.replace("RestaurantHighlight-",
                          "Restaurant_Review-", 1)
    return {
        "tripadvisorId": item["ta_id"],
        "url": url,
        "placeType": "hotel" if "Hotel" in url else "restaurant",
        "name": name,
        "address": item.get("address"),
        "neighborhood": None,
        "city": CITY,
        "state": STATE,
        "postcode": None,
        "lat": lat,
        "lng": lng,
        "category": "hotel" if "Hotel" in url else "restaurant",
        "phone": None,
        "website": None,
        "rating": item.get("rating"),
        "reviewCount": item.get("reviewCount"),
        "priceRange": None,
        "cuisines": None,
        "meals": None,
        "features": None,
        "dietaryRestrictions": None,
        "awards": None,
        "ranking": ranking,
        "openingHours": None,
        "permanentlyClosed": False,
        "hotelClass": None,
        "checkInTime": None,
        "checkOutTime": None,
        "hotelStyle": None,
        "languagesSpoken": None,
        "rawData": {"source": "listing-itemlist"},
        "reviews": [],
        "photos": [],
        "menu": [],
        "amenities": [],
    }


def run_local(
    files: List[str],
    writer: Optional[TripAdvisorD1Writer],
    state: ScraperState,
    opts: argparse.Namespace,
) -> None:
    """Processa paginas salvas pelo usuario (modo offline).

    - Listagem: imprime as URLs de detalhe para o usuario
      salvar (e grava em .ta_listing_urls.txt)
    - Detalhe: extrai tudo o que estiver na pagina salva
      (info + reviews inline + fotos inline + menu) e
      grava no D1
    """
    client = TripAdvisorClient(headless=True, delay_min=0, delay_max=0)
    listing_urls: List[str] = []
    try:
        driver = client.active
        for raw_path in files:
            path = Path(raw_path).expanduser()
            if not path.is_file():
                logger.error("Arquivo nao encontrado: %s", path)
                continue
            logger.info("Processando %s", path.name)
            driver.get(path.as_uri())
            time.sleep(1)
            kind, place_type = classify_local_page(driver)
            if kind == "listing":
                links = extract_listing_links(driver)
                items = extract_listing_items(driver)
                logger.info(
                    "[listagem] %d links, %d itens no ranking "
                    "(ItemList)", len(links), len(items),
                )
                # Dados do ranking: grava o que a listagem
                # ja traz (nome, endereco, coordenada,
                # rating, ranking) e deixa a url de
                # detalhe para uma proxima passada.
                for item in items:
                    ta_id = item["ta_id"]
                    if state.is_place_done(ta_id):
                        continue
                    place = _place_from_listing_item(item)
                    if place is None:
                        continue
                    state.mark_place(ta_id, place)
                    if writer is not None:
                        writer.save_place(place)
                if writer is not None:
                    writer.flush()
                for ta_id, url, ptype in links:
                    listing_urls.append(url)
                    logger.info("  [%s] d%s | %s", ptype, ta_id,
                                url.split("/")[-1][:70])
                continue
            if kind == "unknown":
                logger.warning(
                    "[?] nao foi possivel classificar %s", path.name
                )
                continue
            canonical = extract_canonical_url(driver)
            ta_id = parse_ta_id(canonical or "")
            if not ta_id:
                logger.warning(
                    "[?] sem tripadvisorId em %s", path.name
                )
                continue
            if place_type == "restaurant":
                place = _extract_restaurant(driver, canonical,
                                                ta_id, opts)
            else:
                place = _extract_hotel(driver, canonical,
                                           ta_id, opts)
            place["cityContext"] = CITY_CONTEXT
            place["reviews"] = [
                _parse_review_card(driver, card, canonical or "")
                for card in find_all(driver, SELECTORS["review_card"])
            ]
            place["photos"] = _extract_local_photos(driver)
            state.mark_place(ta_id, place)
            if writer is not None:
                writer.save_place(place)
                writer.flush()
            logger.info(
                "[%s] %s: %d reviews, %d fotos, %d menu",
                ta_id, place.get("name"),
                len(place["reviews"]), len(place["photos"]),
                len(place.get("menu") or []),
            )
    finally:
        client.quit()
    if listing_urls:
        out = BASE_DIR / ".ta_listing_urls.txt"
        with out.open("w", encoding="utf-8") as handle:
            handle.write("\n".join(dict.fromkeys(listing_urls)))
        logger.info(
            "URLs de detalhe salvas em %s (%d) — salve cada "
            "pagina e passe os arquivos em --local",
            out, len(set(listing_urls)),
        )
        print("\n=== URLs PARA SALVAR (abra cada uma e salve "
              "a pagina) ===")
        for url in dict.fromkeys(listing_urls):
            print(url)


def _extract_local_photos(driver) -> List[Dict[str, Any]]:
    """Fotos presentes na propria pagina salva (sem paginacao)."""
    driver_url = ""
    photos: List[Dict[str, Any]] = []
    seen_urls: set = set()
    for index, element in enumerate(
        find_all(driver, SELECTORS["photo_image"])
    ):
        src = attr_of(element, "src") or attr_of(element, "data-src")
        if not src or src in seen_urls:
            continue
        seen_urls.add(src)
        caption = attr_of(element, "alt") or attr_of(element, "title")
        photo_id = photo_id_from(_parent_href(element) or src, index)
        photos.append({
            "photoId": photo_id,
            "url": _full_image_url(src),
            "thumbnailUrl": src,
            "caption": caption or None,
            "authorName": None,
            "authorLocation": None,
            "date": None,
            "type": _photo_type(caption),
            "width": None,
            "height": None,
            "rawData": {"source": "local-page"},
        })
    return photos


# ------------------------------------------------------------------------ main


def run_scrape(
    client: TripAdvisorClient,
    writer: Optional[TripAdvisorD1Writer],
    state: ScraperState,
    place_type: str,
    opts: argparse.Namespace,
) -> None:
    logger.info("=== %s: inicio (max-pages=%s, limit=%s) ===",
                place_type, opts.max_pages, opts.limit)
    listing = scrape_listing(client, place_type, opts.max_pages)
    processed = 0
    try:
        for ta_id, detail_url in listing:
            if opts.limit and processed >= opts.limit:
                logger.info("Limite de lugares atingido (%d)", opts.limit)
                break
            state.mark_listing_done(place_type, detail_url)
            if state.is_place_done(ta_id) and opts.resume:
                logger.info("[%s] ja raspado; pulando", ta_id)
                continue
            try:
                place = _scrape_place(client, place_type, detail_url, ta_id, opts)
                reviews = scrape_reviews(
                    client, detail_url, ta_id, opts.max_reviews
                )
                place["reviews"] = reviews
                place["photos"] = scrape_photos(
                    client, detail_url, ta_id, opts.max_photos
                )
                state.mark_place(ta_id, place)
                if writer is not None:
                    writer.save_place(place)
                logger.info(
                    "[%s] %s: %d reviews, %d fotos, %d menu items",
                    ta_id, place.get("name"), len(reviews),
                    len(place["photos"]), len(place.get("menu") or []),
                )
            except BlockedError as exc:
                state.mark_error(ta_id, str(exc))
                state.save()
                logger.error("BLOQUEADO: %s", exc)
                raise ScraperStop(str(exc))
            except (WebDriverException, TimeoutException) as exc:
                state.mark_error(ta_id, str(exc))
                logger.error("[%s] erro de browser: %s", ta_id, exc)
                client.quit()
            except Exception as exc:
                state.mark_error(ta_id, f"{type(exc).__name__}: {exc}")
                logger.exception("[%s] falha inesperada", ta_id)
            processed += 1
            state.save()
            if writer is not None:
                writer.flush()
            client.delay()
    except BlockedError as exc:
        state.save()
        logger.error("BLOQUEADO durante a listagem: %s", exc)
        raise ScraperStop(str(exc))

    stats = state.data["stats"]
    logger.info(
        "=== %s: fim. lugares=%d reviews=%d fotos=%d erros=%d ===",
        place_type, stats["places"], stats["reviews"], stats["photos"],
        stats["errors"],
    )


def _scrape_place(client: TripAdvisorClient, place_type: str, url: str,
                  ta_id: str, opts: argparse.Namespace) -> Dict[str, Any]:
    if place_type == "restaurant":
        place = scrape_restaurant(client, url, ta_id, opts)
    else:
        place = scrape_hotel(client, url, ta_id, opts)
    place["cityContext"] = CITY_CONTEXT
    return place


def self_test() -> int:
    """Executa a extracao contra fixtures locais (sem rede)."""
    fixtures = {
        "restaurant": FIXTURE_DIR / "restaurant.html",
        "hotel": FIXTURE_DIR / "hotel.html",
    }
    failures = 0
    client = TripAdvisorClient(headless=True, delay_min=0, delay_max=0)
    try:
        for place_type, fixture in fixtures.items():
            if not fixture.is_file():
                logger.error("Fixture ausente: %s", fixture)
                failures += 1
                continue
            url = fixture.as_uri()
            driver = client.active
            driver.get(url)
            blocks = parse_json_ld(driver)
            logger.info("[%s] blocos JSON-LD: %d", place_type, len(blocks))
            if place_type == "restaurant":
                place = _extract_fixture_restaurant(driver, blocks, url)
            else:
                place = _extract_fixture_hotel(driver, blocks, url)
            print(json.dumps(place, ensure_ascii=False, indent=2,
                             default=str)[:4000])
            failures += _validate_fixture(place, place_type)
    finally:
        client.quit()
    return failures


def _extract_fixture_restaurant(driver, blocks, url) -> Dict[str, Any]:
    ta_id = "1234567"
    restaurant = json_ld_of_type(blocks, ("restaurant",))
    place: Dict[str, Any] = {
        "tripadvisorId": ta_id,
        "url": url,
        "placeType": "restaurant",
        "name": _clean_name(meta_content(driver, "og:title")),
        "address": _address_text(driver, restaurant),
        "phone": _phone(driver, restaurant),
        "website": _website(driver, restaurant),
        "lat": extract_coords(driver, blocks)[0],
        "lng": extract_coords(driver, blocks)[1],
        "rating": _aggregate_rating(driver, restaurant),
        "reviewCount": _review_count(driver, restaurant),
        "priceRange": _price_range(driver, restaurant),
        "cuisines": _cuisines(driver, restaurant),
        "features": _features(driver),
        "meals": _meals(driver),
        "dietaryRestrictions": _dietary(driver),
        "ranking": extract_ranking(driver),
        "openingHours": extract_opening_hours(blocks),
        "permanentlyClosed": extract_permanently_closed(driver),
    }
    place["reviews"] = [
        _parse_review_card(driver, card, url)
        for card in find_all(driver, SELECTORS["review_card"])
    ]
    place["menu"] = _parse_menu(driver)
    return place


def _extract_fixture_hotel(driver, blocks, url) -> Dict[str, Any]:
    ta_id = "7654321"
    hotel = json_ld_of_type(blocks, ("hotel",))
    place: Dict[str, Any] = {
        "tripadvisorId": ta_id,
        "url": url,
        "placeType": "hotel",
        "name": _clean_name(meta_content(driver, "og:title")),
        "address": _address_text(driver, hotel),
        "phone": _phone(driver, hotel),
        "lat": extract_coords(driver, blocks)[0],
        "lng": extract_coords(driver, blocks)[1],
        "rating": _aggregate_rating(driver, hotel),
        "reviewCount": _review_count(driver, hotel),
        "priceRange": _price_range(driver, hotel),
        "ranking": extract_ranking(driver),
        "permanentlyClosed": extract_permanently_closed(driver),
    }
    place.update(_hotel_fields(blocks, driver))
    place["amenities"] = scrape_amenities(driver=driver,
                                          ta_id=ta_id)
    place["reviews"] = [
        _parse_review_card(driver, card, url)
        for card in find_all(driver, SELECTORS["review_card"])
    ]
    return place


def _validate_fixture(place: Dict[str, Any], place_type: str) -> int:
    required_common = ["name", "address", "lat", "lng", "rating",
                       "reviewCount"]
    missing = [key for key in required_common
               if place.get(key) in (None, "", 0)]
    if place_type == "restaurant":
        if not place.get("cuisines"):
            missing.append("cuisines")
        if not place.get("reviews"):
            missing.append("reviews")
        if not place.get("menu"):
            missing.append("menu")
    else:
        if not place.get("amenities"):
            missing.append("amenities")
        if not place.get("checkInTime"):
            missing.append("checkInTime")
    if missing:
        logger.error("[%s] fixture: campos faltando: %s",
                     place_type, missing)
        return 1
    logger.info("[%s] fixture: todos os campos extraidos", place_type)
    return 0


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Scraper do TripAdvisor (Imperatriz-MA) -> Cloudflare D1"
    )
    parser.add_argument("--type", choices=["restaurant", "hotel", "both"],
                        default="both")
    parser.add_argument("--max-pages", type=int, default=0,
                        help="paginas da listagem por tipo (0 = todas)")
    parser.add_argument("--max-reviews", type=int, default=0,
                        help="maximo de reviews por lugar (0 = todas)")
    parser.add_argument("--max-photos", type=int, default=0,
                        help="maximo de fotos por lugar (0 = todas)")
    parser.add_argument("--limit", type=int, default=0,
                        help="maximo de lugares por tipo (0 = todos)")
    parser.add_argument("--no-reviews", action="store_true")
    parser.add_argument("--no-photos", action="store_true")
    parser.add_argument("--no-menus", action="store_true")
    parser.add_argument("--no-amenities", action="store_true")
    parser.add_argument("--dry-run", action="store_true",
                        help="extrai e imprime, sem gravar no D1")
    parser.add_argument("--no-save", action="store_true",
                        help="n grava no D1 (sem impressao detalhada)")
    parser.add_argument("--resume", action="store_true",
                        help="retoma do .ta_state.json")
    parser.add_argument("--state", default=str(STATE_PATH))
    parser.add_argument("--self-test", action="store_true",
                        help="valida a extracao contra fixtures locais")
    parser.add_argument("--local", nargs="+", default=None,
                        help="processa paginas HTML salvas "
                             "(listagem ou detalhe) em vez "
                             "de raspar ao vivo")
    parser.add_argument("--headed", action="store_true",
                        help="abre o Chrome com janela visivel (como "
                             "uma pessoa); pausa para resolver o "
                             "CAPTCHA do DataDome manualmente")
    parser.add_argument("--user-data-dir", default=None,
                        help="perfil persistente do Chrome "
                             "(cookies/Cache sobrevivem entre execucoes)")
    parser.add_argument("--log-level", default="INFO")
    args = parser.parse_args(argv)

    logging.basicConfig(
        level=getattr(logging, args.log_level.upper(), logging.INFO),
        format="%(asctime)s %(levelname)s %(message)s",
    )

    if args.self_test:
        return self_test()

    state = ScraperState(Path(args.state))
    resumed = False
    if args.resume and state.load():
        resumed = True
        logger.info("Estado retomado: %s lugares, %d erros",
                    len(state.data["places"]),
                    state.data["stats"]["errors"])

    writer: Optional[TripAdvisorD1Writer] = None
    if not args.dry_run and not args.no_save:
        try:
            writer = TripAdvisorD1Writer.from_env()
            if not writer.connect():
                return 1
        except SystemExit as exc:
            logger.error("%s", exc)
            return 1

    opts = argparse.Namespace(
        max_pages=args.max_pages,
        max_reviews=0 if args.no_reviews else args.max_reviews,
        max_photos=0 if args.no_photos else args.max_photos,
        menus=not args.no_menus,
        amenities=not args.no_amenities,
        limit=args.limit,
        resume=args.resume,
    )

    if args.local:
        run_local(args.local, writer, state, opts)
        state.save()
        if writer is not None:
            writer.close()
        totals = writer.totals if writer is not None else {}
        if totals:
            logger.info(
                "D1 totais: lugares=%d reviews=%d fotos=%d "
                "menus=%d amenidades=%d erros=%d",
                totals.get("places", 0), totals.get("reviews", 0),
                totals.get("photos", 0), totals.get("menus", 0),
                totals.get("amenities", 0), totals.get("errors", 0),
            )
        return 0

    client = TripAdvisorClient(
        headless=not args.headed,
        user_data_dir=args.user_data_dir,
    )
    types = (["restaurant", "hotel"] if args.type == "both"
             else [args.type])
    exit_code = 0
    try:
        for place_type in types:
            try:
                run_scrape(client, writer, state, place_type, opts)
            except ScraperStop:
                exit_code = 2
                break
    finally:
        state.save()
        if writer is not None:
            writer.flush()
            writer.close()
        client.quit()

    if writer is not None:
        totals = writer.totals
        logger.info(
            "D1 totais: lugares=%d reviews=%d fotos=%d menus=%d "
            "amenidades=%d erros=%d",
            totals["places"], totals["reviews"], totals["photos"],
            totals["menus"], totals["amenities"], totals["errors"],
        )
    if not resumed:
        logger.info("Estado salvo em %s (retome com --resume)", state.path)
    return exit_code


if __name__ == "__main__":
    sys.exit(main())
