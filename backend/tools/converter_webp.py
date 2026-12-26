#!/usr/bin/env python3
"""Converter imagens do backend para WebP em múltiplos tamanhos e densidades.

Variantes por imagem (manter aspect ratio):
  - thumb   : 200 px  (qualidade 80)
  - small   : 400 px  (qualidade 80)
  - medium  : 800 px  (qualidade 80)
  - large   : 1200 px (qualidade 80)
  - thumb_2x : 400 px  (qualidade 80)  -> mesma exibição, mais pixels
  - small_2x : 800 px  (qualidade 80)
  - medium_2x: 1600 px (qualidade 80)
  - large_2x : 2400 px (qualidade 80)

Saída local: backend/data/menu_images_webp/{base}_{variante}.webp
"""

from __future__ import annotations

from pathlib import Path
from PIL import Image
import sys

SRC_DIR = Path("/home/irismar/uber/backend/data/menu_images")
DST_DIR = Path("/home/irismar/uber/backend/data/menu_images_webp")

# (suffix, largura_maxima, qualidade)
VARIANTES = [
    ("thumb",   200, 80),
    ("small",   400, 80),
    ("medium",  800, 80),
    ("large",  1200, 80),
    ("thumb_2x", 400, 80),
    ("small_2x", 800, 80),
    ("medium_2x", 1600, 80),
    ("large_2x", 2400, 80),
]


def redimensionar_manter_aspect(img: Image.Image, largura_max: int) -> Image.Image:
    """Redimensiona mantendo aspect ratio, nunca aumenta além do original."""
    w, h = img.size
    if w <= largura_max:
        return img
    nova_altura = int(h * largura_max / w)
    return img.resize((largura_max, nova_altura), Image.LANCZOS)


def converter_arquivo(caminho: Path) -> list[str]:
    base = caminho.stem  # nome sem extensão
    saidas: list[str] = []
    with Image.open(caminho) as img:
        # Converte para RGB se necessário (WebP não suporta RGBA sem perda de alfa)
        if img.mode in ("RGBA", "P", "LA"):
            img = img.convert("RGB")
        for sufixo, largura_max, qualidade in VARIANTES:
            red = redimensionar_manter_aspect(img, largura_max)
            nome_saida = f"{base}_{sufixo}.webp"
            caminho_saida = DST_DIR / nome_saida
            red.save(caminho_saida, "WEBP", quality=qualidade, method=6)
            saidas.append(str(caminho_saida))
    return saidas


def main(limite: int | None = None) -> None:
    DST_DIR.mkdir(parents=True, exist_ok=True)
    arquivos = sorted(
        f
        for f in SRC_DIR.iterdir()
        if f.is_file() and f.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp"}
    )
    if limite:
        arquivos = arquivos[:limite]

    total = 0
    erros = 0
    for arq in arquivos:
        try:
            saidas = converter_arquivo(arq)
            total += len(saidas)
        except Exception as exc:  # noqa: BLE001
            erros += 1
            print(f"ERRO {arq.name}: {exc}", file=sys.stderr)

    print(f"Convertidos: {len(arquivos)} arquivos -> {total} variantes WebP")
    if erros:
        print(f"Erros: {erros}", file=sys.stderr)


if __name__ == "__main__":
    lim = int(sys.argv[1]) if len(sys.argv) > 1 else None
    main(limite=lim)
