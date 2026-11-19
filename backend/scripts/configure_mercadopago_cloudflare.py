#!/usr/bin/env python3
"""Configure Marketplace and Point credentials on the production Cloudflare Worker."""

from __future__ import annotations

import argparse
import getpass
import json
import re
import secrets
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Callable

BACKEND_DIR = Path(__file__).resolve().parents[1]
WRANGLER_CONFIG = BACKEND_DIR / "wrangler.production.toml"
WORKER_NAME = "uber-backend"
WORKER_URL = "https://uber-backend.carrobomebarato.workers.dev"

FIXED_VALUES = {
    "MERCADOPAGO_REDIRECT_URI": (
        f"{WORKER_URL}/api/v1/payments/mercadopago/store/callback"
    ),
    "MERCADOPAGO_ONLINE_WEBHOOK_URL": (
        f"{WORKER_URL}/api/v1/payments/webhooks/mercadopago"
    ),
    "MERCADOPAGO_POINT_ENVIRONMENT": "production",
    "MERCADOPAGO_POINT_REDIRECT_URI": (
        f"{WORKER_URL}/api/v1/payments/mercadopago-point/provider/callback"
    ),
    "MERCADOPAGO_POINT_WEBHOOK_URL": (
        f"{WORKER_URL}/api/v1/payments/webhooks/mercadopago/point"
    ),
}

SECRET_PROMPTS = (
    ("MERCADOPAGO_CLIENT_ID", "Marketplace Client ID"),
    ("MERCADOPAGO_CLIENT_SECRET", "Marketplace Client Secret"),
    ("MERCADOPAGO_ONLINE_WEBHOOK_SECRET", "Marketplace webhook signing secret"),
    ("MERCADOPAGO_POINT_CLIENT_ID", "Point Client ID"),
    ("MERCADOPAGO_POINT_CLIENT_SECRET", "Point Client Secret"),
    ("MERCADOPAGO_POINT_WEBHOOK_SECRET", "Point webhook signing secret"),
)


class SetupCancelled(Exception):
    """Raised when the operator declines to generate an encryption key."""


def parse_secret_names(output: str) -> set[str]:
    secrets_list = json.loads(output)
    if not isinstance(secrets_list, list):
        raise ValueError("Formato inesperado na lista de secrets do Wrangler.")
    names = {
        item["name"]
        for item in secrets_list
        if isinstance(item, dict) and isinstance(item.get("name"), str)
    }
    return names


def collect_secrets(
    existing_names: set[str],
    prompt_secret: Callable[[str], str],
    prompt_confirmation: Callable[[str], str],
) -> dict[str, str]:
    payload = dict(FIXED_VALUES)
    for key, label in SECRET_PROMPTS:
        value = prompt_secret(f"{label}: ")
        if not value.strip():
            raise ValueError(f"{label} não pode ficar vazio.")
        payload[key] = value

    if "MERCADOPAGO_ENCRYPTION_KEY" not in existing_names:
        existing_key = prompt_secret(
            "Chave de criptografia existente (64 hex; vazio se não houver): "
        )
        if existing_key:
            if not re.fullmatch(r"[a-fA-F0-9]{64}", existing_key):
                raise ValueError("A chave de criptografia deve ter 64 caracteres hexadecimais.")
            payload["MERCADOPAGO_ENCRYPTION_KEY"] = existing_key
        else:
            confirmation = prompt_confirmation(
                "Sem chave existente, digite GERAR para criar uma nova: "
            )
            if confirmation != "GERAR":
                raise SetupCancelled
            payload["MERCADOPAGO_ENCRYPTION_KEY"] = secrets.token_hex(32)

    return payload


def run_wrangler(
    arguments: list[str], input_text: str | None = None
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["npx", "wrangler", *arguments, "--config", str(WRANGLER_CONFIG)],
        cwd=BACKEND_DIR,
        input=input_text,
        text=True,
        capture_output=True,
        check=False,
    )


def redact_output(text: str, values: list[str]) -> str:
    for value in values:
        if value:
            text = text.replace(value, "[OCULTO]")
    return text


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Configure Marketplace and Point credentials on Cloudflare."
    )
    parser.add_argument(
        "--show-secrets",
        action="store_true",
        help="show credential characters while typing instead of masking them",
    )
    args = parser.parse_args()

    if not sys.stdin.isatty():
        print("Execute este script em um terminal interativo.", file=sys.stderr)
        return 2
    if shutil.which("npx") is None:
        print("npx não foi encontrado. Instale o Node.js/npm antes de continuar.", file=sys.stderr)
        return 2

    prompt_secret = input if args.show_secrets else getpass.getpass
    if args.show_secrets:
        print(
            "ATENÇÃO: os valores digitados ficarão visíveis no terminal e no "
            "histórico visual da sessão."
        )

    result = run_wrangler(["secret", "list"])
    if result.returncode != 0:
        print("Não foi possível consultar os secrets do Worker.")
        if result.stderr.strip():
            print(result.stderr.strip(), file=sys.stderr)
        print("Confirme o login com `npx wrangler login` e tente novamente.")
        return 1

    try:
        existing_names = parse_secret_names(result.stdout)
    except (json.JSONDecodeError, ValueError) as error:
        print(f"Não foi possível interpretar a lista de secrets: {error}", file=sys.stderr)
        return 1

    if "MERCADOPAGO_ENCRYPTION_KEY" in existing_names:
        print("A chave de criptografia existente será preservada.")

    try:
        payload = collect_secrets(existing_names, prompt_secret, input)
    except SetupCancelled:
        print("Configuração cancelada; nenhum secret foi enviado.")
        return 1
    except ValueError as error:
        print(f"Entrada inválida: {error}", file=sys.stderr)
        return 1

    print(f"\nDestino: Worker {WORKER_NAME} em produção.")
    print("Os valores serão enviados via stdin do Wrangler e não serão exibidos.")
    print("Webhooks Marketplace: /api/v1/payments/webhooks/mercadopago/stores")
    print("Webhook Point: /api/v1/payments/webhooks/mercadopago/point")
    print(f"Secrets/vars a configurar: {', '.join(sorted(payload))}")
    if input("Digite ENVIAR para confirmar: ") != "ENVIAR":
        print("Configuração cancelada; nenhum secret foi enviado.")
        return 1

    upload = run_wrangler(
        ["secret", "bulk"],
        input_text=json.dumps(payload, separators=(",", ":")),
    )
    if upload.returncode != 0:
        detail = redact_output(upload.stderr.strip(), list(payload.values()))
        print(f"Falha ao enviar os secrets para o Cloudflare (código {upload.returncode}).")
        if detail:
            print(detail, file=sys.stderr)
        return 1

    print("Configuração enviada ao Cloudflare para:")
    for name in sorted(payload):
        print(f"- {name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
