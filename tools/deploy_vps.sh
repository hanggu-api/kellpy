#!/usr/bin/env bash
# Deploy do backend VeloDireto para a VPS via git pull + docker compose.
# Uso: bash tools/deploy_vps.sh [host] [usuario] [branch]
# Ex:  bash tools/deploy_vps.sh 104.251.211.12 root
# Ex:  bash tools/deploy_vps.sh 104.251.211.12 root feat/stripe-only-payments-20261007
# Seguro: faz backup do .env e do PostgreSQL antes das migrations, usa
# --ff-only (nunca sobrescreve), e valida healthcheck no final.
set -euo pipefail

HOST="${1:-104.251.211.12}"
USER_SSH="${2:-root}"
BRANCH="${3:-master}"
DIR="/opt/flowai-backend"
COMPOSE="docker compose -f deploy/vps/docker-compose.yml"

if [[ ! "${BRANCH}" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]]; then
  echo "Branch Git invalida: ${BRANCH}" >&2
  exit 2
fi

echo "=== Deploy Flowai -> ${USER_SSH}@${HOST}:${DIR} ==="

ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "
  set -euo pipefail
  mkdir -p ${DIR}
  cp ${DIR}/deploy/vps/.env /tmp/vps-env-backup-\$(date +%Y%m%d-%H%M%S) 2>/dev/null || true
"

if ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "test -d '${DIR}/.git'"; then
  ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "
    set -euo pipefail
    cd ${DIR}
    git fetch origin
    git pull --ff-only origin '${BRANCH}'
    ${COMPOSE} build
    mkdir -p backups
    chmod 700 backups
    backup_file=\"backups/flowai-prod-\$(date +%Y%m%d-%H%M%S).sql.gz\"
    ${COMPOSE} exec -T db sh -c 'pg_dump -U "\$POSTGRES_USER" -d "\$POSTGRES_DB"' | gzip >\"\$backup_file\"
    chmod 600 \"\$backup_file\"
    test -s \"\$backup_file\"
    gzip -t \"\$backup_file\"
    echo \"Backup do banco de produção validado: \$backup_file\"
    ${COMPOSE} run --rm api npx prisma migrate deploy --schema=backend/prisma/schema.prisma
    ${COMPOSE} up -d
    sleep 5
    curl -sf http://127.0.0.1:3011/ | head -c 200; echo
    ${COMPOSE} logs --tail=20 api
  "
else
  rsync -a \
    --rsync-path="mkdir -p ${DIR} && rsync" \
    --exclude='**/.env' \
    --exclude='**/.env.*' \
    --exclude='**/secrets/***' \
    --exclude='**/node_modules/***' \
    --exclude='**/dist/***' \
    --exclude='**/build/***' \
    --exclude='**/logs/***' \
    --exclude='**/.wrangler/***' \
    --exclude='**/*.deb' \
    --exclude='**/*.swp' \
    --exclude='**/.DS_Store' \
    --include='/package.json' \
    --include='/package-lock.json' \
    --include='/.dockerignore' \
    --include='/backend/' \
    --include='/backend/***' \
    --include='/deploy/' \
    --include='/deploy/vps/' \
    --include='/deploy/vps/***' \
    --exclude='*' \
    "${PWD}/" "${USER_SSH}@${HOST}:${DIR}/"

  ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" "
    set -euo pipefail
    cd ${DIR}
    ${COMPOSE} build
    mkdir -p backups
    chmod 700 backups
    backup_file=\"backups/flowai-prod-\$(date +%Y%m%d-%H%M%S).sql.gz\"
    ${COMPOSE} exec -T db sh -c 'pg_dump -U "\$POSTGRES_USER" -d "\$POSTGRES_DB"' | gzip >\"\$backup_file\"
    chmod 600 \"\$backup_file\"
    test -s \"\$backup_file\"
    gzip -t \"\$backup_file\"
    echo \"Backup do banco de produção validado: \$backup_file\"
    ${COMPOSE} run --rm api npx prisma migrate deploy --schema=backend/prisma/schema.prisma
    ${COMPOSE} up -d
    sleep 5
    curl -sf http://127.0.0.1:3011/ | head -c 200; echo
    ${COMPOSE} logs --tail=20 api
  "
fi

echo "=== Deploy Flowai concluido ==="
