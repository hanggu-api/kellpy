#!/usr/bin/env python3
"""Run a realistic client/provider flow against a running API.

The script creates uniquely named test users and intentionally does not print
JWTs or passwords. Test records for the completed ride are kept for auditing;
the disposable account used for deletion is anonymized by the API.
"""

from __future__ import annotations

import argparse
import sys
import time
import uuid
from typing import Any

import requests


class E2EFailure(RuntimeError):
    pass


class Api:
    def __init__(self, base_url: str, timeout: float) -> None:
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout

    def request(
        self,
        method: str,
        path: str,
        token: str | None = None,
        body: dict[str, Any] | None = None,
        expected: int | tuple[int, ...] = 200,
        extra_headers: dict[str, str] | None = None,
    ) -> dict[str, Any] | list[Any]:
        expected_codes = (expected,) if isinstance(expected, int) else expected
        headers = {"Content-Type": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        if extra_headers:
            headers.update(extra_headers)

        try:
            response = requests.request(
                method,
                f"{self.base_url}{path}",
                headers=headers,
                json=body,
                timeout=self.timeout,
            )
        except requests.RequestException as exc:
            raise E2EFailure(f"{method} {path}: API indisponivel: {exc}") from exc

        try:
            payload = response.json()
        except ValueError:
            payload = {"raw": response.text[:300]}

        if response.status_code not in expected_codes:
            raise E2EFailure(
                f"{method} {path}: esperado {expected_codes}, "
                f"recebido {response.status_code}: {payload}"
            )
        return payload


def require(condition: bool, message: str) -> None:
    if not condition:
        raise E2EFailure(message)


def object_id(payload: dict[str, Any], key: str) -> str:
    value = payload.get(key)
    require(isinstance(value, str) and value, f"Resposta sem {key}: {payload}")
    return value


def token_from(payload: dict[str, Any]) -> str:
    token = payload.get("token")
    require(isinstance(token, str) and token, "Resposta de autenticacao sem token")
    return token


def main() -> int:
    parser = argparse.ArgumentParser(description="Teste E2E do fluxo cliente/prestador")
    parser.add_argument(
        "--base-url",
        default="http://localhost:3001/api/v1",
        help="URL base da API, sem barra final (padrao: %(default)s)",
    )
    parser.add_argument("--timeout", type=float, default=10, help="Timeout HTTP em segundos")
    args = parser.parse_args()

    api = Api(args.base_url, args.timeout)
    run_id = uuid.uuid4().hex[:10]
    client_email = f"e2e.client.{run_id}@test.invalid"
    provider_email = f"e2e.provider.{run_id}@test.invalid"
    client_phone = f"119{int(time.time()) % 10_000_000:07d}"
    provider_phone = f"118{int(time.time()) % 10_000_000:07d}"
    password = f"E2E-{run_id}-Password!"

    print(f"[1/14] API e banco: {args.base_url}")
    health = api.request("GET", "/health")
    require(health.get("status") == "ok", f"Healthcheck inesperado: {health}")
    require(health.get("db") == "ok", f"Banco indisponivel: {health}")

    print("[2/14] Cadastro do cliente")
    client = api.request(
        "POST",
        "/auth/register",
        body={
            "name": f"E2E Cliente {run_id}",
            "email": client_email,
            "phone": client_phone,
            "password": password,
            "role": "CLIENT",
        },
        expected=201,
    )
    client_token = token_from(client)  # type: ignore[arg-type]
    client_id = object_id(client["user"], "id")  # type: ignore[index]

    print("[3/14] Cadastro do prestador")
    provider = api.request(
        "POST",
        "/auth/register",
        body={
            "name": f"E2E Prestador {run_id}",
            "email": provider_email,
            "phone": provider_phone,
            "password": password,
            "role": "CLIENT",
        },
        expected=201,
    )
    provider_token = token_from(provider)  # type: ignore[arg-type]
    provider_id = object_id(provider["user"], "id")  # type: ignore[index]
    api.request(
        "POST",
        "/providers/become",
        token=provider_token,
        body={"serviceAreaRadiusKm": 50},
        expected=201,
    )

    print("[4/14] Login e identidade dos dois usuarios")
    client_login = api.request(
        "POST", "/auth/login", body={"identifier": client_email, "password": password}
    )
    provider_login = api.request(
        "POST", "/auth/login", body={"identifier": provider_email, "password": password}
    )
    client_token = token_from(client_login)  # type: ignore[arg-type]
    provider_token = token_from(provider_login)  # type: ignore[arg-type]
    client_me = api.request("GET", "/auth/me", token=client_token)
    provider_me = api.request("GET", "/auth/me", token=provider_token)
    require(client_me.get("id") == client_id, "Identidade do cliente incorreta")  # type: ignore[union-attr]
    require(provider_me.get("id") == provider_id, "Identidade do prestador incorreta")  # type: ignore[union-attr]

    print("[5/14] Verificacao negativa de autenticacao e papeis")
    api.request("GET", "/auth/me", expected=401)
    api.request(
        "PATCH",
        "/providers/availability",
        token=client_token,
        body={"available": True},
        expected=403,
    )
    api.request("POST", "/auth/logout", token=client_token, expected=204)
    api.request("GET", "/auth/me", token=client_token, expected=401)
    client_token = token_from(
        api.request(
            "POST",
            "/auth/login",
            body={"identifier": client_email, "password": password},
        )
    )

    cancellation_probe = api.request(
        "POST",
        "/services",
        token=client_token,
        body={
            "title": "Cancelamento E2E",
            "category": "categoria-sem-despacho",
            "originAddress": "Rua de teste 1, Imperatriz",
            "originLat": -5.5058,
            "originLng": -47.4537,
            "destAddress": "Rua de teste 2, Imperatriz",
            "destLat": -5.5100,
            "destLng": -47.4600,
        },
        expected=201,
        extra_headers={"Idempotency-Key": f"e2e-{run_id}-cancel"},
    )
    cancellation_probe_id = object_id(cancellation_probe, "id")  # type: ignore[arg-type]
    cancelled_probe = api.request(
        "POST",
        f"/services/{cancellation_probe_id}/status",
        token=client_token,
        body={"status": "CANCELLED", "reason": "Teste automatizado"},
    )
    require(cancelled_probe.get("status") == "CANCELLED", "Cancelamento nao aplicado")  # type: ignore[union-attr]
    require(float(str(cancelled_probe.get("cancellationFee", 1))) == 0, "Cancelamento inicial cobrou taxa")  # type: ignore[union-attr]

    print("[6/14] Configuracao do prestador")
    api.request(
        "POST",
        "/providers/services",
        token=provider_token,
        body={"title": "Transporte E2E", "category": "transporte", "priceHint": 25},
        expected=201,
    )
    api.request(
        "POST",
        "/providers/location",
        token=provider_token,
        body={"lat": -23.5600, "lng": -46.6540, "speedKmh": 0},
        expected=201,
    )
    api.request(
        "PATCH",
        "/providers/availability",
        token=provider_token,
        body={"available": True},
    )

    print("[7/14] Cliente cria uma solicitacao")
    service = api.request(
        "POST",
        "/services",
        token=client_token,
        body={
            "title": "Corrida E2E",
            "description": "Solicitacao criada pelo teste automatizado",
            "category": "transporte",
            "originAddress": "Av Paulista 1000, Sao Paulo",
            "originLat": -23.5614,
            "originLng": -46.6558,
            "destAddress": "Av Brasil 500, Sao Paulo",
            "destLat": -23.5970,
            "destLng": -46.6800,
            "suggestedPrice": 25.50,
        },
        expected=201,
        extra_headers={"Idempotency-Key": f"e2e-{run_id}-ride"},
    )
    service_id = object_id(service, "id")  # type: ignore[arg-type]
    repeated_service = api.request(
        "POST",
        "/services",
        token=client_token,
        body={
            "title": "Corrida E2E",
            "description": "Solicitacao criada pelo teste automatizado",
            "category": "transporte",
            "originAddress": "Av Paulista 1000, Sao Paulo",
            "originLat": -23.5614,
            "originLng": -46.6558,
            "destAddress": "Av Brasil 500, Sao Paulo",
            "destLat": -23.5970,
            "destLng": -46.6800,
            "suggestedPrice": 25.50,
        },
        expected=200,
        extra_headers={"Idempotency-Key": f"e2e-{run_id}-ride"},
    )
    require(repeated_service.get("id") == service_id, "Idempotency-Key criou corrida duplicada")  # type: ignore[union-attr]
    offers = service.get("offers", [])  # type: ignore[union-attr]
    require(isinstance(offers, list), "Solicitacao retornou ofertas invalidas")

    print("[8/14] Prestador consulta solicitacoes e ofertas")
    active = api.request("GET", "/providers/active-requests", token=provider_token)
    require(isinstance(active, list), "active-requests nao retornou lista")
    existing_offer = next(
        (item for item in offers if item.get("providerId") == provider_id), None
    )
    if existing_offer is None:
        offer = api.request(
            "POST",
            f"/services/{service_id}/offers",
            token=provider_token,
            body={"price": 23.00, "message": "Chego em 5 minutos"},
            expected=201,
        )
    else:
        offer = existing_offer
    offer_id = object_id(offer, "id")

    print("[9/14] Prestador aceita a oferta")
    accepted = api.request(
        "POST", f"/services/offers/{offer_id}/accept-provider", token=provider_token
    )
    require(accepted.get("serviceId") == service_id, "Oferta aceita para servico incorreto")  # type: ignore[union-attr]

    print("[10/14] Prestador chega na origem")
    arrived = api.request(
        "POST",
        f"/services/{service_id}/status",
        token=provider_token,
        body={"status": "ARRIVED"},
    )
    require(arrived.get("status") == "ARRIVED", f"Status inesperado: {arrived}")  # type: ignore[union-attr]

    print("[11/14] Passageiro embarca e prestador inicia")
    progress = api.request(
        "POST",
        f"/services/{service_id}/status",
        token=provider_token,
        body={"status": "IN_PROGRESS"},
    )
    require(progress.get("status") == "IN_PROGRESS", f"Status inesperado: {progress}")  # type: ignore[union-attr]

    print("[12/16] Prestador conclui o servico")
    completed = api.request(
        "POST",
        f"/services/{service_id}/status",
        token=provider_token,
        body={"status": "COMPLETED"},
    )
    require(completed.get("status") == "COMPLETED", f"Status inesperado: {completed}")  # type: ignore[union-attr]

    print("[13/16] Confirmacao de pagamento")
    api.request(
        "POST",
        f"/services/{service_id}/payment",
        token=client_token,
        body={"method": "CASH"},
        expected=403,
    )
    paid = api.request(
        "POST",
        f"/services/{service_id}/payment",
        token=provider_token,
        body={"method": "CASH"},
    )
    require(paid.get("paymentStatus") == "PAID", f"Pagamento inesperado: {paid}")  # type: ignore[union-attr]
    paid_again = api.request(
        "POST",
        f"/services/{service_id}/payment",
        token=provider_token,
        body={"method": "CASH"},
    )
    require(paid_again.get("paymentStatus") == "PAID", "Pagamento nao idempotente")  # type: ignore[union-attr]

    print("[14/16] Cliente avalia o prestador")
    review = api.request(
        "POST",
        f"/services/{service_id}/review",
        token=client_token,
        body={"rating": 5, "comment": "Excelente servico E2E"},
        expected=201,
    )
    require(review.get("rating") == 5, f"Avaliacao inesperada: {review}")  # type: ignore[union-attr]

    print("[15/16] Consulta final por cliente e prestador")
    final_client = api.request("GET", f"/services/{service_id}", token=client_token)
    final_provider = api.request("GET", f"/services/{service_id}", token=provider_token)
    require(final_client.get("status") == "COMPLETED", "Cliente nao ve servico concluido")  # type: ignore[union-attr]
    require(final_provider.get("status") == "COMPLETED", "Prestador nao ve servico concluido")  # type: ignore[union-attr]
    require(final_client.get("paymentStatus") == "PAID", "Cliente nao ve pagamento confirmado")  # type: ignore[union-attr]

    print("[16/16] Exclusao de conta")
    deletion_email = f"e2e.delete.{run_id}@test.invalid"
    deletion_password = f"Delete-{run_id}-Password!"
    deletion_account = api.request(
        "POST",
        "/auth/register",
        body={
            "name": "E2E Conta para exclusao",
            "email": deletion_email,
            "phone": f"117{int(time.time()) % 10_000_000:07d}",
            "password": deletion_password,
            "role": "CLIENT",
        },
        expected=201,
    )
    deletion_token = token_from(deletion_account)  # type: ignore[arg-type]
    api.request("DELETE", "/auth/me", token=deletion_token, expected=204)
    api.request(
        "POST",
        "/auth/login",
        body={"identifier": deletion_email, "password": deletion_password},
        expected=401,
    )

    print("[16/16] Fluxo E2E aprovado")
    print(f"  serviceId={service_id}")
    print(f"  clientId={client_id}")
    print(f"  providerId={provider_id}")
    print("  dados de teste foram mantidos no banco para auditoria")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except E2EFailure as exc:
        print(f"E2E FALHOU: {exc}", file=sys.stderr)
        raise SystemExit(1)
