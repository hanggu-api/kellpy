#!/usr/bin/env bash
# Envia a chave da conta de serviço Firebase para a VPS e ativa o push FCM.
# Uso: bash tools/setup_firebase_vps.sh [host] [usuario] [arquivo.json] [dir-remota]
# Ex:  bash tools/setup_firebase_vps.sh 104.251.211.12 root \
#        ~/Downloads/flowai-c79ac-firebase-adminsdk.json /opt/flowai-backend
# Seguro: valida o JSON localmente (type/project_id/private_key), copia com
# permissão 600 para deploy/vps/secrets/ na VPS (fora do git), garante
# FIREBASE_SERVICE_ACCOUNT_PATH no .env da VPS e reinicia só o container api.
# NÃO commita a chave: deploy/vps/secrets/ está no .gitignore.
set -euo pipefail

HOST="${1:-104.251.211.12}"
USER_SSH="${2:-root}"
SRC="${3:-$HOME/Downloads/flowai-c79ac-firebase-adminsdk.json}"
DIR="${4:-/opt/flowai-backend}"
COMPOSE="docker compose -f deploy/vps/docker-compose.yml"
EXPECTED_PROJECT_ID="${EXPECTED_PROJECT_ID:-flowai-c79ac}"

echo "=== Firebase push -> ${USER_SSH}@${HOST}:${DIR} ==="

if [[ ! -f "$SRC" ]]; then
  echo "ERRO: arquivo não encontrado: $SRC" >&2
  exit 1
fi

echo "--- 1. Validando JSON local (sem exibir a private_key) ---"
python3 - "$SRC" "$EXPECTED_PROJECT_ID" <<'EOF'
import json, sys
src, expected_project = sys.argv[1], sys.argv[2]
with open(src) as f:
    d = json.load(f)
assert d.get("type") == "service_account", "type != service_account"
assert d.get("project_id") == expected_project, f"project_id inesperado: esperado {expected_project}"
assert d.get("private_key", "").startswith("-----BEGIN PRIVATE KEY-----"), "private_key ausente"
assert d.get("client_email"), "client_email ausente"
print(f"OK: type=service_account project_id={d['project_id']} client_email={d['client_email']}")
EOF

echo "--- 2. Enviando para a VPS (deploy/vps/secrets/, modo 600) ---"
ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "mkdir -p ${DIR}/deploy/vps/secrets && chmod 700 ${DIR}/deploy/vps/secrets"
scp -o ConnectTimeout=15 "$SRC" "${USER_SSH}@${HOST}:${DIR}/deploy/vps/secrets/firebase-service-account.json"
ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "chmod 600 ${DIR}/deploy/vps/secrets/firebase-service-account.json"

echo "--- 3. Garantindo FIREBASE_SERVICE_ACCOUNT_PATH no .env da VPS ---"
ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "
  set -euo pipefail
  cd ${DIR}
  cp deploy/vps/.env /tmp/vps-env-backup-\$(date +%Y%m%d-%H%M%S) 2>/dev/null || true
  if grep -q '^FIREBASE_SERVICE_ACCOUNT_PATH=' deploy/vps/.env; then
    sed -i 's|^FIREBASE_SERVICE_ACCOUNT_PATH=.*|FIREBASE_SERVICE_ACCOUNT_PATH=/run/secrets/firebase-service-account.json|' deploy/vps/.env
  else
    printf '%s\n' 'FIREBASE_SERVICE_ACCOUNT_PATH=/run/secrets/firebase-service-account.json' >> deploy/vps/.env
  fi
  grep '^FIREBASE_SERVICE_ACCOUNT_PATH=' deploy/vps/.env
"

echo "--- 4. Subindo código novo (firebase-admin + fcm.ts corrigido) ---"
ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "
  set -euo pipefail
  cd ${DIR}
  git fetch origin
  git pull --ff-only origin master
  ${COMPOSE} build
  ${COMPOSE} run --rm api npx prisma migrate deploy --schema=backend/prisma/schema.prisma
  ${COMPOSE} up -d
  sleep 8
"

echo "--- 5. Verificando push ativo ---"
ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "
  set -euo pipefail
  cd ${DIR}
  echo '[secrets]'; ls -la deploy/vps/secrets/
  echo '[montagem no container]'; ${COMPOSE} exec -T api ls -la /run/secrets/firebase-service-account.json
  echo '[health]'; curl -sf http://127.0.0.1:3011/ | head -c 200; echo
  echo '[log push — espera-se AUSÊNCIA de \"sem credencial Firebase\"]'
  ${COMPOSE} logs --tail=50 api | grep -i -E 'firebase|push|fcm' || echo '(nenhuma linha de push ainda — normal até o primeiro despacho)'
"
echo "=== Concluído. Teste: solicite uma corrida com o app do motorista fechado. ==="
