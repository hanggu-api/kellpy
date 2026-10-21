#!/usr/bin/env bash
set -euo pipefail

readonly remote="${1:-root@104.251.211.12}"
readonly live_dir="/opt/flowai-backend"
readonly env_file="${live_dir}/deploy/vps/.env"
readonly api_origin="https://api-flowai.101service.com.br"
readonly point_callback="${api_origin}/api/v1/payments/mercadopago-point/provider/callback"
readonly point_webhook="${api_origin}/api/v1/payments/mercadopago-point/webhook"

if [[ ! -r /dev/tty || ! -w /dev/tty ]]; then
  echo "Execute este script em um terminal interativo." >&2
  exit 1
fi
for command in ssh scp base64 openssl; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "Comando necessário não encontrado: ${command}" >&2
    exit 1
  fi
done

point_environment=""
client_id=""
client_secret=""
webhook_secret=""
payload_file=""
remote_payload=""

cleanup() {
  if [[ -n "${payload_file}" ]]; then
    rm -f -- "${payload_file}"
  fi
  if [[ -n "${remote_payload}" ]]; then
    ssh -T "$remote" "rm -f -- '${remote_payload}'" >/dev/null 2>&1 || true
  fi
  unset client_secret webhook_secret
}
trap cleanup EXIT

