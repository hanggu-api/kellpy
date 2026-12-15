"""
Configuração do motor de raspagem baseada em IA.

Uso das chaves de API:
- ABRIR_AI_API_KEY: Chave de API para o provedor de IA escolhido
- ABBRIR_AI_MODEL: Modelo de IA a ser usado (padrão: openai/gpt-4o-mini)

Exemplo de configuração no arquivo .env:
    ABBRIR_AI_API_KEY=sk-proj-xxx
    ABBRIR_AI_MODEL=openai/gpt-4o-mini
"""
import os
from dataclasses import dataclass
from typing import Optional


@dataclass
class AiConfig:
    """Configuração do provedor de IA."""
    api_key: Optional[str] = None
    model: str = "openai/gpt-4o-mini"
    base_url: Optional[str] = None
    timeout: int = 30

    @classmethod
    def from_env(cls) -> "AiConfig":
        """Carrega a configuração a partir de variáveis de ambiente."""
        return cls(
            api_key=os.getenv("ABBRIR_AI_API_KEY"),
            model=os.getenv("ABBRIR_AI_MODEL", "openai/gpt-4o-mini"),
            base_url=os.getenv("ABBRIR_AI_BASE_URL"),
            timeout=int(os.getenv("ABBRIR_AI_TIMEOUT", "30")),
        )

    @property
    def is_configured(self) -> bool:
        """Verifica se a configuração está pronta."""
        return self.api_key is not None


# Instância global de configuração
ai_config = AiConfig.from_env()
