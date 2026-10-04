#!/usr/bin/env python3
"""Teste de fluxo da corrida contra o Worker (backend único do app Flutter).

Cobre as garantias que o app depende e que o unitário não prova ponta a ponta:

  * o passageiro não consegue auto-avançar a corrida (só cancela);
  * motorista não designado não altera estado;
  * `ARRIVED` exige GPS dentro do raio de 80 m;
  * `IN_PROGRESS` exige o PIN de 4 dígitos, e o PIN não vaza para o motorista;
  * a taxa de espera só cobra o excedente da franquia de 2 min;
  * `COMPLETED` encerra a corrida e o estado terminal é imutável.

Requer `requests` (pip install requests).

    npm run test:flow:staging
"""
import os
import sys
import time

import requests

BASE = os.environ.get(
    "RIDE_FLOW_BASE",
    "https://uber-backend-staging.carrobomebarato.workers.dev/api/v1",
).rstrip("/")
UA = "Mozilla/5.0 (compatible; flow-check)"
PASSWORD = os.environ.get("RIDE_FLOW_PASSWORD", "Senha@123")
ORIGIN = (-23.5505, -46.6333)
ARRIVAL_RADIUS_KM = 0.08


def call(method, path, token=None, payload=None):
    response = requests.request(
        method,
        BASE + path,
        json=payload,
        headers={"User-Agent": UA, **({"Authorization": "Bearer " + token} if token else {})},
        timeout=30,
    )
    try:
        return response.status_code, response.json()
    except ValueError:
        return response.status_code, {}


def register(email, name):
    status, body = call("POST", "/auth/register", payload={"email": email, "password": PASSWORD, "name": name})
    if status >= 400:
        status, body = call("POST", "/auth/login", payload={"email": email, "password": PASSWORD})
    if status >= 400:
        raise SystemExit(f"cadastro falhou: {status} {body}")
    return body["token"], body["user"]["id"]


def new_ride(stamp, tag, provider_lat_lng=ORIGIN):
    client_token, _ = register(f"fc{tag}{stamp}@test.com", f"Cliente {tag}")
    provider_token, _ = register(f"fp{tag}{stamp}@test.com", f"Motorista {tag}")
    call("POST", "/providers/become", provider_token, {})
    call("POST", "/providers/location", provider_token, {"lat": provider_lat_lng[0], "lng": provider_lat_lng[1]})
    status, ride = call("POST", "/services", client_token, {
        "title": f"Corrida de teste {tag}",
        "originAddress": "Origem", "originLat": ORIGIN[0], "originLng": ORIGIN[1],
        "destAddress": "Destino", "destLat": -23.5605, "destLng": -46.6433,
        "category": "carro", "paymentMethod": "CASH"})
    if status >= 400 or "id" not in ride:
        raise SystemExit(f"criacao de corrida falhou: {status} {ride}")
    ride_id = ride["id"]
    status, offer = call("POST", f"/services/{ride_id}/offers", provider_token, {"price": 8})
    call("POST", f"/services/offers/{offer['id']}/accept-provider", provider_token, {})
    return client_token, provider_token, ride_id, ride


