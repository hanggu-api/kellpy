#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app_flutter" && pwd)"
cd "$project_dir"

if [[ "$#" -gt 1 ]]; then
  printf 'Uso: %s [production|staging]\n' "$0" >&2
  exit 2
fi

environment="${1:-production}"
case "$environment" in
  production)
    output_dir='build/web'
    api_base_url='https://uber-backend.carrobomebarato.workers.dev/api/v1'
    ws_base_url='wss://uber-backend.carrobomebarato.workers.dev/ws'
    edge_api_base_url='https://velodireto-store-autocomplete.carrobomebarato.workers.dev/api/v1'
    ;;
  staging)
    output_dir='build/web-staging'
    api_base_url='https://uber-backend-staging.carrobomebarato.workers.dev/api/v1'
    ws_base_url='wss://uber-backend-staging.carrobomebarato.workers.dev/ws'
    edge_api_base_url="$api_base_url"
    ;;
  *)
    printf 'Ambiente inválido: %s. Use production ou staging.\n' "$environment" >&2
    exit 2
    ;;
esac

rm -rf -- "$output_dir"

flutter build web --release \
  --output="$output_dir" \
  --dart-define="API_BASE_URL=$api_base_url" \
  --dart-define="WS_BASE_URL=$ws_base_url" \
  --dart-define="EDGE_API_BASE_URL=$edge_api_base_url"

node - "$output_dir" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');

const outputDir = process.argv[2];
const assetsDir = path.join(outputDir, 'assets');
const fontManifestPath = path.join(assetsDir, 'FontManifest.json');
const manifestPath = path.join(assetsDir, 'AssetManifest.bin.json');
const binaryManifestPath = path.join(assetsDir, 'AssetManifest.bin');
const splashPath = path.join(
  assetsDir,
  'assets',
  'branding',
  'flowai_splash_logo.png',
);

for (const file of [fontManifestPath, manifestPath, binaryManifestPath, splashPath]) {
  if (!fs.existsSync(file) || fs.statSync(file).size === 0) {
    throw new Error(`Flutter Web bundle is missing a required asset: ${file}`);
  }
}

if (!Array.isArray(JSON.parse(fs.readFileSync(fontManifestPath, 'utf8')))) {
  throw new Error('Flutter Web FontManifest.json has an invalid format.');
}
if (typeof JSON.parse(fs.readFileSync(manifestPath, 'utf8')) !== 'string') {
  throw new Error('Flutter Web AssetManifest.bin.json has an invalid format.');
}
NODE

echo "Build Flutter Web ($environment) pronto em ${project_dir}/${output_dir}"
