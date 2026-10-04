#!/usr/bin/env python3
"""Inspeciona o Postgres da VPS: DATABASE_URL, containers e schema ImportedPlace."""
import paramiko

IP, USER, PASS = "104.251.211.12", "root", "Monica100@irisMAR100@"

CMDS = [
    "grep -h DATABASE_URL /opt/uber-irismar-backend/deploy/vps/.env 2>/dev/null | sed 's#//[^:]*:[^@]*@#//USER:PASS@#'",
    "docker ps --format '{{.Names}} | {{.Image}} | {{.Ports}}'",
    "docker ps --format '{{.Names}}' | grep -i db",
    "grep -E '5432|POSTGRES_USER|POSTGRES_DB|POSTGRES_PASSWORD' /opt/uber-irismar-backend/deploy/vps/.env 2>/dev/null | sed 's/=.*/=***/'",
]

c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(IP, username=USER, password=PASS, timeout=20, allow_agent=False, look_for_keys=False)
for cmd in CMDS:
    _, o, e = c.exec_command(cmd, timeout=40)
    print("$ " + cmd[:70])
    print((o.read().decode() or e.read().decode()).strip())
    print("-" * 60)

_, o, e = c.exec_command(
    "grep -h DATABASE_URL /opt/uber-irismar-backend/deploy/vps/.env 2>/dev/null | sed 's#//[^:]*:[^@]*@#//USER:PASS@#';"
    " ls /opt/uber-irismar-backend/deploy/vps/ 2>&1",
    timeout=40,
)
print(o.read().decode() or e.read().decode())
print("=" * 60)

for name, user, db in (
    ("flowai-backend-db-1", "uber", "uber"),
    ("supabase-db", "postgres", "postgres"),
):
    print(f"### {name}")
    _, o, e = c.exec_command(
        f"docker exec {name} psql -U {user} -d {db} -c '\\dt' 2>&1 | head -40",
        timeout=40,
    )
    print(o.read().decode() or e.read().decode())
    print("-" * 60)

print("### flowai: env do container api")
_, o, e = c.exec_command(
    "docker exec flowai-backend-api-1 printenv | grep -iE 'DATABASE_URL|POSTGRES' | sed 's#//[^:]*:[^@]*@#//USER:PASS@#'; "
    "docker exec flowai-backend-db-1 printenv | grep -iE 'POSTGRES'",
    timeout=40,
)
print(o.read().decode() or e.read().decode())
print("=" * 60)

print("### flowai_prod: tabelas")
_, o, e = c.exec_command(
    "U=$(docker exec flowai-backend-db-1 printenv POSTGRES_USER); "
    "D=$(docker exec flowai-backend-db-1 printenv POSTGRES_DB); "
    "echo \"user=$U db=$D\"; "
    "docker exec flowai-backend-db-1 psql -U \"$U\" -d \"$D\" -c '\\dt' 2>&1 | head -50",
    timeout=40,
)
print(o.read().decode() or e.read().decode())
print("=" * 60)

print("### flowai_prod.ImportedPlace: total e amostra")
_, o, e = c.exec_command(
    "docker exec flowai-backend-db-1 psql -U flowai_app -d flowai_prod -c "
    "'SELECT count(*) AS total, count(DISTINCT \"googlePlaceId\") AS ids_unicos, "
    "count(*) FILTER (WHERE phone IS NOT NULL) AS com_telefone, "
    "count(*) FILTER (WHERE website IS NOT NULL) AS com_site, "
    "count(*) FILTER (WHERE \"totalScore\" IS NOT NULL) AS com_nota FROM \"ImportedPlace\"' 2>&1; "
    "docker exec flowai-backend-db-1 psql -U flowai_app -d flowai_prod -c "
    "'SELECT name, city, category, lat, lng, \"totalScore\", coalesce(phone, chr(45)) AS phone "
    "FROM \"ImportedPlace\" ORDER BY \"updatedAt\" DESC LIMIT 5' 2>&1",
    timeout=40,
)
print(o.read().decode() or e.read().decode())
c.close()
