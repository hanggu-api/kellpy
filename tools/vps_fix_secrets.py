#!/usr/bin/env python3
"""Copia o secret Firebase para o container com permissões corretas."""
import paramiko
import os
import sys
import base64

IP = "104.251.211.12"
USER = "root"
PASS = "Monica100@irisMAR100@"
SECRET_HOST = "/opt/uber-irismar-backend/deploy/vps/secrets/firebase-service-account.json"
SECRET_CONTAINER = "/app/secrets/firebase-service-account.json"

def ssh_exec(client, cmd, timeout=10):
    stdin, stdout, stderr = client.exec_command(cmd, timeout=timeout)
    out = stdout.read().decode().strip()
    err = stderr.read().decode().strip()
    return out, err

def main():
    print("Conectando à VPS...", flush=True)
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(IP, username=USER, password=PASS,
                   timeout=15, allow_agent=False, look_for_keys=False,
                   auth_timeout=10)
    
    # 1. Verificar se o arquivo existe na VPS
    print("\n1. Verificando arquivo secret na VPS...", flush=True)
    sftp = client.open_sftp()
    try:
        sftp.stat(SECRET_HOST)
        print(f"   OK: {SECRET_HOST} existe", flush=True)
    except FileNotFoundError:
        print(f"   ERRO: {SECRET_HOST} nao encontrado", flush=True)
        return 1
    finally:
        sftp.close()
    
    # 2. Criar diretório /app/secrets no container
    print("\n2. Criando /app/secrets no container...", flush=True)
    out, err = ssh_exec(client, "docker exec --user root uber-irismar-backend-api-1 mkdir -p /app/secrets")
    if err:
        print(f"   Erro: {err}", flush=True)
    else:
        print(f"   OK: diretorio criado", flush=True)
    
    # 3. Copiar arquivo para o container usando docker cp via stdin
    print("\n3. Copiando arquivo para o container...", flush=True)
    # Usar docker cp com caminho absoluto
    copy_cmd = f"docker cp {SECRET_HOST} uber-irismar-backend-api-1:/app/secrets/"
    out, err = ssh_exec(client, copy_cmd)
    if err:
        print(f"   docker cp erro: {err}", flush=True)
        # Alternativa: copiar via cat e redirect
        print("   Tentando alternativa com cat...", flush=True)
        with open(SECRET_HOST, 'rb') as f:
            content = f.read()
        # Usar base64 para transferir
        import base64
        b64 = base64.b64encode(content).decode()
        write_cmd = f"docker exec --user root uber-irismar-backend-api-1 sh -c 'echo {b64} | base64 -d > {SECRET_CONTAINER}'"
        out, err = ssh_exec(client, write_cmd)
        if err:
            print(f"  Erro: {err}", flush=True)
            return 1
    else:
        print(f"   OK: arquivo copiado", flush=True)
    
    # 4. Ajustar permissões
    print("\n4. Ajustando permissoes...", flush=True)
    out, err = ssh_exec(client, 
        f"docker exec --user root uber-irismar-backend-api-1 chown node:node {SECRET_CONTAINER}")
    if err:
        print(f"   chown erro: {err}", flush=True)
    else:
        print(f"   OK: owner ajustado", flush=True)
    
    out, err = ssh_exec(client, 
        f"docker exec --user root uber-irismar-backend-api-1 chmod 640 {SECRET_CONTAINER}")
    if err:
        print(f"   chmod erro: {err}", flush=True)
    else:
        print(f"   OK: permissoes ajustadas", flush=True)
    
    # 5. Verificar
    print("\n5. Verificando arquivo no container...", flush=True)
    out, err = ssh_exec(client, 
        f"docker exec uber-irismar-backend-api-1 sh -c 'ls -la {os.path.dirname(SECRET_CONTAINER)}'")
    print(f"   Lista: {out or err}", flush=True)
    
    # Verificar conteúdo com node (já disponível na imagem)
    print("\n6. Verificando conteúdo com Node.js...", flush=True)
    check_js = f"docker exec uber-irismar-backend-api-1 node -e \"const fs=require('fs'); const d=JSON.parse(fs.readFileSync('{SECRET_CONTAINER}','utf8')); console.log('OK: project_id='+d.project_id)\""
    out, err = ssh_exec(client, check_js)
    print(f"   Resultado: {out or err}", flush=True)
    
    client.close()
    print("\n=== OPERACAO CONCLUIDA ===", flush=True)
    return 0

if __name__ == "__main__":
    sys.exit(main())
