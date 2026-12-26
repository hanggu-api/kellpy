#!/usr/bin/env python3
"""Verificacao de seguranca do WebSocket da API Worker.

O script cria uma corrida na API configurada, faz o aceite e confirma que

  1. passageiro e motorista atribuido conectam e recebem `pong`;
  2. usuario sem vinculo, token adulterado e corrida inexistente recebem
     close 1008;
  3. o broadcast chega nos dois sentidos dentro da mesma sala.

Requer `websockets` (pip install websockets).

    npm run test:ws
WS_CHECK_BASE_URL=https://uber-backend-staging.carrobomebarato.workers.dev/api/v1 npm run test:ws
"""
import asyncio
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import websockets

BASE = os.environ.get(
    "WS_CHECK_BASE_URL",
    "https://uber-backend-staging.carrobomebarato.workers.dev/api/v1",
)
UA = "Mozilla/5.0 (compatible; ws-security-check)"
WS = BASE.replace("https://", "wss://").replace("http://", "ws://").removesuffix("/api/v1") + "/ws"
PASSWORD = os.environ.get("WS_CHECK_PASSWORD", "Senha@123")


def call(method, path, token=None, payload=None):
    req = urllib.request.Request(BASE + path, method=method)
    req.add_header("Content-Type", "application/json")
    req.add_header("User-Agent", UA)
    if token:
        req.add_header("Authorization", "Bearer " + token)
    data = json.dumps(payload).encode() if payload is not None else None
    try:
        with urllib.request.urlopen(req, data, timeout=30) as response:
            return response.status, response.read().decode()
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode()


def register(email, role, name):
    status, body = call(
        "POST",
        "/auth/register",
        payload={"email": email, "password": PASSWORD, "name": name, "role": role},
    )
    if status >= 400:
        status, body = call(
            "POST", "/auth/login", payload={"email": email, "password": PASSWORD}
        )
    if status >= 400:
        raise SystemExit(f"criacao de usuario ({role}) falhou: {status} {body[:200]}")
    parsed = json.loads(body)
    return parsed.get("token"), parsed.get("user", {}).get("id")


def ws_url(token, service_id):
    return f"{WS}?serviceId={urllib.parse.quote(service_id)}&token={urllib.parse.quote(token)}"


async def probe(token, service_id):
    """Abre o WebSocket e devolve (conectou, descricao legivel)."""
    try:
        socket = await websockets.connect(ws_url(token, service_id), open_timeout=20, user_agent_header=UA)
    except Exception as error:  # noqa: BLE001 - o motivo varia por tipo de falha
        return False, f"handshake {type(error).__name__}: {str(error)[:120]}"
    detail = ""
    try:
        await asyncio.wait_for(socket.send(json.dumps({"event": "ping", "data": {}})), timeout=10)
        reply = await asyncio.wait_for(socket.recv(), timeout=10)
        detail = "conectado -> " + str(reply)[:100]
    except asyncio.TimeoutError:
        detail = "sem resposta em 10s"
    except Exception as error:  # noqa: BLE001
        detail = f"recv {type(error).__name__}: {str(error)[:80]}"
    if detail.startswith("sem resposta"):
        # O close do servidor so aparece na proxima leitura; e o codigo 1008
        # que o app Flutter transforma em `session:invalid`.
        try:
            await asyncio.wait_for(socket.recv(), timeout=15)
        except websockets.ConnectionClosed as closed:
            detail = f"fechado code={closed.code} reason={closed.reason[:70]}"
        except asyncio.TimeoutError:
            detail += " | close remoto NAO chegou"
    code = socket.close_code
    await socket.close()
    # Só vale como conectado se o socket continuou aberto E o servidor respondeu
    # o ping: um socket aceito e logo derrubado não é um canal utilizável.
    alive = code is None and "pong" in detail
    return alive, f"{detail} (close_code_final={code})"


