#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app_flutter" && pwd)"

# Carrega configurações locais, nunca versionadas.
if [[ -f "${project_dir}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${project_dir}/.env"
  set +a
fi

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

# Respeita a porta definida em backend/.env (default 3001 no repositorio).
# Sem isto o helper aponta para 3001 enquanto o backend sobe em outra porta.
backend_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../backend" && pwd)"
api_port="${PORT:-3001}"
if [[ -f "${backend_dir}/.env" ]]; then
  env_port="$(grep -E '^PORT=' "${backend_dir}/.env" | tail -n 1 | cut -d= -f2- | tr -d '[:space:]')"
  if [[ -n "${env_port}" ]]; then
    api_port="${env_port}"
  fi
fi

# Refaz o adb reverse exatamente na porta que o app vai usar (backend/.env),
# nao em 3001 fixo - assim o APK alcanca o backend local em qualquer porta.
if [[ "$device_type" != "1" && -n "$device_id" ]]; then
  if ! adb -s "$device_id" reverse "tcp:${api_port}" "tcp:${api_port}" >/dev/null 2>&1; then
    echo "AVISO: nao foi possivel fazer 'adb reverse tcp:${api_port}'. "\
"Verifique a conexao USB." >&2
  fi
fi

api_url="${API_BASE_URL:-http://${host_ip}:${api_port}/api/v1}"
ws_url="${WS_BASE_URL:-ws://${host_ip}:${api_port}/ws}"

if [[ -z "${MAPBOX_PUBLIC_TOKEN:-}" ]]; then
  echo "ERRO: exporte MAPBOX_PUBLIC_TOKEN antes de iniciar o Flutter." >&2
  exit 1
fi

# Flutter exige o identificador real quando o alvo é informado como
# "android" e há mais de um dispositivo disponível.
flutter_target_args=("$@")
for ((i = 0; i < ${#flutter_target_args[@]}; i++)); do
  if [[ "${flutter_target_args[$i]}" == "android" && -n "${device_id:-}" ]]; then
    flutter_target_args[$i]="${device_id}"
  fi
done

echo "Iniciando no ${target_label}: ${host_ip}"
echo "API: ${api_url}"
echo "Mapas: Mapbox"

cd "$project_dir"

flutter_args=(
  --dart-define="API_BASE_URL=${api_url}" \
  --dart-define="WS_BASE_URL=${ws_url}" \
  --dart-define="MAPBOX_PUBLIC_TOKEN=${MAPBOX_PUBLIC_TOKEN}"
)
exec flutter run "${flutter_args[@]}" "${flutter_target_args[@]}"
