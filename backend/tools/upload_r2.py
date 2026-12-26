#!/usr/bin/env python3
"""Upload das variantes WebP para o R2 (bucket uber-assets-staging).

Usa wrangler r2 object put em paralelo via ThreadPoolExecutor.
Gera um mapeamento: imagem_original -> {variante: url_publica}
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

# URLs públicas do R2 staging (ajustar conforme o domínio configurado)
R2_PUBLIC_BASE = "https://pub-uber-assets-staging.r2.cloudflarestorage.com"


def upload_arquivo(caminho: Path) -> tuple[str, str | None, str | None]:
    """Faz upload de um arquivo para o R2 e retorna (chave, url, erro)."""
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
        return chave, None, resultado.stderr.strip() or resultado.stdout.strip()
    except Exception as exc:  # noqa: BLE001
        return chave, None, str(exc)


def main() -> None:
    arquivos = sorted(
        f for f in SRC_DIR.iterdir() if f.is_file() and f.suffix.lower() == ".webp"
    )
    total = len(arquivos)
    print(f"Arquivos para upload: {total}")

    mapeamento: dict[str, str] = {}
    sucessos = 0
    falhas = 0

    with ThreadPoolExecutor(max_workers=8) as executor:
        futuros = {executor.submit(upload_arquivo, arq): arq for arq in arquivos}
        for futuro in as_completed(futuros):
            chave, url, erro = futuro.result()
            if url:
                mapeamento[chave] = url
                sucessos += 1
            else:
                falhas += 1
                print(f"FALHA {chave}: {erro}", file=sys.stderr)

            if (sucessos + falhas) % 500 == 0:
                print(f"  Processados: {sucessos + falhas}/{total} (ok={sucessos}, falha={falhas})")

    # Salva mapeamento
    with open(MAPEAMENTO_SAIDA, "w", encoding="utf-8") as f:
        json.dump(mapeamento, f, ensure_ascii=False, indent=2)

    print(f"\nConcluído: {sucessos} sucessos, {falhas} falhas")
    print(f"Mapeamento salvo em: {MAPEAMENTO_SAIDA}")


if __name__ == "__main__":
    main()
