#!/usr/bin/env bash
# Roda o app Flutter no celular conectado via USB usando a API de produção.
#
# Uso: ./tools/run_flutter_device.sh

set -euo pipefail

DEVICE_ID=$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')
if [[ -z "$DEVICE_ID" ]]; then
  echo "Nenhum dispositivo Android conectado via ADB." >&2
  exit 1
fi

exec "$(dirname "$0")/run_flutter_local.sh" -d "$DEVICE_ID"
