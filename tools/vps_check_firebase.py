#!/usr/bin/env python3
"""Verifica se o Firebase foi inicializado com sucesso na VPS."""
import paramiko

IP = "104.251.211.12"
USER = "root"
PASS = "Monica100@irisMAR100@"

def ssh_exec(cmd, timeout=10):
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(IP, username=USER, password=PASS,
                   timeout=timeout, allow_agent=False, look_for_keys=False,
                   auth_timeout=timeout)
    stdin, stdout, stderr = client.exec_command(cmd, timeout=timeout)
    out = stdout.read().decode().strip()
    err = stderr.read().decode().strip()
    client.close()
    return out, err

# Verificar os últimos logs buscando por mensagens de Firebase
print("Buscando logs de Firebase/Push nos últimos 200 registros...", flush=True)
out, err = ssh_exec(
    "docker logs --tail=200 uber-irismar-backend-api-1 2>&1 | "
    "grep -iE 'firebase|push|Push|token|limpeza|InvalidToken|online|desabilitado| administ|initAdmin|credential' || echo 'NENHUM_LOG_ENCONTRADO'"
)
print(f"\nResultado:", flush=True)
for line in out.split('\n')[:30]:
    print(f"  {line}", flush=True)

if "NENHUM_LOG_ENCONTRADO" in out:
    print("\n--- Nenhum log de Firebase encontrado ---", flush=True)
    print("Isso pode significar:", flush=True)
    print("1. Firebase ainda não foi inicializado (primeiro acesso)", flush=True)
    print("2. Sem collects de push sendo acionados", flush=True)
    print("3. O código está rodando mas sem triggers de push", flush=True)
elif "desabilitado" in out.lower() or "sem credencial" in out.lower():
    print("\n--- ERRO: Firebase desabilitado ---", flush=True)
else:
    print("\n--- Firebase parece estar configurado ---", flush=True)

print("\n=== VERIFICACAO CONCLUIDA ===", flush=True)
