# Plano de Lançamento — Flowai/Killpy por Módulos

**Objetivo:** Deixar o app 100% funcional, módulo por módulo, na ordem:
motorista → food → farmácia → locais → beleza → prestadores de serviço → demais
locais com vitrine.

**Stack:** Flutter (app_flutter) + Cloudflare Workers/D1/R2.
Emulador Pixel 5 (Android 13) já rodando em `emulator-5554`.

---

## Estado atual (leitura linha por linha concluída)

### Motorista / corridas — substancialmente completo
- `app_flutter/lib/screens/client/client_home.dart`: origem/destino, rota, cotação
  de tarifa, pagamento (dinheiro, MP Point, cartão Stripe), rastreio, cancelamento.
- `app_flutter/lib/providers/service_provider.dart`: criar serviço, atualizar status,
  pagamento, avaliação, checkout Stripe, cartões salvos.
- `backend/src/routes/services.ts`: ciclo de vida completo, despacho, ofertas,
  negociação, pagamento, outbox de eventos.
- Provider: `provider_home.dart`, atualização de localização, disponibilidade.
- Verificação: `client_verification_screen.dart`, `provider_verification_screen.dart`.

### Food (comida) — substancialmente completo
- `app_flutter/lib/screens/client/food_screen.dart`: lugares de comida próximos,
  categorias, busca.
- `app_flutter/lib/services/food_service.dart`: chama `/food/nearby`.
- `backend/src/routes/food.ts`: `GET /food/nearby`, `GET /food/:id`.
- Modelos: `Store`, `StoreProduct`, `StoreCategory`, `StoreOrder`.

### Farmácia — substancialmente completo
- `app_flutter/lib/screens/client/pharmacy_screen.dart`: farmácias próximas, busca de
  remédios, carrinho.
- `backend/src/routes/pharmacies.ts`: nearby, medicines, medicines/:id/nearby, :id.
- Modelos: `Medicine`, `Pharmacy`, `PharmacyStock`.

### Locais (explore) — substancialmente completo
- `app_flutter/lib/screens/client/client_explore_screen.dart`: categorias (Todos,
  Farmácias, Mercados, Restaurantes, Beleza e estética, Pet Shops, Saúde, Comércios,
  Postos).
- `app_flutter/lib/services/store_service.dart`: searchStores, searchExplorePlaces,
  searchNearbyStores.
- Backend: `places.ts`, `stores.ts`, `layout.ts` (SDUI).

### Beleza — categoria existe, mas SEM tela/módulo dedicado
- Categoria `'beauty'` existe em `client_explore_screen.dart:332` e
  `place_category_translation.dart:110`, mas não há tela de beleza, agendamento de
  horário, serviços de beleza nem fluxo de profissional de beleza.

### Prestadores de serviço — telas existem, fluxo de orçamento parcial
- `provider_home.dart`, `provider_profile.dart`, `provider_store_dashboard_screen.dart`,
  `provider_point_charge.dart`, `connect_onboarding_screen.dart`.
- `StoreServiceRequestPage` com `requestType: 'QUOTE'` existe
  (`client_explore_screen.dart:151`).
- Backend: `stores.ts`, `services.ts`, `providerOnboarding.ts`.

### Demais locais com vitrine — existe
- Modelo `Store` com products, categories, services, professionals, availability,
  appointments, orders, promotions.
- `BackendStorefrontPage`, `storefront_pages.dart`, `store_category_photo.dart`,
  `store_directory_card.dart`, `store_product_search_card.dart`.

---

## Pré-requisitos de ambiente (antes de qualquer estágio)

1. **D1 local**: o Wrangler cria o banco local e aplica as migrations configuradas
   para desenvolvimento.
2. **Backend rodando**: `cd backend && npm run dev` (Cloudflare Worker local via Wrangler),
   porta 3001.
3. **Flutter .env**: `app_flutter/.env` tem apenas `MAPBOX_PUBLIC_TOKEN`. Em debug o
   Flutter usa a staging API por padrão (`ApiConfig.baseUrl`). Para testar local,
   adicionar `API_BASE_URL=http://10.0.2.2:3001/api/v1` (emulador Android) e
   `WS_BASE_URL=ws://10.0.2.2:3001/ws`.
