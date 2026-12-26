#!/usr/bin/env python3
"""Upload de variantes WebP para R2 em lotes de 10 imagens.

Salva o mapeamento incrementalmente após cada lote para não perder progresso.
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import json
import subprocess
import sys

SRC_DIR = Path("/home/irismar/uber/backend/data/menu_images_webp")
BUCKET = "uber-assets-staging"
MAPEAMENTO_SAIDA = Path("/home/irismar/uber/backend/data/menu_images_r2_map.json")
R2_PUBLIC_BASE = "https://pub-uber-assets-staging.r2.cloudflarestorage.com"
LOTE_TAMANHO = 10


def carregar_mapeamento_existente() -> dict[str, str]:
    if MAPEAMENTO_SAIDA.exists():
        with open(MAPEAMENTO_SAIDA, encoding="utf-8") as f:
            return json.load(f)
    return {}


def salvar_mapeamento(mapeamento: dict[str, str]) -> None:
    with open(MAPEAMENTO_SAIDA, "w", encoding="utf-8") as f:
        json.dump(mapeamento, f, ensure_ascii=False, indent=2)


def upload_arquivo(caminho: Path) -> tuple[str, str | None, str | None]:
    chave = f"menu_images/{caminho.name}"
    try:
        resultado = subprocess.run(
            [
                "wrangler",
                "r2",
                "object",
                "put",
                f"{BUCKET}/{chave}",
                "--file",
                str(caminho),
                "--remote",
            ],
            capture_output=True,
            text=True,
            timeout=30,
        )
        if resultado.returncode == 0:
            url = f"{R2_PUBLIC_BASE}/{chave}"
            return chave, url, None
        return chave, None, (resultado.stderr or resultado.stdout or "erro desconhecido").strip()
    except Exception as exc:  # noqa: BLE001
        return chave, None, str(exc)


def main() -> None:
    mapeamento = carregar_mapeamento_existente()
    ja_enviados = set(mapeamento.keys())

    arquivos = sorted(
        f for f in SRC_DIR.iterdir() if f.is_file() and f.suffix.lower() == ".webp"
    )

    # Filtrar já enviados
    pendentes = [
        f for f in arquivos
        if f"menu_images/{f.name}" not in ja_enviados
    ]

    total = len(arquivos)
    ja_tem = total - len(pendentes)
    print(f"Total de arquivos: {total}")
    print(f"Já enviados: {ja_tem}")
    print(f"Pendentes: {len(pendentes)}")
    print(f"Lote de {LOTE_TAMANHO} por vez")

    sucessos = 0
    falhas = 0

    for i in range(0, len(pendentes), LOTE_TAMANHO):
        lote = pendentes[i:i + LOTE_TAMANHO]
        print(f"\n--- Lote {i // LOTE_TAMANHO + 1}: {len(lote)} arquivos ---")

        with ThreadPoolExecutor(max_workers=5) as executor:
            futuros = {executor.submit(upload_arquivo, arq): arq for arq in lote}
            for futuro in as_completed(futuros):
                chave, url, erro = futuro.result()
                if url:
                    mapeamento[chave] = url
                    sucessos += 1
                else:
                    falhas += 1
                    print(f"  FALHA {chave}: {erro}", file=sys.stderr)

        # Salvar após cada lote
        salvar_mapeamento(mapeamento)
        print(f"  Salvo. Total no mapa: {len(mapeamento)} (ok +{sucessos}, falha {falhas})")

    print(f"\nConcluído: {sucessos} sucessos, {falhas} falhas")
    print(f"Mapeamento final: {len(mapeamento)} entradas")
    print(f"Salvo em: {MAPEAMENTO_SAIDA}")


if __name__ == "__main__":
    main()
