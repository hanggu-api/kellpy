#!/usr/bin/env python3
"""Gera o mapeamento imagem_original -> {variante: url_publica} para o app Flutter.

Lê menu_images_r2_map.json (produzido pelo upload_r2.py) e agrupa por imagem base.
Saída: backend/data/menu_links_para_app.json

Estrutura de saída:
{
  "vitta_abc123.jpg": {
    "original": "vitta_abc123.jpg",
    "variantes": {
      "thumb": "https://pub-.../menu_images/vitta_abc123_thumb.webp",
      "small": "...",
      "medium": "...",
      "large": "...",
      "thumb_2x": "...",
      "small_2x": "...",
      "medium_2x": "...",
      "large_2x": "..."
    }
  },
  ...
}
"""

from __future__ import annotations

import json
import re
from pathlib import Path

MAPEAMENTO_ENTRADA = Path("/home/irismar/uber/backend/data/menu_images_r2_map.json")
SAIDA_APP = Path("/home/irismar/uber/backend/data/menu_links_para_app.json")

# Sufixo das variantes -> chave amigável para o app
SUFIXO_PARA_CHAVE = {
    "thumb": "thumb",
    "small": "small",
    "medium": "medium",
    "large": "large",
    "thumb_2x": "thumb_2x",
    "small_2x": "small_2x",
    "medium_2x": "medium_2x",
    "large_2x": "large_2x",
}

# Regex para extrair nome base e sufixo: nomebase_sufixo.ext
RE_VARIANTE = re.compile(r"^(.+?)_(thumb|small|medium|large)(_2x)?\.webp$")


def extrair_base_e_variante(nome_arquivo: str) -> tuple[str, str | None]:
    """Retorna (nome_base, chave_variante) ou (nome_base, None) se não for variante."""
    m = RE_VARIANTE.match(nome_arquivo)
    if not m:
        return nome_arquivo, None
    base = m.group(1)
    sufixo = m.group(2)
    denso = m.group(3) or ""
    chave = SUFIXO_PARA_CHAVE.get(sufixo + denso)
    return base, chave


def main() -> None:
    with open(MAPEAMENTO_ENTRADA, encoding="utf-8") as f:
        mapeamento = json.load(f)

    agrupado: dict[str, dict] = {}
    for chave_r2, url in mapeamento.items():
        # chave_r2 está como "menu_images/arquivo.webp"
        nome_arquivo = chave_r2.split("/")[-1]
        base, variante = extrair_base_e_variante(nome_arquivo)

        if base not in agrupado:
            # Extensao original: remove o sufixo de variante e o .webp
            agrupado[base] = {
                "original": base,
                "variantes": {},
            }

        if variante:
            agrupado[base]["variantes"][variante] = url

    with open(SAIDA_APP, "w", encoding="utf-8") as f:
        json.dump(agrupado, f, ensure_ascii=False, indent=2)

    total_imagens = len(agrupado)
    total_variantes = sum(len(v["variantes"]) for v in agrupado.values())
    print(f"Imagens agrupadas: {total_imagens}")
    print(f"Total de variantes mapeadas: {total_variantes}")
    print(f"Saída: {SAIDA_APP}")


if __name__ == "__main__":
    main()