4. **Emulador**: já rodando em `emulator-5554`, boot completo (`boot_completed=1`).
   Usar `adb -s emulator-5554 <comando>` para instalar APK/debugar.
5. **Credenciais de pagamento**: Stripe test keys estão no `.env` do backend, mas
   `STRIPE_WEBHOOK_SECRET` está vazio. Mercado Pago sandbox sem CLIENT_ID/SECRET.
   Para 100% funcional em dev, manter dinheiro (CASH) habilitado e notar que cartão
   online precisa de webhook configurado.

---

## Estratégia por estágio

Cada estágio segue: (a) revisar contrato Flutter ↔ backend, (b) corrigir endpoints
faltantes/desalinhados, (c) rodar no emulador e validar ponta-a-ponta, (d) lint +
typecheck + testes do backend, (e) avançar para o próximo estágio.

---

### Estágio 1 — Motorista (corrida)

**O que já funciona:** solicitação de corrida, rota, cotação, pagamento dinheiro/MP
Point/cartão, rastreio ao vivo, ofertas ao motorista, aceitação, status, avaliação.

**Tarefas:**
1. Verificar `GET/POST /api/v1/services` e sub-rotas (`/quote`, `/pricing-config`,
   `/:id/status`, `/:id/payment-authorization`, `/:id/stops`, `/:id/review`,
   `/:id/redispatch`) estão implementadas e compatíveis com `service_provider.dart`.
2. Verificar WebSocket (`ws_service.dart`, `liveHub`) para rastreio de localização do
   motorista em tempo real no emulador.
3. Verificar `provider/location` (atualização de GPS do motorista) e `findNearbyProviders`
   para despacho.
4. Rodar `flutter run -d android` no emulador e validar fluxo completo: cliente pede
   corrida → motorista aceita → rastreio → conclusão → pagamento dinheiro.
5. Backend: `npm run test`, `npm run lint`, `npm run typecheck`.

**Critério de conclusão:** corrida solicitada e concluída com pagamento em dinheiro no
emulador, sem erros de rede.

---

### Estágio 2 — Food (comida)

**O que já funciona:** listagem de lugares de comida próximos, categorias, busca,
abertura do estabelecimento.

**Tarefas:**
1. Validar `GET /api/v1/food/nearby` e `GET /api/v1/food/:id` respondem no backend
   local.
2. Validar `food_service.dart` consome a edge API correta (`edgeApiBaseUrl` →
   `baseUrl` em debug).
3. Validar navegação do food para a vitrine/loja (`placeGroupRoute` / `place_router.dart`).
4. Rodar no emulador: abrir food, filtrar categoria, abrir loja, ver cardápio/produtos.
5. Backend: testes, lint, typecheck.

**Critério de conclusão:** cliente encontra e abre um estabelecimento de comida no
emulador.

---

### Estágio 3 — Farmácia

**O que já funciona:** farmácias próximas, busca de remédios, carrinho de medicamentos.

**Tarefas:**
1. Validar `GET /api/v1/pharmacies/nearby`, `/pharmacies/medicines`,
   `/pharmacies/medicines/:id/nearby`, `/pharmacies/:id`.
2. Validar `pharmacy_screen.dart` (busca de remédios, adicionar ao carrinho, abrir
   vitrine da farmácia).
3. Rodar no emulador: buscar remédio, ver farmácias com estoque, adicionar ao carrinho.
4. Backend: testes, lint, typecheck.

**Critério de conclusão:** cliente busca remédio, encontra farmácia com estoque e
adiciona ao carrinho no emulador.

---

### Estágio 4 — Locais (explore)

**O que já funciona:** tela de exploração com categorias, mapa, busca, filtro por tipo.

**Tarefas:**
1. Validar `searchExplorePlaces`, `searchNearbyStores`, `searchStores` em
   `store_service.dart` contra backend (`/stores`, `/places`).
2. Validar todas as categorias (incluindo `beauty`) retornam dados.
3. Rodar no emulador: navegar categorias, abrir mapa, filtrar, abrir estabelecimento.
4. Backend: testes, lint, typecheck.

**Critério de conclusão:** cliente navega por categorias de locais e abre um
estabelecimento no emulador.

---

### Estágio 5 — Beleza (NOVO módulo dedicado)

**O que falta:** tela dedicada de beleza, catálogo de serviços de beleza,
agendamento de horário com profissional, vitrine de beleza.

