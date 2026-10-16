#!/usr/bin/env bash
# Deploy do backend VeloDireto para a VPS via checkout Git isolado + Docker Compose.
# Uso: bash tools/deploy_vps.sh [host] [usuario] [branch]
# Ex:  bash tools/deploy_vps.sh 104.251.211.12 root master
set -euo pipefail

HOST="${1:-104.251.211.12}"
USER_SSH="${2:-root}"
BRANCH="${3:-master}"
REPO_URL="https://github.com/hanggu-api/velodireto-monorepo.git"
LIVE_DIR="/opt/flowai-backend"
SOURCE_DIR="/opt/flowai-backend-source"

if [[ ! "${BRANCH}" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]]; then
  echo "Branch Git invalida: ${BRANCH}" >&2
  exit 2
fi

echo "=== Deploy Flowai -> ${USER_SSH}@${HOST}:${LIVE_DIR} (branch ${BRANCH}) ==="

ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" \
  "bash -s -- '${BRANCH}' '${REPO_URL}' '${LIVE_DIR}' '${SOURCE_DIR}'" <<'REMOTE'
set -euo pipefail

BRANCH="$1"
REPO_URL="$2"
LIVE_DIR="$3"
SOURCE_DIR="$4"
ENV_FILE="${LIVE_DIR}/deploy/vps/.env"

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "Arquivo de ambiente de produção não encontrado: ${ENV_FILE}" >&2
  exit 1
fi

if [[ ! -d "${SOURCE_DIR}/.git" ]]; then
  if [[ -e "${SOURCE_DIR}" ]]; then
    echo "O caminho do checkout existe, mas não é um repositório Git: ${SOURCE_DIR}" >&2
    exit 1
  fi
  git clone --single-branch --branch "${BRANCH}" "${REPO_URL}" "${SOURCE_DIR}"
else
  actual_remote="$(git -C "${SOURCE_DIR}" remote get-url origin)"
  if [[ "${actual_remote}" != "${REPO_URL}" ]]; then
    echo "O checkout em ${SOURCE_DIR} aponta para uma origem inesperada." >&2
    exit 1
  fi
  if [[ -n "$(git -C "${SOURCE_DIR}" status --porcelain)" ]]; then
    echo "O checkout de deploy contém alterações locais; recusando sobrescrevê-las." >&2
    exit 1
  fi
  git -C "${SOURCE_DIR}" fetch origin \
    "+refs/heads/${BRANCH}:refs/remotes/origin/${BRANCH}"
fi

if [[ ! -d "${SOURCE_DIR}/.git" ]] ||
  [[ "$(git -C "${SOURCE_DIR}" remote get-url origin)" != "${REPO_URL}" ]]; then
  echo "Não foi possível validar o checkout Git de deploy." >&2
  exit 1
fi

git -C "${SOURCE_DIR}" checkout --detach "refs/remotes/origin/${BRANCH}"
commit="$(git -C "${SOURCE_DIR}" rev-parse HEAD)"
echo "Versão de origem: ${BRANCH} @ ${commit}"

mkdir -p "${LIVE_DIR}/backups"
chmod 700 "${LIVE_DIR}/backups"
umask 077
env_backup="${LIVE_DIR}/backups/deploy-env-$(date +%Y%m%d-%H%M%S)"
cp "${ENV_FILE}" "${env_backup}"
chmod 600 "${env_backup}"

STAGE_DIR="$(mktemp -d "${SOURCE_DIR}/.deploy-stage.XXXXXX")"
trap 'rm -rf -- "${STAGE_DIR}"' EXIT
git -C "${SOURCE_DIR}" archive "refs/remotes/origin/${BRANCH}" |
  tar -x -C "${STAGE_DIR}"

if [[ ! -f "${STAGE_DIR}/deploy/vps/docker-compose.yml" ]]; then
  echo "O commit selecionado não contém a configuração Compose de produção." >&2
  exit 1
fi
required_connect_files=(
  backend/src/lib/connectProfile.ts
  backend/src/lib/providerOnboarding.ts
  backend/src/lib/stripeConnectAccount.ts
)
for path in "${required_connect_files[@]}"; do
  if [[ ! -f "${STAGE_DIR}/${path}" ]]; then
    echo "A branch selecionada não contém o onboarding Connect ativo: ${path}" >&2
    echo "Deploy cancelado para evitar regressão da versão de produção." >&2
    exit 1
  fi
done
for path in backend/src/routes/providers.ts backend/src/routes/users.ts; do
  if ! grep -q 'createProviderWithConnectAccount' "${STAGE_DIR}/${path}"; then
    echo "A branch selecionada não integra o onboarding Connect em ${path}." >&2
    echo "Deploy cancelado para evitar regressão da versão de produção." >&2
    exit 1
  fi
done
ln -s "${ENV_FILE}" "${STAGE_DIR}/deploy/vps/.env"

# Mantém o recorte de provedores de pagamento aplicado aos deploys anteriores.
excluded_files=(
  backend/src/lib/mercadoPago.test.ts
  backend/src/lib/mercadoPago.ts
  backend/src/lib/mercadoPagoCredentials.ts
  backend/src/lib/mercadoPagoEncryption.ts
  backend/src/lib/mercadoPagoOrders.test.ts
  backend/src/lib/mercadoPagoOrders.ts
  backend/src/lib/mercadoPagoSignature.ts
  backend/src/lib/mercadoPagoWebhookSignature.test.ts
  backend/src/lib/mercadoPagoWebhookSignature.ts
  backend/src/lib/pagbank.test.ts
  backend/src/lib/pagbank.ts
  backend/src/lib/pagbankAccount.test.ts
  backend/src/lib/pagbankAccount.ts
  backend/src/lib/pagbankConnectSms.test.ts
  backend/src/lib/pagbankConnectSms.ts
  backend/src/lib/pagbankEncryption.ts
  backend/src/lib/paymentGateway.test.ts
  backend/src/lib/paymentGateway.ts
  backend/src/routes/mercadoPago.cards.test.ts
  backend/src/routes/mercadoPago.checkout.test.ts
  backend/src/routes/mercadoPago.oauth.test.ts
  backend/src/routes/mercadoPago.pix-prepayment.test.ts
  backend/src/routes/mercadoPago.ts
  backend/src/routes/mercadoPagoMarketplace.test.ts
  backend/src/routes/mercadoPagoMarketplace.ts
  backend/src/routes/pagbank.ts
  backend/src/scripts/create-pagbank-sandbox-account.ts
  backend/src/worker.test.ts
  backend/src/worker.ts
)
for path in "${excluded_files[@]}"; do
  rm -f -- "${STAGE_DIR}/${path}"
done

cd "${STAGE_DIR}"
compose=(docker compose --project-name flowai-backend -f deploy/vps/docker-compose.yml)
"${compose[@]}" build

backup_file="${LIVE_DIR}/backups/flowai-prod-$(date +%Y%m%d-%H%M%S).sql.gz"
"${compose[@]}" exec -T db sh -c \
  'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' | gzip >"${backup_file}"
chmod 600 "${backup_file}"
test -s "${backup_file}"
gzip -t "${backup_file}"
echo "Backup do banco de produção validado: ${backup_file}"

"${compose[@]}" run --rm api \
  npx prisma migrate deploy --schema=backend/prisma/schema.prisma
"${compose[@]}" up -d
sleep 5
curl -sf http://127.0.0.1:3011/ | head -c 200
echo
"${compose[@]}" logs --tail=20 api
REMOTE

echo "=== Deploy Flowai concluido ==="
