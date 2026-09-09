#!/usr/bin/env bash
set -euo pipefail

port="${PORT:-3001}"

# A API usa a chave server-side do Google Maps somente no processo do backend.
# Nunca copie essa chave para Flutter, AndroidManifest ou arquivos versionados.
gcloud_bin="${GCLOUD_BIN:-$HOME/google-cloud-sdk/bin/gcloud}"
if [[ -z "${GOOGLE_MAPS_API_KEY:-}" ]] && command -v gcloud >/dev/null 2>&1; then
  GOOGLE_MAPS_API_KEY="$(gcloud services api-keys get-key-string \
    a92e3cc0-89c5-4894-b731-42ca72736284 \
    --project=uber-clone-08p0ul --format='value(keyString)' --quiet 2>/dev/null || true)"
  export GOOGLE_MAPS_API_KEY
elif [[ -z "${GOOGLE_MAPS_API_KEY:-}" ]] && [[ -x "$gcloud_bin" ]]; then
  GOOGLE_MAPS_API_KEY="$($gcloud_bin services api-keys get-key-string \
    a92e3cc0-89c5-4894-b731-42ca72736284 \
    --project=uber-clone-08p0ul --format='value(keyString)' --quiet 2>/dev/null || true)"
  export GOOGLE_MAPS_API_KEY
fi

if command -v ss >/dev/null 2>&1 && ss -ltn "sport = :${port}" | tail -n +2 | grep -q LISTEN; then
  echo "Backend ja esta ativo na porta ${port}; nenhuma segunda instancia foi iniciada."
  exit 0
fi

if command -v lsof >/dev/null 2>&1 && lsof -iTCP:"${port}" -sTCP:LISTEN -t >/dev/null 2>&1; then
  echo "Backend ja esta ativo na porta ${port}; nenhuma segunda instancia foi iniciada."
  exit 0
fi

exec tsx watch src/server.ts
