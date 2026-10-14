# Flowai

Aplicativo de mobilidade local (cliente e prestador) em Flutter — mapas
OpenStreetMap via `flutter_map` (custo zero, sem chave), backend próprio em
`/home/irismar/uber/backend`.

## Estrutura

```
/home/irismar/uber/
├── backend/          # API Node.js/TypeScript
├── frontend/         # React/TypeScript (web)
├── app_flutter/      # Flutter app principal (cliente e prestador)
├── mobile_app/       # Esqueleto experimental, não usado no fluxo atual
├── docs/             # Documentação (ver [docs/API.md](docs/API.md) para a referência completa da API)
└── package.json      # Workspace root
```

## Como rodar

```bash
# Backend
cd backend && npm install && npm run dev

# Frontend
cd frontend && npm install && npm run dev

# Flutter Web usando a API pública por padrão
cd app_flutter && flutter run -d chrome

# Android físico via USB ou emulador, usando a API pública por padrão.
# Login, cadastros e viagens gravam no banco associado à API pública;
# pagamentos disponíveis dependem da configuração do backend.
cd app_flutter && flutter run -d android

# Android físico via USB ou emulador, usando backend local
# O helper configura o host/adb reverse; backend/.env precisa estar configurado.
./tools/run_flutter_local.sh -d android

# Sandbox isolado é opt-in e exige os dois endpoints:
cd app_flutter && flutter run -d android \
  --dart-define=SANDBOX_MODE=true \
  --dart-define=API_BASE_URL=https://sandbox-api-flowai.101service.com.br/api/v1 \
  --dart-define=WS_BASE_URL=wss://sandbox-api-flowai.101service.com.br/ws

# Para desenvolvimento com backend local, use o helper dedicado:
# ./tools/run_flutter_local.sh -d chrome
# ./tools/run_flutter_local.sh -d android

# Build web de release (sempre usa a API da VPS)
./tools/build_flutter_web.sh
```

## Build de loja (Android)

```bash
# Debug (sem assinatura): funciona em qualquer maquina
cd app_flutter && flutter build apk --debug

# Release assinado: exige android/key.properties (NAO versionado) +
# keystore local. O backend de produção é fixado pelo app.
flutter build appbundle --release
```

## Configuracao de chaves

Nenhuma chave de mapas fica versionada: o app usa tiles OpenStreetMap via
`flutter_map` (sem chave) e a busca de enderecos/rotas passa pelo backend
(`MAPS_PROVIDER=osm`, padrao OSM/OSRM custo zero). A chave `key.properties` e
o keystore de assinatura Android ficam somente na maquina de release.

## Nota

Este projeto é completamente isolado. Não há referências a `/home/irismar/101` ou qualquer outro projeto.
