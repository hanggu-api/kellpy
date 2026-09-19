#!/usr/bin/env bash
# Deploy do backend VeloDireto para a VPS via git pull + docker compose.
# Uso: bash tools/deploy_vps.sh [host] [usuario]
# Ex:  bash tools/deploy_vps.sh 104.251.211.12 root
# Seguro: faz backup do .env da VPS, usa --ff-only (nunca sobrescreve),
# roda migrations e valida healthcheck no final.
set -euo pipefail

HOST="${1:-104.251.211.12}"
USER_SSH="${2:-root}"
DIR="/opt/uber-irismar-backend"
COMPOSE="docker compose -f deploy/vps/docker-compose.yml"

echo "=== Deploy VeloDireto -> ${USER_SSH}@${HOST}:${DIR} ==="

ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "
  set -euo pipefail
  cd ${DIR}
  cp deploy/vps/.env /tmp/vps-env-backup-\$(date +%Y%m%d-%H%M%S) 2>/dev/null || true
  git fetch origin
  git pull --ff-only origin master
  ${COMPOSE} build
  ${COMPOSE} run --rm api npx prisma migrate deploy --schema=backend/prisma/schema.prisma
  ${COMPOSE} up -d
  sleep 5
  curl -sf http://127.0.0.1:3011/ | head -c 200; echo
  ${COMPOSE} logs --tail=20 api
"
echo "=== Deploy concluido ==="
