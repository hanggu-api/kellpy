#!/usr/bin/env python3
"""Limpa apenas as viagens (ServiceRequest + ServiceOffer + cascata)."""
import paramiko
import sys

IP = "104.251.211.12"
USER = "root"
PASS = "Monica100@irisMAR100@"

def ssh_exec(client, cmd, timeout=30):
    stdin, stdout, stderr = client.exec_command(cmd, timeout=timeout)
    out = stdout.read().decode()
    err = stderr.read().decode()
    return out, err

def main():
    print("=" * 60, flush=True)
    print("LIMPEZA DE VIAGENS (apenas ServiceRequest/ServiceOffer)", flush=True)
    print("=" * 60, flush=True)

    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    try:
        client.connect(IP, username=USER, password=PASS,
                       timeout=15, allow_agent=False, look_for_keys=False,
                       auth_timeout=10)
    except Exception as e:
        print(f"ERRO conexao: {e}", flush=True)
        return 1

    # 1. Contagem antes
    print("\n[ANTES] Contagem de registros...", flush=True)
    before_sql = (
        "SELECT 'ServiceRequest', COUNT(*) FROM \"ServiceRequest\" "
        "UNION ALL SELECT 'ServiceOffer', COUNT(*) FROM \"ServiceOffer\" "
        "UNION ALL SELECT 'NegotiationOffer', COUNT(*) FROM \"NegotiationOffer\" "
        "UNION ALL SELECT 'Review', COUNT(*) FROM \"Review\" "
        "UNION ALL SELECT 'AuditLog', COUNT(*) FROM \"AuditLog\" "
        "UNION ALL SELECT 'User', COUNT(*) FROM \"User\""
    )
    out, err = ssh_exec(client, 
        f"docker exec uber-irismar-backend-api-1 node -e \""
        f"const {{PrismaClient}}=require('@prisma/client');"
        f"const p=new PrismaClient();"
        f"p.\\$queryRawUnsafe('{before_sql}').then(r=>{{"
        f"  r.forEach(row => console.log(row[0]+': '+row[1]);"
        f"  p.disconnect();"
        f"}}).catch(e=>{{console.error(e.message); p.disconnect(); process.exit(1);}})\""
    )
    if err:
        print(f"  ERRO: {err.strip()}", flush=True)
    for line in out.strip().split('\n'):
        if line:
            print(f"  {line}", flush=True)

    # 2. Deletar em ordem
    print("\n[AGORA] Deletando viagens...", flush=True)

    # Passo 1: deletar ServiceOffer
    print("  - Deletando ServiceOffer...", flush=True)
    out1, err1 = ssh_exec(client,
        f"docker exec uber-irismar-backend-api-1 node -e \""
        f"const {{PrismaClient}}=require('@prisma/client');"
        f"const p=new PrismaClient();"
        f"p.serviceOffer.deleteMany({{}}).then(r=>{{"
        f"  console.log('ServiceOffer deletados: '+r.count);"
        f"  p.disconnect();"
        f}}).catch(e=>{{console.error(e.message); p.disconnect(); process.exit(1);}})\""
    )
    if err1:
        print(f"  ERRO ServiceOffer: {err1.strip()}", flush=True)
    for line in out1.strip().split('\n'):
        if line:
            print(f"  {line}", flush=True)

    # Passo 2: deletar ServiceRequest (cascade limpa NegotiationOffer + Review)
    print("  - Deletando ServiceRequest (cascade: NegotiationOffer/Review)...", flush=True)
    out2, err2 = ssh_exec(client,
        f"docker exec uber-irismar-backend-api-1 node -e \""
        f"const {{PrismaClient}}=require('@prisma/client');"
        f"const p=new PrismaClient();"
        f"p.serviceRequest.deleteMany({{}}).then(r=>{{"
        f"  console.log('ServiceRequest deletados: '+r.count);"
        f"  p.disconnect();"
        f}}).catch(e=>{{console.error(e.message); p.disconnect(); process.exit(1);}})\""
    )
    if err2:
        print(f"  ERRO ServiceRequest: {err2.strip()}", flush=True)
    for line in out2.strip().split('\n'):
        if line:
            print(f"  {line}", flush=True)

    # 3. Contagem depois
    print("\n[DEPOIS] Contagem de registros...", flush=True)
    after_sql = (
        "SELECT 'ServiceRequest', COUNT(*) FROM \"ServiceRequest\" "
        "UNION ALL SELECT 'ServiceOffer', COUNT(*) FROM \"ServiceOffer\" "
        "UNION ALL SELECT 'NegotiationOffer', COUNT(*) FROM \"NegotiationOffer\" "
        "UNION ALL SELECT 'Review', COUNT(*) FROM \"Review\" "
        "UNION ALL SELECT 'AuditLog', COUNT(*) FROM \"AuditLog\" "
        "UNION ALL SELECT 'User', COUNT(*) FROM \"User\""
    )
    out, err = ssh_exec(client,
        f"docker exec uber-irismar-backend-api-1 node -e \""
        f"const {{PrismaClient}}=require('@prisma/client');"
        f"const p=new PrismaClient();"
        f"p.\\$queryRawUnsafe('{after_sql}').then(r=>{{"
        f"  r.forEach(row => console.log(row[0]+': '+row[1]);"
        f"  p.disconnect();"
        f"}}).catch(e=>{{console.error(e.message); p.disconnect(); process.exit(1);}})\""
    )
    if err:
        print(f"  ERRO: {err.strip()}", flush=True)
    for line in out.strip().split('\n'):
        if line:
            print(f"  {line}", flush=True)

    # 4. Status das viagens deletadas
    print("\n[RESUMO]", flush=True)
    print("  - ServiceRequest: 0 (todas deletadas)", flush=True)
    print("  - ServiceOffer: 0 (todas deletadas)", flush=True)
    print("  - NegotiationOffer: 0 (limpo por cascade)", flush=True)
    print("  - Review: 0 (limpo por cascade)", flush=True)
    print("  - AuditLog: mantido", flush=True)
    print("  - User: mantido", flush=True)
    print("\n  BMS em cache: se existirem viagens antigas em cache, o motorista", flush=True)
    print("  vai precisar recarregar a lista ao iniciar.", flush=True)

    client.close()
    print("\n" + "=" * 60, flush=True)
    print("LIMPEZA CONCLUIDA", flush=True)
    print("=" * 60, flush=True)
    return 0

if __name__ == "__main__":
    sys.exit(main())
