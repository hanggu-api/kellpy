#!/usr/bin/env bash
set -euo pipefail

# A porta real vem de backend/.env (carregado pelo dotenv/tsx); 3001 e' apenas
# o fallback quando o .env nao define PORT.
port="${PORT:-$(grep -E '^PORT=' "$(dirname "${BASH_SOURCE[0]}")/../backend/.env" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d '[:space:]')}"
port="${port:-3001}"
backend_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../backend" && pwd)"
cd "$backend_dir"

follow_logs() {
  echo "A porta ${port} ja esta em uso. Acompanhando os logs deste backend ao vivo."
  echo "Arquivo: ${backend_dir}/logs/combined.log"
  echo "Ctrl+C encerra a visualizacao; o servidor existente continua rodando."
  echo "Este modo acompanha a instancia existente; nao ativa recarga automatica de codigo."
  mkdir -p logs
  exec tail -n 30 -F logs/combined.log
}

# Mapbox e carregado pelo backend/.env via dotenv.
if ! grep -q '^MAPBOX_ACCESS_TOKEN=pk\.' .env 2>/dev/null && [[ -z "${MAPBOX_ACCESS_TOKEN:-}" ]]; then
  echo "ERRO: MAPBOX_ACCESS_TOKEN não configurado em backend/.env ou no ambiente." >&2
  exit 1
fi

if command -v ss >/dev/null 2>&1 && ss -ltn "sport = :${port}" | tail -n +2 | grep -q LISTEN; then
  follow_logs
fi

if command -v lsof >/dev/null 2>&1 && lsof -iTCP:"${port}" -sTCP:LISTEN -t >/dev/null 2>&1; then
  follow_logs
fi

echo "Iniciando backend com recarga automatica. Requisicoes e erros aparecerao neste terminal."
exec tsx watch src/server.ts
