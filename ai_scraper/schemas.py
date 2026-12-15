"""
Esquemas de dados para extração de conteúdo de lojas online.

Cada esquema define a estrutura dos dados que queremos extrair de uma
página de loja online.
"""
from dataclasses import dataclass, field
from typing import Optional, List


@dataclass
class Product:
    """Representa um produto extraído de uma loja."""
    name: str
    price: Optional[str] = None
    original_price: Optional[str] = None
    url: Optional[str] = None
    description: Optional[str] = None
    rating: Optional[float] = None
    reviews_count: Optional[int] = None
    brand: Optional[str] = None
    category: Optional[str] = None
    sku: Optional[str] = None
    available: bool = True


@dataclass
class StoreInfo:
    """Informações da loja online."""
    name: str
    url: str
    category: str = "general"
    products: List[Product] = field(default_factory=list)
    total_products: int = 0
    extraction_method: str = "ai"
    confidence: float = 0.0


@dataclass
class ExtractionResult:
    """Resultado total da extração."""
    store: StoreInfo
    raw_html: str = ""
    extraction_time_ms: int = 0
    error: Optional[str] = None
