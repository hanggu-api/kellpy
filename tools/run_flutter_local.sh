#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app_flutter" && pwd)"

# Carrega somente configurações auxiliares locais, como o token público do Mapbox.
if [[ -f "${project_dir}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${project_dir}/.env"
  set +a
fi

if [[ -z "${MAPBOX_PUBLIC_TOKEN:-}" ]]; then
  echo "ERRO: exporte MAPBOX_PUBLIC_TOKEN antes de iniciar o Flutter." >&2
  exit 1
fi

flutter_target_args=("$@")

echo "Iniciando Flutter conectado à API de produção."
echo "API: https://uber-backend.carrobomebarato.workers.dev/api/v1"
echo "Mapas: Mapbox"

cd "$project_dir"
exec flutter run \
  --dart-define="MAPBOX_PUBLIC_TOKEN=${MAPBOX_PUBLIC_TOKEN}" \
  --dart-define=API_BASE_URL=https://uber-backend.carrobomebarato.workers.dev/api/v1 \
  --dart-define=WS_BASE_URL=wss://uber-backend.carrobomebarato.workers.dev/ws \
  --dart-define=EDGE_API_BASE_URL=https://velodireto-store-autocomplete.carrobomebarato.workers.dev/api/v1 \
  "${flutter_target_args[@]}"