**Tarefas:**
1. Criar `app_flutter/lib/screens/client/beauty_screen.dart`: lista de salões/estabelecimentos
   do tipo `beauty`, filtro por serviço (cabelo, unha, barba, massagem, spa).
2. Criar `app_flutter/lib/screens/client/beauty_service_detail.dart`: serviço, profissional,
   preço, duração, horários disponíveis (`StoreAvailabilitySlot`).
3. Criar `app_flutter/lib/screens/client/beauty_booking.dart`: agendamento de horário
   (`StoreAppointment`), confirmação.
4. Backend: garantir que `StoreService`, `StoreProfessional`, `StoreAvailabilitySlot`,
   `StoreAppointment` estejam expostos em `/stores` e que o agendamento funcione
   (`store_management_worker`, `store_service_request_worker` ou novo endpoint).
5. Adicionar rota GoRouter `/client/beauty` e entrada na navegação.
6. Rodar no emulador: buscar salão de beleza, escolher serviço, agendar horário.
7. Backend: testes, lint, typecheck.

**Critério de conclusão:** cliente agenda um serviço de beleza com horário no emulador.

---

### Estágio 6 — Prestadores de serviço

**O que já funciona:** telas de provider, onboarding, dashboard da loja, cobrança por
ponto (Point Charge).

**Tarefas:**
1. Validar fluxo de cadastro de prestador (`connect_onboarding_screen`,
   `provider_verification_screen`, `provider_profile`).
2. Validar recebimento de solicitações de serviço/orçamento (QUOTE) pelo prestador.
3. Validar atualização de localização do prestador para despacho (`ProviderLocation`).
4. Validar carteira do prestador (`provider_point_charge`, `wallet` tab).
5. Rodar no emulador como prestador: ficar disponível, receber oferta de corrida,
   aceitar, iniciar, concluir.
6. Backend: testes, lint, typecheck.

**Critério de conclusão:** prestador fica online, recebe e completa uma corrida no
emulador.

---

### Estágio 7 — Demais locais com vitrine

**O que já funciona:** modelo Store completo (produtos, serviços, profissionais,
disponibilidade, agendamento, pedidos, promoções), `BackendStorefrontPage`,
`storefront_pages.dart`.

**Tarefas:**
1. Validar vitrine completa: produto → carrinho → pedido → checkout para todos os
   tipos de loja (não apenas comida/farmácia).
2. Validar `StoreCategory`, `StoreProductOption`, `StorePromotion` no frontend e
   backend.
3. Validar `PublicPlaceRoute` (`/loja/:slug`, `/:slug`) para páginas públicas de
   estabelecimento.
4. Rodar no emulador: abrir vitrine de qualquer categoria, adicionar item ao carrinho,
   finalizar pedido.
5. Backend: testes, lint, typecheck.

**Critério de conclusão:** vitrine funcional end-to-end para qualquer categoria de
estabelecimento no emulador.

---

## Validação final (após todos os estágios)

1. `cd backend && npm run test && npm run lint && npm run typecheck` — tudo verde.
2. `cd app_flutter && flutter analyze` (ou `flutter pub run flutter_lints`).
3. Build debug APK: `cd app_flutter && flutter build apk --debug`.
4. Instalar no emulador: `adb -s emulator-5554 install build/app/outputs/flutter-apk/app-debug.apk`.
5. Teste ponta-a-ponta em cada módulo no emulador.
6. Verificar health check do backend: `GET /api/v1/health`.

---

## Riscos conhecidos

- **Mercado Pago/Card online**: credenciais sandbox vazias no `.env`. Pagamento com
  cartão não funcionará sem configurar; dinheiro (CASH) continua funcionando.
- **Stripe webhook**: `STRIPE_WEBHOOK_SECRET` vazio; webhooks de pagamento podem falhar.
- **Firebase Push**: sem `FIREBASE_SERVICE_ACCOUNT_PATH`; push não enviado no backend
  (WS continua funcionando em primeiro plano).
- **Dados locais**: migrations do D1 local devem estar aplicadas pelo Wrangler.

---

## Próxima ação imediata

Confirmar o usuário deseja iniciar pelo **Estágio 1 (motorista)** e que o Worker
local está disponível, ou solicitar ajustes de escopo.
