#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
backend_dir="${repo_dir}/backend"
host="${STRIPE_SANDBOX_HOST:-104.251.211.12}"
ssh_user="${STRIPE_SANDBOX_SSH_USER:-root}"
port="${STRIPE_SANDBOX_LOCAL_PORT:-3012}"
api_url="http://127.0.0.1:${port}/api/v1"
tsx_cli="${repo_dir}/node_modules/tsx/dist/cli.mjs"
tunnel_pid=''
stripe_secret_key=''
webhook_secret=''

cleanup() {
  unset stripe_secret_key webhook_secret
  if [[ -n "$tunnel_pid" ]]; then
    kill "$tunnel_pid" 2>/dev/null || true
    wait "$tunnel_pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT

for tool in node curl ssh; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf 'Ferramenta obrigatória não encontrada: %s\n' "$tool" >&2
    exit 1
  fi
done
if [[ ! -f "$tsx_cli" ]]; then
  printf 'Não encontrei tsx no workspace: %s\n' "$tsx_cli" >&2
  exit 1
fi

remote_env="/opt/flowai-sandbox/deploy/vps/.env.sandbox"
if ! ssh -o BatchMode=yes -o ConnectTimeout=15 "${ssh_user}@${host}" "test -r '${remote_env}'"; then
  printf 'Não encontrei a configuração protegida da Stripe sandbox na VPS. Publique o sandbox antes dos testes.\n' >&2
  exit 1
fi
stripe_secret_key="$(ssh -o BatchMode=yes -o ConnectTimeout=15 "${ssh_user}@${host}" "sed -n 's/^STRIPE_SECRET_KEY=//p' '${remote_env}' | head -n 1")"
webhook_secret="$(ssh -o BatchMode=yes -o ConnectTimeout=15 "${ssh_user}@${host}" "sed -n 's/^STRIPE_WEBHOOK_SECRET=//p' '${remote_env}' | head -n 1")"
if [[ "$stripe_secret_key" != sk_test_* || "$webhook_secret" != whsec_* ]]; then
  printf 'A configuração Stripe sandbox salva na VPS está incompleta ou não é de teste.\n' >&2
  exit 1
fi
printf 'Usando a chave sk_test_ já armazenada no sandbox; nenhuma chave será solicitada ou exibida.\n'

if ! STRIPE_SANDBOX_KEY_TO_VERIFY="$stripe_secret_key" node -e '
  const key = process.env.STRIPE_SANDBOX_KEY_TO_VERIFY;
  fetch("https://api.stripe.com/v1/account", {
    headers: { Authorization: `Bearer ${key}` },
    signal: AbortSignal.timeout(15000),
  }).then(async (response) => {
    const result = await response.json();
    if (!response.ok || !result.id) {
      console.error(`Stripe recusou a chave (${response.status}).`);
      process.exitCode = 1;
    }
  }).catch((error) => {
    console.error(`Não foi possível validar a chave na Stripe (${error.name}).`);
    process.exitCode = 1;
  });
'; then
  printf 'A chave de teste não foi validada. Confira que copiou a chave secreta sk_test_ completa.\n' >&2
  exit 1
fi

ssh -o BatchMode=yes -o ConnectTimeout=15 -o ExitOnForwardFailure=yes \
  -N -L "127.0.0.1:${port}:127.0.0.1:${port}" "${ssh_user}@${host}" \
  >/dev/null 2>&1 &
tunnel_pid=$!

ready=false
for ((attempt = 0; attempt < 30; attempt++)); do
  if ! kill -0 "$tunnel_pid" 2>/dev/null; then
    printf 'O túnel SSH encerrou antes de ficar pronto.\n' >&2
    exit 1
  fi
  if curl -fsS --max-time 2 "${api_url%/api/v1}/" >/dev/null 2>&1; then
    ready=true
    break
  fi
  sleep 1
done
if [[ "$ready" != true ]]; then
  printf 'Não consegui alcançar o sandbox VPS pelo túnel SSH em %s.\n' "$api_url" >&2
  exit 1
fi

printf 'Sandbox VPS acessível por túnel SSH. As cobranças serão feitas somente na Stripe em modo de teste.\n'
cd "$backend_dir"
STRIPE_SANDBOX_E2E=true \
STRIPE_SANDBOX_CONFIRM_ISOLATED_ENV=true \
STRIPE_SANDBOX_API_URL="$api_url" \
STRIPE_SANDBOX_SECRET_KEY="$stripe_secret_key" \
STRIPE_SANDBOX_WEBHOOK_SECRET="$webhook_secret" \
node -r dotenv/config "$tsx_cli" scripts/stripe-sandbox-e2e.ts
