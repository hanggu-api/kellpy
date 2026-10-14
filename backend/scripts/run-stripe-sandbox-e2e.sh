#!/usr/bin/env bash
set -Eeuo pipefail

backend_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$backend_dir"

database_url='postgresql://uber:uber_dev_password@127.0.0.1:5433/uber_stripe_sandbox?schema=public'
env_file="$backend_dir/.env.stripe-sandbox.local"
log_file="$backend_dir/logs/stripe-sandbox-backend.log"
tsx_cli="$backend_dir/../node_modules/tsx/dist/cli.mjs"
backend_pid=''

cleanup() {
  if [[ -n "$backend_pid" ]]; then
    kill "$backend_pid" 2>/dev/null || true
    wait "$backend_pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT

for tool in stripe node npm curl; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf 'Ferramenta obrigatória não encontrada: %s\n' "$tool" >&2
    exit 1
  fi
done
if [[ ! -f "$tsx_cli" ]]; then
  printf 'Não encontrei tsx no workspace: %s\n' "$tsx_cli" >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1 ||
  ! docker exec uber-db pg_isready -U uber -d uber_stripe_sandbox >/dev/null 2>&1; then
  printf 'O PostgreSQL local uber-db não está pronto com o banco uber_stripe_sandbox.\n' >&2
  exit 1
fi

if command -v ss >/dev/null 2>&1 && ss -H -ltn 'sport = :3002' | grep -q .; then
  printf 'A porta 3002 já está ocupada. Feche o processo local e tente novamente.\n' >&2
  exit 1
fi

get_test_key_account_id() {
  STRIPE_SANDBOX_KEY_TO_VERIFY="$stripe_secret_key" node -e '
    const key = process.env.STRIPE_SANDBOX_KEY_TO_VERIFY;
    fetch("https://api.stripe.com/v1/account", {
      headers: { Authorization: `Bearer ${key}` },
    }).then(async (response) => {
      const account = await response.json();
      if (!response.ok || !account.id) process.exit(2);
      process.stdout.write(account.id);
    }).catch(() => process.exit(2));
  '
}

stripe_secret_key=''
if [[ -f "$env_file" ]]; then
  stripe_secret_key="$(sed -n 's/^STRIPE_SECRET_KEY=//p' "$env_file" | head -n 1)"
fi
while true; do
  if [[ "$stripe_secret_key" == sk_test_* ]]; then
    key_account_id="$(get_test_key_account_id || true)"
    if [[ -n "$key_account_id" ]]; then
      stripe_account_id="$key_account_id"
      break
    fi
    printf 'A chave salva não foi validada como uma chave sk_test_ ativa.\n' >&2
  fi
  stripe_secret_key=''
  read -r -s -p 'Cole a chave sk_test_ da sandbox (não será exibida): ' stripe_secret_key
  printf '\n'
  case "$stripe_secret_key" in
    sk_test_*) ;;
    *)
      printf 'A chave deve começar com sk_test_. Nenhuma configuração foi gravada.\n' >&2
      exit 1
      ;;
  esac
done

printf 'Usando exclusivamente a conta Stripe da chave de teste: %s\n' "${stripe_account_id:-não identificada}"
webhook_secret="$(STRIPE_API_KEY="$stripe_secret_key" stripe listen --print-secret 2>/dev/null)"
case "$webhook_secret" in
  whsec_*) ;;
  *)
    printf 'Não foi possível obter um segredo webhook da Stripe CLI.\n' >&2
    exit 1
    ;;
esac

umask 077
{
  printf '%s\n' \
    'NODE_ENV=development' \
    'PORT=3002' \
    "DATABASE_URL=$database_url" \
    "DIRECT_URL=$database_url" \
    'JWT_SECRET=stripe-sandbox-local-only-change-after-testing' \
    "STRIPE_SECRET_KEY=$stripe_secret_key" \
    "STRIPE_WEBHOOK_SECRET=$webhook_secret" \
    'STRIPE_PIX_ENABLED=true' \
    'STRIPE_PAYOUTS_ENABLED=true' \
    'STRIPE_LIVE_PAYOUTS_ENABLED=false' \
    'STRIPE_APPLICATION_FEE_CENTS=50' \
    'STRIPE_CONNECT_RETURN_URL=https://example.com/stripe-sandbox/connect-return' \
    'STRIPE_CONNECT_REFRESH_URL=https://example.com/stripe-sandbox/connect-refresh'
} >"$env_file"
chmod 600 "$env_file"
unset stripe_account_id

DATABASE_URL="$database_url" DIRECT_URL="$database_url" \
  npx prisma migrate deploy --schema=prisma/schema.prisma

mkdir -p "$backend_dir/logs"
DOTENV_CONFIG_PATH="$env_file" node -r dotenv/config \
  "$tsx_cli" src/server.ts >>"$log_file" 2>&1 &
backend_pid=$!

ready=false
for ((attempt = 0; attempt < 30; attempt++)); do
  if ! kill -0 "$backend_pid" 2>/dev/null; then
    printf 'O backend sandbox encerrou durante a inicialização. Últimas linhas do log:\n' >&2
    tail -n 40 "$log_file" >&2 || true
    exit 1
  fi
  if curl -fsS http://127.0.0.1:3002/ >/dev/null 2>&1; then
    ready=true
    break
  fi
  sleep 1
done

if [[ "$ready" != true ]]; then
  printf 'O backend sandbox não ficou pronto. Últimas linhas do log:\n' >&2
  tail -n 40 "$log_file" >&2 || true
  exit 1
fi

printf 'Backend sandbox local pronto em http://127.0.0.1:3002; dados isolados em uber_stripe_sandbox.\n'
STRIPE_SANDBOX_E2E=true \
STRIPE_SANDBOX_CONFIRM_ISOLATED_ENV=true \
STRIPE_SANDBOX_API_URL=http://127.0.0.1:3002/api/v1 \
STRIPE_SANDBOX_SECRET_KEY="$stripe_secret_key" \
STRIPE_SANDBOX_WEBHOOK_SECRET="$webhook_secret" \
DOTENV_CONFIG_PATH="$env_file" \
  node -r dotenv/config "$tsx_cli" scripts/stripe-sandbox-e2e.ts
