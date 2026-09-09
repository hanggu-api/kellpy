# VeloDireto

Projeto isolado em `/home/irismar/uber`. Backend, frontend e mobile app independentes.

## Estrutura

```
/home/irismar/uber/
├── backend/          # API Node.js/TypeScript
├── frontend/         # React/TypeScript (web)
├── app_flutter/      # Flutter app principal (cliente e prestador)
├── mobile_app/       # Esqueleto experimental, não usado no fluxo atual
├── supabase/         # Configurações Supabase
├── docs/             # Documentação
└── package.json      # Workspace root
```

## Como rodar

```bash
# Backend
cd backend && npm install && npm run dev

# Frontend
cd frontend && npm install && npm run dev

# Mobile principal
cd app_flutter && flutter run

# Mobile local com API, WebSocket, IP e chave Maps resolvidos automaticamente
./tools/run_flutter_local.sh -d android

# Build web de release; exige GOOGLE_MAPS_API_KEY ou gcloud autenticado
./tools/build_flutter_web.sh
```

## Configuracao de chaves

As chaves nao ficam versionadas. Para Android, use `GOOGLE_MAPS_API_KEY` ou
`app_flutter/android/local.properties` com `maps.apiKey`. Para web, use uma
chave separada, restrita por HTTP referrer, em `GOOGLE_MAPS_API_KEY`. A chave
do backend deve permanecer somente no ambiente do backend.

## Nota

Este projeto é completamente isolado. Não há referências a `/home/irismar/101` ou qualquer outro projeto.
