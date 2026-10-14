#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
host="${1:-104.251.211.12}"
ssh_user="${2:-root}"
remote="${ssh_user}@${host}"
remote_dir="/opt/flowai-sandbox"
remote_env="${remote_dir}/deploy/vps/.env.sandbox"
domain="sandbox-api-flowai.101service.com.br"
env_file="$(mktemp "${TMPDIR:-/tmp}/flowai-sandbox-env.XXXXXX")"

cleanup() {
  rm -f "$env_file"
}
trap cleanup EXIT
chmod 600 "$env_file"

for tool in node openssl rsync scp ssh; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf 'Ferramenta obrigatória não encontrada: %s\n' "$tool" >&2
    exit 1
  fi
done

mapbox_access_token="${MAPBOX_ACCESS_TOKEN:-}"
if [[ -z "$mapbox_access_token" && -f "$repo_dir/backend/.env" ]]; then
  mapbox_access_token="$(sed -n 's/^MAPBOX_ACCESS_TOKEN=//p' "$repo_dir/backend/.env" | head -n 1 | tr -d '\r')"
fi
if [[ "$mapbox_access_token" != pk.* ]]; then
  printf 'Configure um token público Mapbox (pk.) em MAPBOX_ACCESS_TOKEN ou backend/.env.\n' >&2
  exit 1
fi

ssh -o BatchMode=yes -o ConnectTimeout=15 "$remote" "mkdir -p '$remote_dir/deploy/vps'"

stripe_secret_key=''
stripe_publishable_key=''
stripe_webhook_secret=''
sandbox_connect_business_url="${STRIPE_SANDBOX_CONNECT_BUSINESS_URL:-}"
sandbox_connect_mcc="${STRIPE_SANDBOX_CONNECT_MCC:-}"
sandbox_connect_revenue_amount="${STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_AMOUNT:-}"
sandbox_connect_revenue_currency="${STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY:-}"
connect_demo_mode="${STRIPE_CONNECT_DEMO_MODE:-false}"
remote_env_exists=false
if [[ "$connect_demo_mode" != true && "$connect_demo_mode" != false ]]; then
  printf 'STRIPE_CONNECT_DEMO_MODE deve ser true ou false.\n' >&2
  exit 1
fi

if ssh -o BatchMode=yes -o ConnectTimeout=15 "$remote" "test -f '$remote_env'"; then
  remote_env_exists=true
  if [[ "${STRIPE_SANDBOX_ROTATE_KEYS:-false}" != true ]]; then
    stripe_secret_key="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^STRIPE_SECRET_KEY=//p' '$remote_env' | head -n 1")"
    stripe_publishable_key="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^STRIPE_PUBLISHABLE_KEY=//p' '$remote_env' | head -n 1")"
    stripe_webhook_secret="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^STRIPE_WEBHOOK_SECRET=//p' '$remote_env' | head -n 1")"
    if [[ "$stripe_secret_key" != sk_test_* ||
          "$stripe_publishable_key" != pk_test_* ||
          "$stripe_webhook_secret" != whsec_* ]]; then
      printf 'As chaves salvas no sandbox estão ausentes ou inválidas; nenhuma configuração foi alterada.\n' >&2
      printf 'Se precisar substituí-las, execute com STRIPE_SANDBOX_ROTATE_KEYS=true.\n' >&2
      exit 1
    fi
    printf 'Usando as chaves de teste já armazenadas no sandbox; nenhuma chave será solicitada ou exibida.\n'
  fi
  if [[ -z "$sandbox_connect_business_url" ]]; then
    sandbox_connect_business_url="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^STRIPE_SANDBOX_CONNECT_BUSINESS_URL=//p' '$remote_env' | head -n 1")"
  fi
  if [[ -z "$sandbox_connect_mcc" ]]; then
    sandbox_connect_mcc="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^STRIPE_SANDBOX_CONNECT_MCC=//p' '$remote_env' | head -n 1")"
  fi
  if [[ -z "$sandbox_connect_revenue_amount" ]]; then
    sandbox_connect_revenue_amount="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_AMOUNT=//p' '$remote_env' | head -n 1")"
  fi
  if [[ -z "$sandbox_connect_revenue_currency" ]]; then
    sandbox_connect_revenue_currency="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY=//p' '$remote_env' | head -n 1")"
  fi
fi

if [[ -z "$stripe_secret_key" ]]; then
  read -r -s -p 'Cole a chave secreta sk_test_ desta conta Stripe (entrada oculta): ' stripe_secret_key
  printf '\n'
  case "$stripe_secret_key" in
    sk_test_*) ;;
    *)
      printf 'A chave precisa começar com sk_test_. Nenhuma configuração foi enviada.\n' >&2
      exit 1
      ;;
  esac
