#!/usr/bin/env bash
# Roda o app Flutter no celular físico conectado via USB, apontando o backend
# para o IP da máquina na rede local (celular e PC precisam estar no mesmo Wi-Fi).
#
# Uso: ./tools/run_flutter_device.sh [IP_DO_PC]
#      Se o IP não for informado, é detectado automaticamente (interface Wi-Fi).

set -euo pipefail

DEVICE_IP_HOST="${1:-}"

if [[ -z "$DEVICE_IP_HOST" ]]; then
  DEVICE_IP_HOST=$(ip -4 addr show | awk '/inet 192\.168\./ {print $2; exit}' | cut -d/ -f1)
fi

if [[ -z "$DEVICE_IP_HOST" ]]; then
  echo "❌ Não encontrei o IP local (192.168.x.x). Informe manualmente:"
  echo "   ./tools/run_flutter_device.sh 192.168.1.7"
  exit 1
fi

# Device Android conectado via USB (o primeiro listado)
DEVICE_ID=$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')

echo "▶ Backend esperado em:  http://$DEVICE_IP_HOST:3001/api/v1"
echo "▶ WebSocket esperado:   ws://$DEVICE_IP_HOST:3001/ws"
echo "▶ Device:               ${DEVICE_ID:-nenhum (verifique o cabo USB)}"

cd "$(dirname "$0")/../app_flutter"

flutter run \
  -d "${DEVICE_ID:-}" \
  --dart-define=API_BASE_URL="http://$DEVICE_IP_HOST:3001/api/v1" \
  --dart-define=WS_BASE_URL="ws://$DEVICE_IP_HOST:3001/ws"
