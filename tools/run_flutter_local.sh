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

# --- Chave do Google Maps ---
# Usa a chave específica de cada plataforma, gerenciada no GCP:
#   - Android: uber-clone-android (Maps SDK for Android + geo APIs)
#   - Web:     uber-clone-web     (Maps JavaScript API + geo APIs)
gcloud_bin="${GCLOUD_BIN:-$HOME/google-cloud-sdk/bin/gcloud}"

if [[ "$is_web" == "true" ]]; then
  maps_key_id="40600878-1a66-4a28-9530-5f6ed49a625f"
  fallback_file="$project_dir/web/index.html"
  platform_label="Web"
else
  maps_key_id="b6bb0c62-36d7-4b20-9e99-9358528d0caa"
  fallback_file="$project_dir/android/local.properties"
  platform_label="Android"
fi

maps_key=""

# 1) Tenta buscar a chave via gcloud
if [[ -x "$gcloud_bin" ]]; then
  maps_key="$($gcloud_bin services api-keys get-key-string "$maps_key_id" --project=uber-clone-08p0ul --format='value(keyString)' --quiet 2>/dev/null || true)"
fi

# 2) Fallback: lê da configuração da plataforma
if [[ -z "$maps_key" && -f "$fallback_file" ]]; then
  if [[ "$is_web" == "true" ]]; then
    maps_key="$(grep -oE 'key=AIzaSy[A-Za-z0-9_-]+' "$fallback_file" | head -1 | cut -d= -f2 || true)"
  else
    maps_key="$(awk -F'=' '/^maps\.apiKey=/{print $2; exit}' "$fallback_file" 2>/dev/null || true)"
  fi
fi

echo "Iniciando no ${target_label}: ${host_ip}"
echo "API: ${api_url}"
if [[ -n "$maps_key" ]]; then
  echo "Google Maps: chave ${platform_label} restrita carregada"
else
  echo "Google Maps: chave não encontrada; usando mapa local de demonstração"
fi

cd "$project_dir"

# Exporta como variável de ambiente para que build.gradle.kts a leia via
# System.getenv("GOOGLE_MAPS_API_KEY") ao injetar no AndroidManifest.
if [[ -n "$maps_key" ]]; then
  export GOOGLE_MAPS_API_KEY="$maps_key"
fi

flutter_args=(
  --dart-define="API_BASE_URL=${api_url}" \
  --dart-define="WS_BASE_URL=${ws_url}"
)
if [[ -n "$maps_key" ]]; then
  flutter_args+=("--dart-define=GOOGLE_MAPS_API_KEY=${maps_key}")
fi
exec flutter run "${flutter_args[@]}" "$@"
