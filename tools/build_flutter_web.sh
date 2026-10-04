#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app_flutter" && pwd)"
cd "$project_dir"

production_api_url='https://api-flowai.101service.com.br/api/v1'
production_ws_url='wss://api-flowai.101service.com.br/ws'

if [[ -n "${API_BASE_URL:-}" && "$API_BASE_URL" != "$production_api_url" ]]; then
  printf '%s\n' 'Build Web de release aceita somente o backend de produção.' >&2
  exit 2
fi
if [[ -n "${WS_BASE_URL:-}" && "$WS_BASE_URL" != "$production_ws_url" ]]; then
  printf '%s\n' 'Build Web de release aceita somente o WebSocket de produção.' >&2
  exit 2
fi
API_BASE_URL="$production_api_url"
WS_BASE_URL="$production_ws_url"
# Mapas: OpenStreetMap via flutter_map (custo zero, sem chave).
# Nenhuma chave do Google e injetada no HTML ou no app.

flutter build web --release \
  --dart-define="API_BASE_URL=${API_BASE_URL}" \
  --dart-define="WS_BASE_URL=${WS_BASE_URL}"

echo "Build web pronto em ${project_dir}/build/web"
