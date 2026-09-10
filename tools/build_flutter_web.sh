#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app_flutter" && pwd)"
cd "$project_dir"

api_base_url="${API_BASE_URL:-http://localhost:3001/api/v1}"
api_origin="${api_base_url%/api/v1}"
ws_base_url="${WS_BASE_URL:-${api_origin/http:/ws:}/ws}"

# Mapas: OpenStreetMap via flutter_map (custo zero, sem chave).
# Nenhuma chave do Google e injetada no HTML ou no app.

flutter build web \
  --dart-define="API_BASE_URL=${api_base_url}" \
  --dart-define="WS_BASE_URL=${ws_base_url}"

echo "Build web pronto em ${project_dir}/build/web"