fi

if ! STRIPE_SANDBOX_KEY_TO_VERIFY="$stripe_secret_key" node -e '
  const key = process.env.STRIPE_SANDBOX_KEY_TO_VERIFY;
  fetch("https://api.stripe.com/v1/account", {
    headers: { Authorization: `Bearer ${key}` },
    signal: AbortSignal.timeout(15000),
  }).then(async (response) => {
    const result = await response.json();
    if (!response.ok || !result.id) {
      const message = result.error?.message ?? `HTTP ${response.status}`;
      console.error(`Stripe recusou a chave: ${message}`);
      process.exitCode = 1;
    }
  }).catch((error) => {
    console.error(`Não foi possível validar a chave na Stripe (${error.name}).`);
    process.exitCode = 1;
  });
'; then
  printf 'A chave de teste não foi validada. Confira que copiou a chave secreta sk_test_ completa da mesma conta sandbox.\n' >&2
  exit 1
fi

if [[ -z "$stripe_publishable_key" ]]; then
  read -r -p 'Cole a chave pública pk_test_ da mesma conta Stripe: ' stripe_publishable_key
  case "$stripe_publishable_key" in
    pk_test_*) ;;
    *)
      printf 'A chave pública precisa começar com pk_test_. Nenhuma configuração foi enviada.\n' >&2
      exit 1
      ;;
  esac
fi

if [[ -z "$stripe_webhook_secret" ]]; then
  if ! command -v stripe >/dev/null 2>&1; then
    printf 'Stripe CLI não encontrada para criar o segredo webhook. Instale-a e execute stripe login.\n' >&2
    exit 1
  fi
  if ! stripe_webhook_secret="$(STRIPE_API_KEY="$stripe_secret_key" stripe listen --print-secret 2>/dev/null)" ||
    [[ "$stripe_webhook_secret" != whsec_* ]]; then
    printf 'Stripe CLI não conseguiu gerar o segredo webhook de teste. Execute stripe login e tente novamente.\n' >&2
    exit 1
  fi
fi

database_password=''
jwt_secret=''
connect_data_encryption_key=''
if ssh -o BatchMode=yes -o ConnectTimeout=15 "$remote" "test -f '$remote_env'"; then
  database_password="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^POSTGRES_PASSWORD=//p' '$remote_env' | head -n 1")"
  jwt_secret="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^JWT_SECRET=//p' '$remote_env' | head -n 1")"
  connect_data_encryption_key="$(ssh -o BatchMode=yes "$remote" "sed -n 's/^STRIPE_CONNECT_DATA_ENCRYPTION_KEY=//p' '$remote_env' | head -n 1")"
  if [[ -z "$database_password" || -z "$jwt_secret" ]]; then
    printf 'A configuração sandbox existente está incompleta; interrompendo para preservar o banco.\n' >&2
    exit 1
  fi
  if [[ -n "$connect_data_encryption_key" && ! "$connect_data_encryption_key" =~ ^[a-fA-F0-9]{64}$ ]]; then
    printf 'A chave de criptografia Connect existente é inválida; interrompendo para preservar os dados.\n' >&2
    exit 1
  fi
  if [[ -z "$connect_data_encryption_key" ]]; then
    connect_data_encryption_key="$(openssl rand -hex 32)"
  fi
elif ssh -o BatchMode=yes "$remote" "docker volume inspect flowai-sandbox-pgdata >/dev/null 2>&1"; then
  printf 'O volume sandbox já existe sem configuração de credenciais; interrompendo para preservar os dados.\n' >&2
  exit 1
else
  database_password="$(openssl rand -hex 32)"
  jwt_secret="$(openssl rand -hex 32)"
  connect_data_encryption_key="$(openssl rand -hex 32)"
fi

if [[ "$sandbox_connect_business_url" != https://* ||
      ! "$sandbox_connect_mcc" =~ ^[0-9]{4}$ ||
      ! "$sandbox_connect_revenue_amount" =~ ^[0-9]+$ ||
      ! "$sandbox_connect_revenue_currency" =~ ^[a-z]{3}$ ]]; then
  printf 'Os padrões Connect sandbox (URL, MCC, faturamento mensal e moeda) estão incompletos ou inválidos.\n' >&2
  exit 1
fi

