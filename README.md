# Flowai

Aplicativo de mobilidade local (cliente e prestador) em Flutter — mapas
OpenStreetMap via `flutter_map` (custo zero, sem chave), backend próprio em
`/home/irismar/uber/backend`.

## Estrutura

```
/home/irismar/uber/
├── backend/          # Cloudflare Worker API (TypeScript)
├── frontend/         # React/TypeScript (web)
├── app_flutter/      # Flutter app principal (cliente e prestador)
├── mobile_app/       # Esqueleto experimental, não usado no fluxo atual
├── docs/             # Documentação (ver [docs/API.md](docs/API.md) para a referência completa da API)
└── package.json      # Workspace root
```

## Como rodar

```bash
# Cloudflare Worker local para desenvolvimento do backend
cd backend && npm install && npm run dev

# Frontend
cd frontend && npm install && npm run dev

# Flutter Web em debug usa staging por padrão
cd app_flutter && flutter run -d chrome

# Android físico via USB ou emulador, usando staging em debug.
cd app_flutter && flutter run -d android

# Atalho para iniciar no primeiro aparelho conectado via USB, também em staging.
./tools/run_flutter_local.sh -d android

# Build Web de produção (valida os manifests e assets antes de publicar).
./tools/build_flutter_web.sh

# Build Web de staging, isolado em app_flutter/build/web-staging.
./tools/build_flutter_web.sh staging
```

## Build de loja (Android)

```bash
# Debug (sem assinatura): funciona em qualquer maquina
cd app_flutter && flutter build apk --debug

# Release assinado: exige android/key.properties (NAO versionado) +
# keystore local. Usa a API de produção.
flutter build appbundle --release
```

## Configuracao de chaves

Nenhuma chave de mapas fica versionada: o app usa tiles OpenStreetMap via
`flutter_map` (sem chave) e a busca de enderecos/rotas passa pelo backend
(`MAPS_PROVIDER=osm`, padrao OSM/OSRM custo zero). A chave `key.properties` e
o keystore de assinatura Android ficam somente na maquina de release.

## Nota

Este projeto é completamente isolado. Não há referências a `/home/irismar/101` ou qualquer outro projeto.
