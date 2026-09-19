#!/usr/bin/env bash
# Arranque PERSISTENTE del backend VeloDireto.
# Corre con setsid+nohup para que NO muera al cerrar la terminal (SIGHUP).
# Uso: bash tools/run_backend_persistent.sh
set -euo pipefail

export PORT="${PORT:-3001}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKEND_DIR="${ROOT}/backend"
LOG_FILE="${BACKEND_DIR}/logs/server.persistent.log"

# Si ya hay un backend escuchando, no lanzar otra instancia.
if command -v ss >/dev/null 2>&1 && ss -ltn "sport = :${PORT}" | tail -n +2 | grep -q LISTEN; then
  echo "Backend ya activo en la puerta ${PORT} (asi lo dejamos)."
  ss -tlnp | grep ":${PORT}" | head -1
  exit 0
fi

mkdir -p "${BACKEND_DIR}/logs"

echo "Compilando backend (tsc)..."
(cd "${ROOT}" && npm run build --workspace=backend)

echo "Lanzando backend persistente en la puerta ${PORT} -> log: ${LOG_FILE}"
cd "${BACKEND_DIR}"
setsid nohup node dist/server.js > "${LOG_FILE}" 2>&1 < /dev/null &
disown

# Esperar a que escuche.
for _ in $(seq 1 15); do
  if ss -ltn "sport = :${PORT}" | tail -n +2 | grep -q LISTEN; then
    echo "OK Backend en linea (puerta ${PORT})."
    ss -tlnp | grep ":${PORT}"
    exit 0
  fi
  sleep 1
done

echo "ADVERTENCIA: el backend no levanto en ${PORT}. Revisa: ${LOG_FILE}"
tail -20 "${LOG_FILE}"
exit 1
