#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app_flutter" && pwd)"

# Detecta target: Chrome/Web vs Android (ex: ./run_flutter_local.sh -d chrome)
is_web=false
for arg in "$@"; do
  case "$arg" in
    *chrome*) is_web=true ;;
  esac
done

# --- Resolução de host/IP ---
if [[ "$is_web" == "true" ]]; then
  # Chrome roda no mesmo host → usa localhost (porta 3001 do backend local)
  host_ip="localhost"
  target_label="Chrome (Web)"
else
  # Android: emulador (10.0.2.2) ou dispositivo físico (IP LAN)
  device_id=""
  device_type=""
  if command -v adb >/dev/null 2>&1; then
    device_id="$(adb devices | awk '$2 == "device" { print $1; exit }')"
    if [[ -n "$device_id" ]]; then
      device_type="$(adb -s "$device_id" shell getprop ro.kernel.qemu 2>/dev/null | tr -d '\r')"
    fi
  fi
  if [[ "$device_type" == "1" ]]; then
    host_ip="10.0.2.2"
    target_label="emulador Android"
  elif [[ -n "$device_id" ]] && adb -s "$device_id" reverse tcp:3001 tcp:3001 >/dev/null 2>&1; then
    # USB devices can reach the host reliably through adb reverse, without
    # depending on the current Wi-Fi address or firewall configuration.
    host_ip="127.0.0.1"
    target_label="dispositivo Android via adb reverse"
  else
    host_ip="$(ip route get 1.1.1.1 2>/dev/null | awk 'match($0, /src ([0-9.]+)/, a) { print a[1]; exit }')"
    if [[ -z "$host_ip" ]]; then
      host_ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
    fi
    target_label="dispositivo Android"
  fi
fi

if [[ -z "$host_ip" ]]; then
  echo "Nao foi possivel descobrir o IP local do computador." >&2
  exit 1
fi

api_url="http://${host_ip}:3001/api/v1"
ws_url="ws://${host_ip}:3001/ws"

# --- Mapas: OpenStreetMap via flutter_map (custo zero, sem chave) ---
# Busca de enderecos e rotas passam pelo backend (/geo/*, provedor OSM/OSRM).
# Nenhuma chave do Google e necessaria para rodar o app localmente.

echo "Iniciando no ${target_label}: ${host_ip}"
echo "API: ${api_url}"
echo "Mapas: OpenStreetMap (sem chave)"

cd "$project_dir"

flutter_args=(
  --dart-define="API_BASE_URL=${api_url}" \
  --dart-define="WS_BASE_URL=${ws_url}"
)
exec flutter run "${flutter_args[@]}" "$@"