printf 'Configuração do Mercado Pago Point para %s\n' "$remote" >/dev/tty
printf 'Ambiente Point [production/sandbox] (padrão: production): ' >/dev/tty
IFS= read -r point_environment </dev/tty
point_environment="${point_environment#"${point_environment%%[![:space:]]*}"}"
point_environment="${point_environment%"${point_environment##*[![:space:]]}"}"
point_environment="${point_environment:-production}"
if [[ "$point_environment" != "production" && "$point_environment" != "sandbox" ]]; then
  echo "O ambiente deve ser production ou sandbox." >&2
  exit 1
fi
printf 'Client ID: ' >/dev/tty
IFS= read -r client_id </dev/tty
printf 'Client Secret (entrada oculta): ' >/dev/tty
IFS= read -r -s client_secret </dev/tty
printf '\nSegredo de assinatura do webhook (entrada oculta): ' >/dev/tty
IFS= read -r -s webhook_secret </dev/tty
printf '\n' >/dev/tty

if [[ -z "$client_id" || -z "$client_secret" || -z "$webhook_secret" ]]; then
  echo "Client ID, Client Secret e segredo do webhook são obrigatórios." >&2
  exit 1
fi
if [[ "$client_id" == *$'\n'* || "$client_secret" == *$'\n'* || "$webhook_secret" == *$'\n'* ]]; then
  echo "Os valores não podem conter quebras de linha." >&2
  exit 1
fi

encryption_key="$(openssl rand -hex 32)"
payload_file="$(mktemp)"
chmod 600 "$payload_file"

append_encoded() {
  local key="$1"
  local value="$2"
  printf '%s\t%s\n' "$key" "$(printf '%s' "$value" | base64 -w 0)" >>"$payload_file"
}

append_encoded MERCADOPAGO_POINT_ENVIRONMENT "$point_environment"
append_encoded MERCADOPAGO_POINT_CLIENT_ID "$client_id"
append_encoded MERCADOPAGO_POINT_CLIENT_SECRET "$client_secret"
append_encoded MERCADOPAGO_POINT_REDIRECT_URI "$point_callback"
append_encoded MERCADOPAGO_POINT_WEBHOOK_SECRET "$webhook_secret"
append_encoded MERCADOPAGO_POINT_WEBHOOK_URL "$point_webhook"

unset client_id client_secret webhook_secret

printf '\nA API usará estes endpoints públicos:\n  Ambiente:        %s\n  OAuth callback:  %s\n  Webhook:         %s\n' \
  "$point_environment" "$point_callback" "$point_webhook" >/dev/tty
printf 'Digite APLICAR para atualizar a VPS e recriar somente o serviço da API: ' >/dev/tty
IFS= read -r confirmation </dev/tty
if [[ "${confirmation^^}" != "APLICAR" ]]; then
  echo "Operação cancelada."
  exit 0
fi

remote_payload="/tmp/flowai-mp-point-$(openssl rand -hex 16).payload"
scp -q -- "$payload_file" "${remote}:${remote_payload}"

ssh -T "$remote" bash -s -- "$live_dir" "$remote_payload" <<'REMOTE_SCRIPT'
set -euo pipefail

live_dir="$1"
payload_file="$2"
env_file="${live_dir}/deploy/vps/.env"
compose_dir="${live_dir}/deploy/vps"
timestamp="$(date +%Y%m%d-%H%M%S)"
backup_file="${live_dir}/backups/mercadopago-env-${timestamp}"
new_env="$(mktemp "${compose_dir}/.env-update.XXXXXX")"
cleanup_remote() {
  rm -f -- "$payload_file" "$new_env"
}
trap cleanup_remote EXIT

if [[ ! -f "$env_file" || ! -s "$payload_file" ]]; then
  echo "Arquivo de ambiente ou pacote de configuração ausente." >&2
  exit 1
fi
mkdir -p "${live_dir}/backups"
chmod 700 "${live_dir}/backups"
chmod 600 "$payload_file"

encryption_key="$(sed -n 's/^MERCADOPAGO_ENCRYPTION_KEY=//p' "$env_file" | tail -n 1)"
if [[ ! "$encryption_key" =~ ^[a-fA-F0-9]{64}$ ]]; then
  echo "MERCADOPAGO_ENCRYPTION_KEY ausente ou inválida; não será criada uma nova chave, pois isso impediria a leitura dos tokens salvos." >&2
  exit 1
fi
unset encryption_key

keys_pattern='^(MERCADOPAGO_POINT_ENVIRONMENT|MERCADOPAGO_POINT_CLIENT_ID|MERCADOPAGO_POINT_CLIENT_SECRET|MERCADOPAGO_POINT_REDIRECT_URI|MERCADOPAGO_POINT_WEBHOOK_SECRET|MERCADOPAGO_POINT_WEBHOOK_URL)='

if grep -Ev "$keys_pattern" "$env_file" >"$new_env"; then
  :
else
  grep_status=$?
  if [[ "$grep_status" -ne 1 ]]; then
    exit "$grep_status"
  fi
fi

declare -A allowed_keys=(
  [MERCADOPAGO_POINT_ENVIRONMENT]=1
  [MERCADOPAGO_POINT_CLIENT_ID]=1
  [MERCADOPAGO_POINT_CLIENT_SECRET]=1
  [MERCADOPAGO_POINT_REDIRECT_URI]=1
  [MERCADOPAGO_POINT_WEBHOOK_SECRET]=1
  [MERCADOPAGO_POINT_WEBHOOK_URL]=1
)
declare -A seen_keys=()
while IFS=$'\t' read -r key encoded_value; do
  if [[ -z "$key" || -z "${allowed_keys[$key]+yes}" || -z "$encoded_value" ]]; then
    echo "Pacote de configuração inválido." >&2
    exit 1
  fi
  if [[ -n "${seen_keys[$key]+yes}" ]]; then
    echo "Pacote contém uma chave duplicada." >&2
    exit 1
  fi
  seen_keys["$key"]=1
  value="$(printf '%s' "$encoded_value" | base64 -d)"
  printf '%s=%s\n' "$key" "$value" >>"$new_env"
  unset value
done <"$payload_file"

for key in \
  MERCADOPAGO_POINT_ENVIRONMENT \
  MERCADOPAGO_POINT_CLIENT_ID \
  MERCADOPAGO_POINT_CLIENT_SECRET \
  MERCADOPAGO_POINT_REDIRECT_URI \
  MERCADOPAGO_POINT_WEBHOOK_SECRET \
  MERCADOPAGO_POINT_WEBHOOK_URL; do
  if [[ -z "${seen_keys[$key]+yes}" ]]; then
    echo "Falta uma configuração obrigatória." >&2
    exit 1
  fi
done

cp -p -- "$env_file" "$backup_file"
chmod 600 "$backup_file"
chmod 600 "$new_env"
mv -f -- "$new_env" "$env_file"

cd "$compose_dir"
docker compose up -d --no-deps --force-recreate api

api_port="$(docker compose port api 3001 | sed 's/.*://')"
healthy=false
for attempt in $(seq 1 30); do
  if curl --fail --silent --show-error "http://127.0.0.1:${api_port}/" >/dev/null 2>&1; then
    healthy=true
    break
  fi
  sleep 2
done

if [[ "$healthy" != true ]]; then
  echo "A API não ficou saudável. Restaurando o .env anterior." >&2
  cp -p -- "$backup_file" "$env_file"
  docker compose up -d --no-deps --force-recreate api
  exit 1
fi

echo "Configuração salva com backup protegido em ${backup_file}."
curl --fail --silent --show-error "http://127.0.0.1:${api_port}/"
REMOTE_SCRIPT

echo
echo "Configuração do Mercado Pago salva e API saudável."
