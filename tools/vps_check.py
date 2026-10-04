#!/usr/bin/env python3
"""Verifica estado da VPS: se secret existe, .env, git hash."""
import paramiko
import sys
import time

IP = "104.251.211.12"
USER = "root"
PASS = "Monica100@irisMAR100@"  # apenas para auth; nunca impresso

print("Tentando conexao SSH...", flush=True)
t0 = time.time()
try:
    p = paramiko.SSHClient()
    p.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    p.connect(IP, username=USER, password=PASS,
              timeout=15, allow_agent=False, look_for_keys=False,
              auth_timeout=10)
    elapsed = time.time() - t0
    print(f"SSH_CONECTADO em {elapsed:.1f}s", flush=True)

    sftp = p.open_sftp()
    try:
        sftp.stat("/opt/uber-irismar-backend/deploy/vps/secrets/firebase-service-account.json")
        print("SECRET_EXISTS", flush=True)
    except FileNotFoundError:
        print("SECRET_NOT_FOUND", flush=True)
    except Exception as e:
        print(f"SECRET_CHECK_ERR:{e}", flush=True)
    finally:
        sftp.close()

    stdin, stdout, stderr = p.exec_command(
        "cat /opt/uber-irismar-backend/deploy/vps/.env 2>/dev/null | grep -E 'FIREBASE' || echo NO_FIREBASE_LINE")
    env_out = stdout.read().decode().strip()
    print(f"ENV_LINE:{env_out}", flush=True)

    stdin, stdout, stderr = p.exec_command(
        "cd /opt/uber-irismar-backend && git rev-parse --short HEAD 2>/dev/null || echo NO_GIT")
    git_out = stdout.read().decode().strip()
    print(f"VPS_GIT:{git_out}", flush=True)

    p.close()
    print("SSH_FINALIZADO_OK", flush=True)
except Exception as e:
    print(f"SSH_ERROR:{type(e).__name__}:{e}", flush=True)
    sys.exit(1)
