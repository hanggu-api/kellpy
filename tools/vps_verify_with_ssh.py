#!/usr/bin/env python3
"""Verifica logs completos do container em busca de inicialização do Firebase."""
import paramiko
import sys

IP = "104.251.211.12"
USER = "root"
PASS = "Monica100@irisMAR100@"

def main():
    print("=" * 60, flush=True)
    print("VERIFICACAO COMPLETA DA VPS - FIREBASE/PUSH", flush=True)
    print("=" * 60, flush=True)
    
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    
    print("\n[0] Conectando à VPS...", flush=True)
    try:
        client.connect(IP, username=USER, password=PASS,
                       timeout=15, allow_agent=False, look_for_keys=False,
                       auth_timeout=10)
        print("    OK: SSH conectado", flush=True)
    except Exception as e:
        print(f"    ERRO: {e}", flush=True)
        return 1
    
    # 1. Verificar container
    print("\n[1] Verificando container API...", flush=True)
    sftp = client.open_sftp()
    try:
        sftp.stat("/opt/uber-irismar-backend/deploy/vps/secrets/firebase-service-account.json")
        print("    OK: arquivo secret existe na VPS", flush=True)
    except:
        print("    WARN: arquivo secret nao encontrado", flush=True)
    finally:
        sftp.close()
    
    stdin, stdout, stderr = client.exec_command(
        "docker ps --filter name=api --format '{{.Names}} {{.Status}} {{.Ports}}'"
    )
    info = stdout.read().decode().strip()
    print(f"    Info: {info}", flush=True)
    
    # 2. Verificar variável de ambiente
    print("\n[2] Verificando variável de ambiente no container...", flush=True)
    stdin, stdout, stderr = client.exec_command(
        "docker exec uber-irismar-backend-api-1 env 2>/dev/null | grep -i firebase"
    )
    env_out = stdout.read().decode().strip()
    if env_out:
        print(f"    OK: {env_out}", flush=True)
    else:
        print("    INFO: variavel não encontrada", flush=True)
    
    # 3. Verificar arquivo secret no container
    print("\n[3] Verificando arquivo secret no container...", flush=True)
    stdin, stdout, stderr = client.exec_command(
        "docker exec uber-irismar-backend-api-1 sh -c 'ls -la /app/secrets/firebase-service-account.json 2>/dev/null || echo NAO_EXISTE'"
    )
    ls_out = stdout.read().decode().strip()
    print(f"    Info: {ls_out}", flush=True)
    
    # 4. Verificar se o arquivo é lido via Node.js
    print("\n[4] Verificando se o arquivo é lido pelo Node.js...", flush=True)
    stdin, stdout, stderr = client.exec_command(
        "docker exec uber-irismar-backend-api-1 node -e "
        "\"const fs=require('fs'); const d=JSON.parse(fs.readFileSync('/app/secrets/firebase-service-account.json','utf8')); "
        "console.log('OK: project_id='+d.project_id); console.log('OK: type='+d.type); console.log('OK: client_email='+d.client_email)\""
    )
    node_out = stdout.read().decode().strip()
    node_err = stderr.read().decode().strip()
    if node_out:
        for line in node_out.split('\n'):
            print(f"    {line}", flush=True)
    if node_err:
        print(f"    ERRO: {node_err}", flush=True)
    
    # 5. Verificar todos os logs do container
    print("\n[5] Verificando logs completos do container (últimos 300)...", flush=True)
    stdin, stdout, stderr = client.exec_command(
        "docker logs --tail=300 uber-irismar-backend-api-1 2>&1"
    )
    logs = stdout.read().decode().strip()
    
    # Filtrar por palavras-chave de Firebase
    keywords = ['firebase', 'push', 'Push', 'token', 'Token', 'limpeza', 
                'InvalidToken', 'online', 'desabilitado', 'admin', 'Admin',
                'credential', 'service_account', 'init', 'Init']
    
    print("\n    Logs relacionados a Firebase/Push:", flush=True)
    found = False
    for line in logs.split('\n'):
        line_lower = line.lower()
        if any(kw.lower() in line_lower for kw in keywords):
            print(f"    {line}", flush=True)
            found = True
    if not found:
        print("      (nenhum log encontrado com essas palavras-chave)", flush=True)
    
    # 6. Verificar se há logs de sucesso/falha de push
    print("\n[6] Verificando logs de push específicos...", flush=True)
    stdin, stdout, stderr = client.exec_command(
        "docker logs uber-irismar-backend-api-1 2>&1 | grep -E '(Push FCM enviado|Push NAO enviado|firebase-admin|admin.initializeApp|Credential|serviceAccount)' || echo 'NENHUM_LOG'"
    )
    push_logs = stdout.read().decode().strip()
    print(f"    {push_logs if push_logs else 'Sem logs de push'}", flush=True)
    
    # 7. Status final
    print("\n[7] Status final:", flush=True)
    
    # Verificar se existe adminReady no código compilado
    stdin, stdout, stderr = client.exec_command(
        "docker logs uber-irismar-backend-api-1 2>&1 | head -50"
    )
    startup_logs = stdout.read().decode().strip()
    for line in startup_logs.split('\n')[:20]:
        if line.strip():
            print(f"    {line}", flush=True)
    
    client.close()
    print("\n" + "=" * 60, flush=True)
    print("VERIFICACAO CONCLUIDA", flush=True)
    print("=" * 60, flush=True)
    return 0

if __name__ == "__main__":
    sys.exit(main())
