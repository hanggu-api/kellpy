#!/usr/bin/env bash
set -euo pipefail

port="${PORT:-3001}"

# Mapas: OpenStreetMap/OSRM por padrao (custo zero, sem chave).
# O backend so usa Google Maps (pago) se MAPS_PROVIDER=google + GOOGLE_MAPS_API_KEY.
# Nao buscar chave do Google automaticamente: evita custo acidental.
# Para legado Google, exporte manualmente:
#   export MAPS_PROVIDER=google GOOGLE_MAPS_API_KEY=...
if [[ "${MAPS_PROVIDER:-osm}" == "google" && -z "${GOOGLE_MAPS_API_KEY:-}" ]]; then
  echo "AVISO: MAPS_PROVIDER=google sem GOOGLE_MAPS_API_KEY; rotas pagas falharao." >&2
  echo "Use MAPS_PROVIDER=osm (padrao, custo zero) ou exporte GOOGLE_MAPS_API_KEY." >&2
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
