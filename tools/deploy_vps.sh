#!/usr/bin/env bash
# Deploy do backend VeloDireto via Docker Compose.
# Uso: bash tools/deploy_vps.sh [host] [usuario] [branch]
# Deploy de arquivos locais: bash tools/deploy_vps.sh [host] [usuario] --local [diretorio]
set -euo pipefail

HOST="${1:-104.251.211.12}"
USER_SSH="${2:-root}"
BRANCH="${3:-master}"
REPO_URL="https://github.com/hanggu-api/velodireto-monorepo.git"
LIVE_DIR="/opt/flowai-backend"
SOURCE_DIR="/opt/flowai-backend-source"
DEPLOY_MODE="git"
LOCAL_SOURCE=""
REMOTE_ARCHIVE=""
LOCAL_ARCHIVE=""

if [[ "${BRANCH}" == "--local" ]]; then
  DEPLOY_MODE="local"
  LOCAL_SOURCE="${4:-}"
  if [[ -z "${LOCAL_SOURCE}" || ! -d "${LOCAL_SOURCE}" ]]; then
    echo "Informe um diretório local de código existente para --local." >&2
    exit 2
  fi
  LOCAL_SOURCE="$(realpath "${LOCAL_SOURCE}")"
  for path in \
    deploy/vps/docker-compose.yml \
    backend/src/lib/connectProfile.ts \
    backend/src/lib/providerOnboarding.ts \
    backend/src/lib/stripeConnectAccount.ts \
    backend/src/lib/mercadoPagoPointOrder.ts \
    backend/src/routes/pointPayments.ts \
    backend/src/app.ts \
    backend/src/routes/providers.ts \
    backend/src/routes/users.ts; do
    if [[ ! -f "${LOCAL_SOURCE}/${path}" ]]; then
      echo "O diretório local não contém um arquivo necessário ao deploy: ${path}" >&2
      exit 1
    fi
  done
  LOCAL_ARCHIVE="$(mktemp /tmp/flowai-deploy.XXXXXX.tar.gz)"
  REMOTE_ARCHIVE="/tmp/flowai-deploy-$(date +%Y%m%d%H%M%S)-$$.tar.gz"
  trap 'rm -f -- "${LOCAL_ARCHIVE}"' EXIT
  tar -czf "${LOCAL_ARCHIVE}" \
    --exclude=.git \
    --exclude=node_modules \
    --exclude='*/node_modules' \
    --exclude=.venv \
    --exclude='*/.venv' \
    --exclude=venv \
    --exclude='*/venv' \
    --exclude=.dart_tool \
    --exclude='*/.dart_tool' \
    --exclude=.env \
    --exclude='*/.env' \
    --exclude='.env.*' \
    --exclude='*/.env.*' \
    --exclude='**/.env*' \
    --exclude=dist \
    --exclude='*/dist' \
    --exclude=build \
    --exclude='*/build' \
    --exclude=.wrangler \
    --exclude='*/.wrangler' \
    --exclude=backend/dbeaver-ce_latest_amd64.deb \
    --exclude=backend/logs \
    --exclude=backend/prisma/migrations/20261020120000_separate_mercadopago_oauth_states \
    -C "${LOCAL_SOURCE}" \
    package.json \
    package-lock.json \
    backend \
    deploy/vps
  rsync --archive --partial --human-readable --info=progress2 \
    -e "ssh -o ConnectTimeout=15 -o ServerAliveInterval=30 -o ServerAliveCountMax=10" \
    "${LOCAL_ARCHIVE}" "${USER_SSH}@${HOST}:${REMOTE_ARCHIVE}"
elif [[ ! "${BRANCH}" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]]; then
  echo "Branch Git invalida: ${BRANCH}" >&2
  exit 2
fi

echo "=== Deploy Flowai -> ${USER_SSH}@${HOST}:${LIVE_DIR} (${DEPLOY_MODE}) ==="

ssh -o ConnectTimeout=15 "${USER_SSH}@${HOST}" \
  "bash -s -- '${DEPLOY_MODE}' '${BRANCH}' '${REPO_URL}' '${LIVE_DIR}' '${SOURCE_DIR}' '${REMOTE_ARCHIVE}'" <<'REMOTE'
set -euo pipefail

DEPLOY_MODE="$1"
BRANCH="$2"
REPO_URL="$3"
LIVE_DIR="$4"
SOURCE_DIR="$5"
REMOTE_ARCHIVE="$6"
ENV_FILE="${LIVE_DIR}/deploy/vps/.env"
trap 'if [[ "${DEPLOY_MODE}" == "local" ]]; then rm -f -- "${REMOTE_ARCHIVE}"; fi' EXIT

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "Arquivo de ambiente de produção não encontrado: ${ENV_FILE}" >&2
  exit 1
fi

if [[ "${DEPLOY_MODE}" == "git" ]]; then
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
elif [[ "${DEPLOY_MODE}" == "local" ]]; then
  if [[ ! -s "${REMOTE_ARCHIVE}" ]]; then
    echo "O pacote local não foi recebido na VPS." >&2
    exit 1
  fi
  echo "Origem: pacote de arquivos locais enviado do workspace."