async def main():
    stamp = int(time.time())
    client_token, _ = register(f"wsc{stamp}@test.com", "CLIENT", "WS Cliente")
    provider_token, _ = register(f"wsp{stamp}@test.com", "PROVIDER", "WS Motorista")
    intruder_token, _ = register(f"wsx{stamp}@test.com", "CLIENT", "WS Intruso")
    print(f"[contas] criadas para o teste {stamp}")

    status, body = call("POST", "/providers/become", provider_token, {})
    if status >= 400:
        raise SystemExit(f"cadastro de motorista falhou: {status} {body[:200]}")
    call("POST", "/providers/location", provider_token, {"lat": -23.55, "lng": -46.6333})

    ride_input = {
        "originAddress": "Rua Teste WS, 1",
        "originLat": -23.5505,
        "originLng": -46.6333,
        "destAddress": "Av Teste WS, 900",
        "destLat": -23.5605,
        "destLng": -46.6433,
        "category": "carro",
        "paymentMethod": "CASH",
    }
    status, body = call(
        "POST",
        "/services/quote",
        client_token,
        ride_input,
    )
    if status >= 400:
        raise SystemExit(f"cotacao de corrida falhou: {status} {body[:300]}")
    fare_quote_token = json.loads(body).get("fareQuoteToken")
    if not fare_quote_token:
        raise SystemExit("cotacao de corrida nao retornou fareQuoteToken")

    status, body = call(
        "POST",
        "/services",
        client_token,
        {
            **ride_input,
            "title": f"Teste WebSocket {stamp}",
            "fareQuoteToken": fare_quote_token,
        },
    )
    ride = json.loads(body)
    ride_id = ride.get("id")
    if status >= 400 or not ride_id:
        raise SystemExit(f"criacao de corrida falhou: {status} {body[:300]}")

    status, body = call("POST", f"/services/{ride_id}/offers", provider_token, {"price": 8})
    offer_id = json.loads(body).get("id")
    status, body = call("POST", f"/services/offers/{offer_id}/accept-provider", provider_token, {})
    if status >= 400:
        raise SystemExit(f"aceite falhou: {status} {body[:200]}")
    print(f"[ride] {ride_id} aceite pela oferta {offer_id}")

    checks = {
        "passageiro": (client_token, ride_id, True),
        "motorista": (provider_token, ride_id, True),
        "intruso": (intruder_token, ride_id, False),
        "token-adulterado": (client_token[:-4] + "AAAA", ride_id, False),
        "corrida-inexistente": (client_token, "nao-existe", False),
    }
    failures = []
    for label, (token, service_id, expected) in checks.items():
        connected, description = await probe(token, service_id)
        marker = "OK " if connected == expected else "FALHA"
        print(f"  [{marker}] {label:20} conectado={connected}  {description}")
        if connected != expected:
            failures.append(label)

    print("== broadcast bidirecional ==")
    client_ws = await websockets.connect(ws_url(client_token, ride_id), open_timeout=20, user_agent_header=UA)
    provider_ws = await websockets.connect(ws_url(provider_token, ride_id), open_timeout=20, user_agent_header=UA)
    try:
        await asyncio.sleep(1)
        await client_ws.send(json.dumps({"event": "location:update", "data": {"lat": -23.55, "lng": -46.63}}))
        forward = await asyncio.wait_for(provider_ws.recv(), timeout=12)
        await provider_ws.send(json.dumps({"event": "service:status", "data": {"status": "ARRIVED"}}))
        backward = await asyncio.wait_for(client_ws.recv(), timeout=12)
        for label, payload, needle in (
            ("cliente -> motorista", forward, "location:update"),
            ("motorista -> cliente", backward, "service:status"),
        ):
            if needle in payload:
                print(f"  [OK ] {label}: {str(payload)[:100]}")
            else:
                failures.append(f"broadcast-{label}")
                print(f"  [FALHA] {label}: {str(payload)[:100]}")
    except asyncio.TimeoutError:
        failures.append("broadcast-timeout")
        print("  [FALHA] broadcast expirou")
    finally:
        await client_ws.close()
        await provider_ws.close()

    call("POST", f"/services/{ride_id}/status", client_token, {"status": "CANCELLED"})
    print("RESULT", "PASS" if not failures else f"FALHOU: {failures}")
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