def main():
    stamp = int(time.time())
    client_token, provider_token, ride_id, created = new_ride(stamp, "a")
    print("corrida", ride_id)

    failures = []

    def check(label, got, want):
        if got == want:
            print(f"  [OK ] {label}")
        else:
            failures.append(label)
            print(f"  [FALHA] {label}: esperado {want}, veio {got}")

    print(f"alvo: {BASE}")

    def set_status(token, status, **extra):
        return call("POST", f"/services/{ride_id}/status", token, {"status": status, **extra})

    def current_status():
        return call("GET", f"/services/{ride_id}", client_token)[1].get("status")

    # 1. Passageiro não pode auto-avançar a corrida.
    code, _ = set_status(client_token, "IN_PROGRESS", pin="0000")
    check("passageiro nao pode iniciar a viagem", code, 403)

    # 2. Motorista nao designado nao altera estado.
    other_token, _ = register(f"fx{stamp}@test.com", "Motorista Intruso")
    call("POST", "/providers/become", other_token, {})
    code, _ = set_status(other_token, "ARRIVED")
    check("motorista nao designado nao muda estado", code, 403)
    check("estado segue ACCEPTED apos intrusao", current_status(), "ACCEPTED")

    # 3. Chegada exige GPS dentro do raio de 80 m.
    far = (ORIGIN[0] + 0.05, ORIGIN[1])
    call("POST", "/providers/location", provider_token, {"lat": far[0], "lng": far[1]})
    code, body = set_status(provider_token, "ARRIVED")
    check("chegada bloqueada fora do raio", code, 409)
    check("erro de distancia e explicito", "distante" in str(body.get("error", "")).lower(), True)

    # 4. Motorista pode registrar que passou do ponto e voltar ao embarque.
    code, _ = set_status(provider_token, "MISSED_PICKUP")
    check("motorista registra MISSED_PICKUP", code, 200)
    check("estado apos passar do ponto", current_status(), "MISSED_PICKUP")
    code, _ = set_status(provider_token, "ACCEPTED")
    check("motorista retorna ao estado ACCEPTED", code, 200)
    check("estado apos retorno", current_status(), "ACCEPTED")

    # 5. Chegada valida com o motorista no ponto de embarque.
    call("POST", "/providers/location", provider_token, {"lat": ORIGIN[0], "lng": ORIGIN[1]})
    code, _ = set_status(provider_token, "ARRIVED")
    check("chegada aceita dentro do raio", code, 200)
    check("estado apos chegada", current_status(), "ARRIVED")

    # 6. IN_PROGRESS exige PIN correto e nunca e automatico.
    code, _ = set_status(provider_token, "IN_PROGRESS")
    check("inicio sem PIN recusado", code, 400)
    code, _ = set_status(provider_token, "IN_PROGRESS", pin="9999")
    check("PIN incorreto recusado", code, 400)
    check("corrida nao iniciou com PIN errado", current_status(), "ARRIVED")

    # 7. O PIN nao vaza para o motorista em ofertas nem na listagem.
    code, offers = call("GET", f"/services/{ride_id}", provider_token)
    check("motorista nao ve startPin no detalhe", "startPin" in offers, False)
    code, listing = call("GET", "/services", provider_token)
    check("motorista nao ve startPin na listagem", "startPin" in str(listing), False)

    # 8. O passageiro recebe o proprio PIN e inicia a viagem.
    code, detail = call("GET", f"/services/{ride_id}", client_token)
    pin = detail.get("startPin")
    if not pin:
        failures.append("cliente recebe startPin")
        print("  [FALHA] cliente recebe startPin: ausente na resposta")
    else:
        print("  [OK ] cliente recebe startPin")
    code, _ = set_status(provider_token, "IN_PROGRESS", pin=pin)
    check("inicio de viagem com PIN correto", code, 200)
    check("estado em andamento", current_status(), "IN_PROGRESS")

    # 9. Espera: ate a franquia de 2 min nao gera taxa.
    detail = call("GET", f"/services/{ride_id}", client_token)[1]
    check("espera dentro da franquia nao e cobrada", float(detail.get("waitingFee") or 0) > 0, False)

    # 10. Conclusao encerra a corrida e o estado terminal nao volta a rodar.
    # A recusa pode vir da politica de ator (403) ou da maquina de estados (409);
    # o que importa e que o estado terminal permanece imutavel.
    code, _ = set_status(provider_token, "COMPLETED")
    check("conclusao da corrida", code, 200)
    check("estado final", current_status(), "COMPLETED")
    code, _ = set_status(provider_token, "IN_PROGRESS", pin=pin)
    check("estado terminal nao reinicia a viagem", code in (403, 409), True)
    check("corrida continua COMPLETED", current_status(), "COMPLETED")

    # 11. Espera de verdade: taxa deve crescer alem da franquia.
    late_client, late_provider, late_id, _ = new_ride(stamp, "b")
    call("POST", "/providers/location", late_provider, {"lat": ORIGIN[0], "lng": ORIGIN[1]})
    call("POST", f"/services/{late_id}/status", late_provider, {"status": "ARRIVED"})
    time.sleep(125)
    detail = call("GET", f"/services/{late_id}", late_client)[1]
    check("espera acima da franquia e cobrada", float(detail.get("waitingFee") or 0) > 0, True)
    call("POST", f"/services/{late_id}/cancel", late_client, {})

    print()
    if failures:
        print(f"FALHOU: {len(failures)} verificacao(oes) — " + ", ".join(failures))
        return 1
    print("Todas as verificacoes do fluxo passaram.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except Exception as exc:  # noqa: BLE001 - relatorio de falha do roteiro
        print(f"erro inesperado no roteiro: {exc}")
        sys.exit(2)
