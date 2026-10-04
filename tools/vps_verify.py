#!/usr/bin/env python3
"""Verifica se Firebase está configurado corretamente na VPS."""
import paramiko
import sys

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

print("Verificando container API...", flush=True)
out, err = ssh_exec("docker ps --filter name=api --format '{{.Names}} {{.Status}}'")
print(f"Container: {out or err}", flush=True)

print("\nVerificando secrets em /app/secrets/...", flush=True)
out, err = ssh_exec("docker exec uber-irismar-backend-api-1 ls -la /app/secrets/")
print(f"Secrets: {out or err}", flush=True)

print("\nVerificando variavel de ambiente...", flush=True)
out, err = ssh_exec("docker exec uber-irismar-backend-api-1 env | grep FIREBASE")
print(f"ENV: {out or err}", flush=True)

print("\nVerificando se o JSON eh lido (via Python)...", flush=True)
check_script = "python3 -c 'import json; d=json.load(open(\"/app/secrets/firebase-service-account.json\")); print(\"OK: project_id=\" + str(d.get(\"project_id\",\"?\")))'"
out, err = ssh_exec(f"docker exec uber-irismar-backend-api-1 {check_script}")
print(f"Verificacao: {out or err}", flush=True)

print("\nVerificando logs recentes (ultimas 10 linhas)...", flush=True)
out, err = ssh_exec("docker logs --tail=10 uber-irismar-backend-api-1 2>&1")
for line in out.split('\n')[-10:]:
    print(f"  {line}", flush=True)

print("\n=== VERIFICACAO CONCLUIDA ===", flush=True)

