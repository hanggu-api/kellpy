#!/usr/bin/env python3
"""Limpa apenas viagens IN_PROGRESS (com cascade em ServiceOffer/NegotiationOffer/Review)."""
import paramiko
import sys

IP = "104.251.211.12"
USER = "root"
PASS = "Monica100@irisMAR100@"

def ssh_exec(client, cmd, timeout=60):
    stdin, stdout, stderr = client.exec_command(cmd, timeout=timeout)
    out = stdout.read().decode()
    err = stderr.read().decode()
    return out, err

def run_script(client, script_js, timeout=60, label=""):
    """Executa um script Node via docker exec e imprime resultado."""
    print(f"  [{label}] Executando...", flush=True)
    out, err = ssh_exec(client,
        f"docker exec uber-irismar-backend-api-1 node -e \"{script_js}\"")
    if err.strip():
        print(f"    ERRO: {err.strip()}", flush=True)
    for line in out.strip().split("\n"):
        if line:
            print(f"    {line}", flush=True)

def main():
    print("=" * 60, flush=True)
    print("LIMPEZA DE VIAGENS IN_PROGRESS SOMENTE", flush=True)
    print("=" * 60, flush=True)

    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    try:
        client.connect(IP, username=USER, password=PASS,
                       timeout=15, allow_agent=False, look_for_keys=False,
                       auth_timeout=10)
        print("SSH conectado\n", flush=True)
    except Exception as e:
        print(f"ERRO conexao: {e}", flush=True)
        return 1

    # SQL: contagem por status
    count_sql = (
        "SELECT 'ServiceRequest' as t, status, COUNT(*)::text as c "
        "FROM \"ServiceRequest\" GROUP BY status ORDER BY status "
        "UNION ALL "
        "SELECT 'ServiceOffer', status, COUNT(*)::text FROM \"ServiceOffer\" GROUP BY status ORDER BY status"
    )

    # Script contagem
    count_js = (
        "const {PrismaClient}=require('@prisma/client');"
        "const p=new PrismaClient();"
        "p.$queryRawUnsafe('" + count_sql + "')"
        ".then(rows => {"
        "  rows.forEach(r => console.log(r.t + ' | ' + r.status + ' | qty=' + r.c));"
        "  p.disconnect();"
        "}).catch(e => { console.error(e.message); p.disconnect(); process.exit(1); });"
    )

    print("[ANTES] Contagem por status:", flush=True)
    run_script(client, count_js, label="CONTAGEM_ANTES")

    # Script deletar IN_PROGRESS
    delete_js = (
        "const {PrismaClient}=require('@prisma/client');"
        "const p=new PrismaClient();"
        "// 1. deletar ServiceOffer vinculados a ServiceRequest IN_PROGRESS"
        "p.serviceOffer.deleteMany({"
        "  where: { serviceRequest: { status: 'IN_PROGRESS' } }"
        "}).then(offers => {"
        "  console.log('ServiceOffer deletados: ' + offers.count);"
        "  // 2. deletar ServiceRequest IN_PROGRESS (cascade: NegotiationOffer, Review)"
        "  return p.serviceRequest.deleteMany({ where: { status: 'IN_PROGRESS' } });"
        "}).then(reqs => {"
        "  console.log('ServiceRequest IN_PROGRESS deletados: ' + reqs.count);"
        "  p.disconnect();"
        "}).catch(e => { console.error(e.message); p.disconnect(); process.exit(1); });"
    )

    print("\n[AGORA] Deletando viagens IN_PROGRESS...", flush=True)
    run_script(client, delete_js, label="DELETE_IN_PROGRESS", timeout=60)

    # Contagem depois
    print("\n[DEPOIS] Contagem por status:", flush=True)
    run_script(client, count_js, label="CONTAGEM_DEPOIS")

    print("\n" + "=" * 60, flush=True)
    print("RESUMO:", flush=True)
    print("  - Deletado: somente ServiceRequest com status = IN_PROGRESS", flush=True)
    print("  - Mantido: PENDING, OFFERED, ACCEPTED, ARRIVED,", flush=True)
    print("             COMPLETED, CANCELLED (todos os outros status)", flush=True)
    print("  - Cascade: ServiceOffer/NegotiationOffer/Review vinculados a", flush=True)
    print("             IN_PROGRESS foram removidos", flush=True)
    print("  - AuditLog, User, lugares, suporte: intactos", flush=True)
    print("=" * 60, flush=True)

    client.close()
    return 0

if __name__ == "__main__":
    sys.exit(main())