cat >"$env_file" <<EOF
NODE_ENV=production
PORT=3001
SANDBOX_API_PORT=3012
POSTGRES_USER=flowai_sandbox
POSTGRES_PASSWORD=${database_password}
POSTGRES_DB=flowai_stripe_sandbox
DATABASE_URL=postgresql://flowai_sandbox:${database_password}@db:5432/flowai_stripe_sandbox?schema=public
DIRECT_URL=postgresql://flowai_sandbox:${database_password}@db:5432/flowai_stripe_sandbox?schema=public
JWT_SECRET=${jwt_secret}
CORS_ORIGIN=https://${domain}
STRIPE_SECRET_KEY=${stripe_secret_key}
STRIPE_PUBLISHABLE_KEY=${stripe_publishable_key}
STRIPE_WEBHOOK_SECRET=${stripe_webhook_secret}
STRIPE_CONNECT_DEMO_MODE=${connect_demo_mode}
STRIPE_PIX_ENABLED=true
STRIPE_PAYOUTS_ENABLED=false
STRIPE_LIVE_PAYOUTS_ENABLED=false
STRIPE_APPLICATION_FEE_CENTS=50
STRIPE_CONNECT_DATA_ENCRYPTION_KEY=${connect_data_encryption_key}
STRIPE_SANDBOX_CONNECT_BUSINESS_URL=${sandbox_connect_business_url}
STRIPE_SANDBOX_CONNECT_MCC=${sandbox_connect_mcc}
STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_AMOUNT=${sandbox_connect_revenue_amount}
STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY=${sandbox_connect_revenue_currency}
MAPBOX_ACCESS_TOKEN=${mapbox_access_token}
MAPS_PROVIDER=osm
SIM_USE_DIRECTIONS=false
LOG_LEVEL=info
EOF
unset stripe_secret_key stripe_publishable_key stripe_webhook_secret database_password jwt_secret connect_data_encryption_key
unset sandbox_connect_business_url sandbox_connect_mcc sandbox_connect_revenue_amount sandbox_connect_revenue_currency
unset connect_demo_mode mapbox_access_token

rsync -a \
  --exclude='/backend/.env*' \
  --exclude='/backend/**/.env*' \
  --exclude='/backend/node_modules/***' \
  --exclude='/backend/**/node_modules/***' \
  --exclude='/backend/logs/***' \
  --exclude='/backend/**/logs/***' \
  --exclude='/backend/.wrangler/***' \
  --exclude='/backend/**/.wrangler/***' \
  --include='/package.json' \
  --include='/package-lock.json' \
  --include='/backend/' \
  --include='/backend/***' \
  --include='/deploy/' \
  --include='/deploy/vps/' \
  --include='/deploy/vps/Dockerfile' \
  --include='/deploy/vps/docker-compose.sandbox.yml' \
  --include='/deploy/vps/.env.sandbox.example' \
  --include='/deploy/vps/nginx-sandbox-api.conf.example' \
  --exclude='*' \
  --rsync-path="mkdir -p ${remote_dir} && rsync" \
  "${repo_dir}/" "${remote}:${remote_dir}/"

upload_path="${remote_dir}/.env.sandbox.upload.$$"
scp -q "$env_file" "${remote}:${upload_path}"
ssh -o BatchMode=yes "$remote" "
  set -euo pipefail
  install -m 600 '${upload_path}' '${remote_env}'
  rm -f '${upload_path}'
"

compose="docker compose --project-name flowai-sandbox --env-file deploy/vps/.env.sandbox -f deploy/vps/docker-compose.sandbox.yml"
ssh -o BatchMode=yes "$remote" "
  set -euo pipefail
  cd '${remote_dir}'
  volume_was_present=false
  if docker volume inspect flowai-sandbox-pgdata >/dev/null 2>&1; then
    volume_was_present=true
  fi
  ${compose} up -d --wait db
  if [ \"\$volume_was_present\" = true ]; then
    mkdir -p backups
    backup_file=\"backups/stripe-sandbox-\$(date +%Y%m%d-%H%M%S).sql.gz\"
    ${compose} exec -T db pg_dump -U flowai_sandbox -d flowai_stripe_sandbox | gzip >\"\$backup_file\"
    chmod 600 \"\$backup_file\"
    echo 'Backup do banco sandbox salvo antes das migrations.'
  fi
  ${compose} build api
  ${compose} run --rm api npx prisma migrate deploy --schema=backend/prisma/schema.prisma
  ${compose} up -d
  sleep 5
  curl -fsS http://127.0.0.1:3012/ | head -c 200
  echo
"

printf '\nSandbox publicado isoladamente na VPS.\n'
printf 'API local na VPS: http://127.0.0.1:3012\n'
printf 'Túnel SSH: ssh -N -L 3012:127.0.0.1:3012 %s\n' "$remote"
printf 'Domínio reservado: https://%s (DNS e TLS ainda precisam ser configurados).\n' "$domain"
