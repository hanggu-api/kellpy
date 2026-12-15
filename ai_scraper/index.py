"""
Module index for ai_scraper.

Uso:
    from ai_scraper import AiScraper, Product, StoreInfo, ExtractionResult
"""
from .config import ai_config, AiConfig
from .schemas import Product, StoreInfo, ExtractionResult, ExtractionResult
from .engine import AiScraper

__all__ = [
    "ai_config",
    "AiConfig",
    "Product",
    "StoreInfo",
    "ExtractionResult",
    "AiScraper",
]
