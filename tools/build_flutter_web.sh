#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app_flutter" && pwd)"
cd "$project_dir"

api_base_url="${API_BASE_URL:-http://localhost:3001/api/v1}"
api_origin="${api_base_url%/api/v1}"
ws_base_url="${WS_BASE_URL:-${api_origin/http:/ws:}/ws}"
maps_key="${GOOGLE_MAPS_API_KEY:-}"
gcloud_bin="${GCLOUD_BIN:-$HOME/google-cloud-sdk/bin/gcloud}"

if [[ -z "$maps_key" && -x "$gcloud_bin" ]]; then
  maps_key="$($gcloud_bin services api-keys get-key-string \
    40600878-1a66-4a28-9530-5f6ed49a625f \
    --project=uber-clone-08p0ul --format='value(keyString)' --quiet 2>/dev/null || true)"
fi

if [[ -z "$maps_key" ]]; then
  echo "GOOGLE_MAPS_API_KEY nao encontrada. Use uma chave web restrita por HTTP referrer." >&2
  exit 1
fi

flutter build web \
  --dart-define="API_BASE_URL=${api_base_url}" \
  --dart-define="WS_BASE_URL=${ws_base_url}" \
  --dart-define="GOOGLE_MAPS_API_KEY=${maps_key}"

# A chave web precisa estar no navegador, mas fica restrita por dominio no GCP.
# A fonte permanece sem segredo e somente o artefato de deploy recebe a chave.
python3 - "$project_dir/build/web/index.html" "$maps_key" <<'PY'
from pathlib import Path
import sys

index = Path(sys.argv[1])
key = sys.argv[2].replace('&', '&amp;').replace('"', '&quot;')
html = index.read_text()
script = f'  <script src="https://maps.googleapis.com/maps/api/js?key={key}&libraries=places"></script>\n'
marker = '  <script src="flutter_bootstrap.js" async></script>'
if marker not in html:
    raise SystemExit('flutter_bootstrap.js marker nao encontrado')
index.write_text(html.replace(marker, script + marker, 1))
PY

echo "Build web pronto em ${project_dir}/build/web"
