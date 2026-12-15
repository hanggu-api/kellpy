"""
ai_scraper - Motor de raspagem baseada em IA para lojas online.

Uso:
    from ai_scraper import AiScraper, Product, StoreInfo, ExtractionResult
"""
from .config import ai_config, AiConfig
from .schemas import Product, StoreInfo, ExtractionResult
from .engine import AiScraper

__version__ = "0.1.0"
__all__ = [
    "ai_config",
    "AiConfig",
    "Product",
    "StoreInfo",
    "ExtractionResult",
    "AiScraper",
]
