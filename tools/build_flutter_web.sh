#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app_flutter" && pwd)"
cd "$project_dir"

if [[ "$#" -gt 0 ]]; then
  printf '%s\n' 'O app Flutter usa somente a API de produção; não informe outro ambiente.' >&2
  exit 2
fi
# Mapas: OpenStreetMap via flutter_map (custo zero, sem chave).
# Nenhuma chave do Google e injetada no HTML ou no app.

flutter build web --release \
  --output='build/web'

echo "Build web de produção pronto em ${project_dir}/build/web"