else
  echo "Modo de deploy inválido: ${DEPLOY_MODE}" >&2
  exit 2
fi

mkdir -p "${LIVE_DIR}/backups"
chmod 700 "${LIVE_DIR}/backups"
umask 077
env_backup="${LIVE_DIR}/backups/deploy-env-$(date +%Y%m%d-%H%M%S)"
cp "${ENV_FILE}" "${env_backup}"
chmod 600 "${env_backup}"

if [[ "${DEPLOY_MODE}" == "git" ]]; then
  STAGE_DIR="$(mktemp -d "${SOURCE_DIR}/.deploy-stage.XXXXXX")"
else
  STAGE_DIR="$(mktemp -d "${LIVE_DIR}/.deploy-stage.XXXXXX")"
fi
trap 'rm -rf -- "${STAGE_DIR}"; if [[ "${DEPLOY_MODE}" == "local" ]]; then rm -f -- "${REMOTE_ARCHIVE}"; fi' EXIT
if [[ "${DEPLOY_MODE}" == "git" ]]; then
  git -C "${SOURCE_DIR}" archive "refs/remotes/origin/${BRANCH}" |
    tar -x -C "${STAGE_DIR}"
else
  tar --no-same-owner -xzf "${REMOTE_ARCHIVE}" -C "${STAGE_DIR}"
  rm -f -- "${REMOTE_ARCHIVE}"
fi

if [[ ! -f "${STAGE_DIR}/deploy/vps/docker-compose.yml" ]]; then
  echo "O commit selecionado não contém a configuração Compose de produção." >&2
  exit 1
fi
required_connect_files=(
  backend/src/lib/connectProfile.ts
  backend/src/lib/providerOnboarding.ts
  backend/src/lib/stripeConnectAccount.ts
  backend/src/lib/mercadoPagoPointOrder.ts
  backend/src/routes/pointPayments.ts
)
for path in "${required_connect_files[@]}"; do
  if [[ ! -f "${STAGE_DIR}/${path}" ]]; then
    echo "A origem selecionada não contém um componente de pagamento requerido: ${path}" >&2
    echo "Deploy cancelado para evitar regressão da versão de produção." >&2
    exit 1
  fi
done
for path in backend/src/routes/providers.ts backend/src/routes/users.ts; do
  if ! grep -q 'createProviderProfile' "${STAGE_DIR}/${path}"; then
    echo "A origem selecionada não contém o cadastro de motorista Point-first em ${path}." >&2
    echo "Deploy cancelado para evitar publicar uma versão incompatível com o fluxo atual." >&2
    exit 1
  fi
done
if ! grep -q 'mercadoPagoPointRoutes' "${STAGE_DIR}/backend/src/app.ts"; then
  echo "A origem selecionada não monta as rotas de pagamento Point." >&2
  echo "Deploy cancelado para evitar publicar uma versão sem Point." >&2
  exit 1
fi
ln -s "${ENV_FILE}" "${STAGE_DIR}/deploy/vps/.env"

# Mantém o recorte de provedores de pagamento aplicado aos deploys anteriores.
excluded_files=(
  backend/src/lib/mercadoPago.test.ts
  backend/src/lib/mercadoPago.ts
  backend/src/lib/mercadoPagoEncryption.ts
  backend/src/lib/mercadoPagoOrders.test.ts
  backend/src/lib/mercadoPagoOrders.ts
  backend/src/lib/mercadoPagoSignature.ts
  backend/src/lib/mercadoPagoWebhookSignature.test.ts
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
"${compose[@]}" build </dev/null

backup_file="${LIVE_DIR}/backups/flowai-prod-$(date +%Y%m%d-%H%M%S).sql.gz"
"${compose[@]}" exec -T db sh -c \
  'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB"' </dev/null | gzip >"${backup_file}"
chmod 600 "${backup_file}"
test -s "${backup_file}"
gzip -t "${backup_file}"
echo "Backup do banco de produção validado: ${backup_file}"

echo "Aplicando migrations do banco..."
"${compose[@]}" run --rm --no-deps api \
  npx prisma migrate deploy --schema=backend/prisma/schema.prisma </dev/null
echo "Recriando a API com a imagem local enviada..."
"${compose[@]}" up -d --force-recreate api </dev/null
health_status=""
for attempt in $(seq 1 30); do
  health_status="$(docker inspect -f '{{.State.Health.Status}}' flowai-backend-api-1)"
  if [[ "${health_status}" == "healthy" ]]; then
    break
  fi
  sleep 2
done
if [[ "${health_status}" != "healthy" ]]; then
  echo "A API não ficou saudável após o deploy." >&2
  "${compose[@]}" logs --tail=60 api </dev/null >&2
  exit 1
fi
curl -sf http://127.0.0.1:3011/ | head -c 200
echo
"${compose[@]}" logs --tail=20 api </dev/null
REMOTE

echo "=== Deploy Flowai concluido ==="
