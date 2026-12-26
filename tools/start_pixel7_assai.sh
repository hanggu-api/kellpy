#!/usr/bin/env bash
set -euo pipefail

emulator_bin="${HOME}/Android/Sdk/emulator/emulator"
avd_name="Pixel_7_API_36"
serial="emulator-5554"
console_port="5554"
latitude="-5.488973"
longitude="-47.473359"
log_file="${TMPDIR:-/tmp}/pixel_7_api_36_assai_emulator.log"

if ! command -v adb >/dev/null 2>&1; then
  echo "ERRO: adb não foi encontrado no PATH." >&2
  exit 1
fi

if [[ ! -x "${emulator_bin}" ]]; then
  echo "ERRO: emulador não encontrado em ${emulator_bin}." >&2
  exit 1
fi

if [[ "$(adb -s "${serial}" get-state 2>/dev/null || true)" == "device" ]]; then
  echo "ERRO: ${serial} já está em execução. Feche o AVD e rode este script novamente." >&2
  exit 1
fi

"${emulator_bin}" \
  -avd "${avd_name}" \
  -gpu auto \
  -no-location-ui \
  -port "${console_port}" \
  >"${log_file}" 2>&1 &
emulator_pid=$!

device_state=""
for _ in {1..180}; do
  if ! kill -0 "${emulator_pid}" 2>/dev/null; then
    echo "ERRO: o emulador encerrou durante a inicialização. Log: ${log_file}" >&2
    tail -n 40 "${log_file}" >&2
    exit 1
  fi

  device_state="$(adb -s "${serial}" get-state 2>/dev/null || true)"
  if [[ "${device_state}" == "device" ]]; then
    break
  fi
  sleep 1
done

if [[ "${device_state}" != "device" ]]; then
  echo "ERRO: o AVD não apareceu no ADB. Log: ${log_file}" >&2
  exit 1
fi

boot_completed=""
for _ in {1..180}; do
  boot_completed="$(adb -s "${serial}" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
  if [[ "${boot_completed}" == "1" ]]; then
    break
  fi
  sleep 1
done

if [[ "${boot_completed}" != "1" ]]; then
  echo "ERRO: o Android não concluiu a inicialização. Log: ${log_file}" >&2
  exit 1
fi

if ! adb -s "${serial}" shell cmd location providers add-test-provider gps \
  --requiresSatellite --supportsAltitude --supportsSpeed --supportsBearing; then
  echo "ERRO: não foi possível criar o provedor GPS de teste." >&2
  exit 1
fi

if ! adb -s "${serial}" shell cmd location providers set-test-provider-enabled gps true; then
  echo "ERRO: não foi possível ativar o provedor GPS de teste." >&2
  exit 1
fi

if ! adb -s "${serial}" shell cmd location providers set-test-provider-location gps \
  --location "${latitude},${longitude}" --accuracy 5; then
  echo "ERRO: não foi possível definir a localização do Assaí." >&2
  exit 1
fi

gps_report="$(adb -s "${serial}" shell dumpsys location |
  grep -F "last mock location=Location[gps ${latitude},${longitude}" |
  head -n 1 || true)"
if [[ -z "${gps_report}" ]]; then
  echo "ERRO: o GPS não confirmou as coordenadas esperadas." >&2
  echo "Esperado: ${latitude},${longitude}" >&2
  echo "Recebido: ${gps_report:-nenhuma posição GPS}" >&2
  exit 1
fi

echo "GPS do AVD configurado para Assaí Atacadista, Imperatriz-MA:"
echo "${gps_report}"
