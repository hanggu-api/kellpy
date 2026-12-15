# Análise Linha a Linha — Fluxo Cliente → Prestador de Serviço

**Arquivo de análise:** `análise-fluxo-cliente-prestador.md` (este documento)
**Status:** Análise concluída (leitura estática, não implementação)
**Escopo:** Visão completa — dois sub-fluxos que ligam o **cliente** ao **prestador de serviço (loja/profissional)**:
1. **Agendamento** (`StoreAppointment`) — ex.: beleza, com slot/horário.
2. **Solicitação de serviço** (`StoreServiceRequest`) — pedido de orçamento (QUOTE) ou chamado urgente (EMERGENCY) com negociação de ofertas.

> O fluxo de corrida (passageiro→motorista, `client_home.dart`/`service_provider.dart`/`provider_home.dart`) está **fora de escopo** e foi removido desta análise.

---

## 1. Visão Geral

O cliente descobre um prestador (loja/profissional) e contrata por um de dois caminhos:

- **Agendamento:** escolhe serviço + slot disponível → `requestStoreAppointment` → backend cria `StoreAppointment(PENDING)` e bloqueia o slot (`BOOKING_PENDING`) → prestador confirma/recusa no dashboard → slot vira `BOOKED` ou volta a `AVAILABLE`.
- **Solicitação de serviço:** descreve a necessidade → `createStoreServiceRequest` → backend cria request (`OPEN`) e notifica prestadores próximos (ofertas `SENT`) → prestador responde (`QUOTE`/`ACCEPT`/`DECLINE`) → cliente escolhe a oferta (`ASSIGNED`) → conversa inline → conclusão.

**Transporte:** HTTP REST via `StoreService` (`lib/services/store_service.dart`) contra `ApiConfig.storeApiBaseUrl`. Não há WebSocket neste fluxo (diferente do despacho de corridas). Toda a coordenação é request/response + notificações push (`notifyUser`/`notifyStore`).

---

## 2. Mapa de Arquivos

### Flutter — Cliente
| Arquivo | Responsabilidade |
|---|---|
| `lib/screens/client/beauty_screen.dart` | Lista lojas `type: 'beauty'` + busca |
| `lib/screens/client/beauty_service_detail.dart` | Detalhe: serviços, profissionais, `getAvailability(slug,date)` |
| `lib/screens/client/beauty_booking.dart` | Confirmação do agendamento (`requestStoreAppointment`) |
| `lib/widgets/store_service_request_page.dart` | `StoreServiceRequestPage` (criar pedido), `StoreServiceRequestsPage` (lista/negocia), `StoreServiceConversationPage` (chat) |
| `lib/screens/client/client_explore_screen.dart` | Ponto de entrada `_openServiceRequest()` (QUOTE, `searchProfession: true`) |
| `lib/widgets/backend_storefront_page.dart` | Outro ponto de entrada (request + `requestStoreAppointment` linha 2348) |
| `lib/services/store_service.dart` | Cliente HTTP de lojas/serviços (todos os endpoints) |

### Flutter — Prestador (loja)
| Arquivo | Responsabilidade |
|---|---|
| `lib/screens/provider/provider_store_dashboard_screen.dart` | Dashboard: `_loadStoreContent` carrega `getManagedAppointments`/`getManagedServices`; `_reviewAppointment` → `updateManagedAppointment` (linha 6051-6102) |
| `lib/widgets/store_service_request_page.dart` | `StoreServiceRequestsPage(isProvider:true)` e `StoreServiceConversationPage(provider:true)` reutilizados pelo prestador |

### Backend (Cloudflare Workers)
| Arquivo | Responsabilidade |
|---|---|
| `backend/src/storeAppointmentsWorker.ts` | `createAppointment`, `listCustomerAppointments`, `cancelCustomerAppointment`, `listManagedAppointments`, `updateManagedAppointment` |
| `backend/src/storeServiceRequestWorker.ts` | `createCustomerRequest`, `listCustomerRequests`, `cancelCustomerRequest`, `selectRequestOffer`, `respondToProviderRequest`, `handleServiceRequestMessages`, `listProviderRequests` |
| `backend/src/worker.ts` | Roteamento HTTP → workers |
| `backend/src/lib/geo.ts` | `distanceMeters`/raio de prestadores para despacho de ofertas |

---

## 3. Sub-fluxo A — Agendamento (Cliente → Prestador)

### 3.1 Descoberta e seleção (cliente)
- `beauty_screen.dart` → `StoreService.searchStores` (type `beauty`) → `context.push('/client/beauty/${store.slug}')`.
- `beauty_service_detail.dart:52` `getStore(slug)`; `:73` `getAvailability(slug, date)` → `GET /stores/:slug/availability?date=YYYY-MM-DD` (`store_service.dart:1169-1195`).
- Usuário escolhe slot + preço (preço vem de `StoreData.services` casando `serviceId`, **não** de `slot.service`) → navega `beauty_booking` via `extra {store, slot, priceCents}`.

### 3.2 Confirmação (cliente)
`beauty_booking.dart:61 _confirmBooking()`:
```
68  requestStoreAppointment(slug, slotId, customerNote)   // POST /stores/:slug/appointments
77  _booked = true  → tela "Agendamento confirmado!"
```
`store_service.dart:1231-1252` monta `{slotId, customerNote?}` e decodifica `StoreAppointment.fromJson`.

### 3.3 Criação no backend
`storeAppointmentsWorker.ts:createAppointment` (176-315):
```
200  SELECT slot ... WHERE id=? AND storeId=? AND status='AVAILABLE'   // 404 se indisponível
220  rejeita se appointmentDate < hoje
227  UPDATE slot SET status='BOOKING_PENDING' WHERE status='AVAILABLE'  // bloqueio otimista
242  INSERT StoreAppointment (status='PENDING', priceCents=slot.priceCents, ...)
269  rollback: slot volta 'AVAILABLE' se INSERT falhar
288  notifyStore(owner) → push "solicitou ... para DD/MM às HH:MM"
```
Falha de concorrência: dois clientes no mesmo slot → só um vence o `UPDATE ... WHERE status='AVAILABLE'`.

### 3.4 Revisão do prestador
- Dashboard: `_loadStoreContent` (240-300) → `getManagedAppointments(store.id)` (`GET /provider/stores/:id/appointments`).
- `_reviewAppointment(appointment, status)` (6051-6102): modal com nota opcional → `updateManagedAppointment(storeId, appointmentId, status, merchantNote)` → `PATCH /provider/stores/:id/appointments/:appointmentId`.
- Backend `updateManagedAppointment` (451-515): aceita só `CONFIRMED`/`REJECTED`; slot `BOOKING_PENDING` → `BOOKED` (confirm) ou `AVAILABLE` (reject); notifica cliente.

### 3.5 Cancelamento do cliente
- `cancelCustomerStoreAppointment(id)` → `PATCH /client/store-appointments/:id {status:'CANCELLED'}`.
- Backend `cancelCustomerAppointment` (343-424): só `PENDING`/`CONFIRMED`, não em data passada; slot volta a `AVAILABLE` (ou `BOOKING_PENDING` se já confirmado→regra linha 388).

### 3.6 Máquina de estados — Agendamento
- **Slot:** `AVAILABLE` → `BOOKING_PENDING` → `BOOKED` (confirm) | `AVAILABLE` (reject/cancel).
- **Appointment:** `PENDING` → `CONFIRMED` | `REJECTED`; `PENDING`/`CONFIRMED` → `CANCELLED`.

---

## 4. Sub-fluxo B — Solicitação de Serviço (Cliente ↔ Prestador)

### 4.1 Criação (cliente)
- Entrada: `client_explore_screen.dart:137 _openServiceRequest()` empurra `StoreServiceRequestPage(requestType:'QUOTE', searchProfession:true)`; `backend_storefront_page.dart:1368` outro ponto.
- `store_service_request_page.dart:96 _submit()` valida (descrição ≥10, endereço, cidade, serviço quando `searchProfession`) → `createStoreServiceRequest(...)` (119-134).
- `store_service.dart:1497-1569`: valida `requestType ∈ {QUOTE,EMERGENCY}`, `QUOTE` exige `storeId` ou `professionCode` → `POST /client/store-service-requests` → `StoreServiceRequest.fromJson`.

### 4.2 Despacho no backend
`storeServiceRequestWorker.ts:createCustomerRequest` (107-435):
```
152  valida requestType/campos
173  QUOTE sem storeId e sem professionCode → erro
224  resolve prestadores por professionCode (cboCode) e raio
251/296 resolve por storeId ou businessCategoryId
365  INSERT StoreServiceRequest (status='OPEN')
388  INSERT StoreServiceRequestOffer por prestador (status='SENT')
405  notifySafely → push 'STORE_SERVICE_QUOTE' aos prestadores
```

### 4.3 Resposta do prestador
- Lista: `getManagedStoreServiceRequests(storeId)` (`GET /provider/stores/:id/service-requests`) → `StoreServiceRequestsPage(isProvider:true)`.
- Ações `_respond`/`_quote` (381-437) → `respondToStoreServiceRequest(storeId, requestId, decision, quotedAmountCents?, note?)` → `POST /provider/stores/:id/service-requests/:requestId/respond`.
- Backend `respondToProviderRequest` (752-880): exige oferta `SENT` e request `OPEN`;
  - `QUOTE` (só request QUOTE): oferta → `quotedAmountCents`, request → `QUOTED`.
  - `ACCEPT` (só EMERGENCY): request → `ASSIGNED` + `assignedStoreId`, oferta → `ACCEPTED`, demais ofertas → `CLOSED`.
  - `DECLINE`: oferta → `DECLINED`.

### 4.4 Escolha da oferta (cliente)
- `StoreServiceRequestsPage._selectOffer` (350-363) → `selectCustomerStoreServiceOffer(requestId, storeId)` → `POST /client/store-service-requests/:id/offers/:storeId/select`.
- Backend `selectRequestOffer` (532-624): request QUOTE `OPEN` → `ASSIGNED` + `assignedStoreId`; oferta escolhida → `ACCEPTED`; outras → `CLOSED`.

### 4.5 Conversa inline
- `StoreServiceConversationPage` (673-838): `_load`/`_send` → `getStoreServiceRequestMessages`/`sendStoreServiceRequestMessage` (provider flag troca a rota).
- Backend `handleServiceRequestMessages` (627-698): só `offerStatus ∈ {SENT,ACCEPTED}` e request não `CANCELLED/COMPLETED/EXPIRED`.

### 4.6 Cancelamento (cliente)
`cancelCustomerStoreServiceRequest(id)` → `POST /client/store-service-requests/:id/cancel`; backend (496-529) request `OPEN`/`PENDING` → `CANCELLED`, ofertas `SENT` → `CLOSED`.

### 4.7 Máquina de estados — Solicitação
- **Request:** `OPEN` → `PENDING` → `QUOTED` → `ASSIGNED` → `ACCEPTED` → `COMPLETED`; `OPEN|PENDING` → `CANCELLED`; `OPEN` → `DECLINED`/`EXPIRED`; `ASSIGNED` → `CLOSED`.
- **Offer:** `SENT` → `ACCEPTED` | `CLOSED` | `DECLINED`.
- **Labels (UI):** `store_service_request_page.dart:632-643`.

---

## 5. Fluxo de Dados (resumo)

```
Cliente (Flutter StoreService) ──HTTP──▶ worker.ts ──▶ storeAppointmentsWorker / storeServiceRequestWorker ──▶ D1
        ▲                                                                                                   │
        └──────────────── push (notifyUser/notifyStore) ◀───────────────────────────────────────────────────┘
Prestador (provider_store_dashboard / StoreServiceRequestsPage) ──HTTP──▶ mesmos workers
```

---

## 6. Pontos de Falha e Tratamento

| Ponto | Tratamento |
|---|---|
| Slot indisponível/concorrência | `UPDATE ... WHERE status='AVAILABLE'`; perdedor recebe 404 |
| Data passada | `createAppointment`/`cancel` rejeitam `date < hoje` |
| Rollback de slot | INSERT falho → slot volta `AVAILABLE` (linha 269) |
| QUOTE sem prestador-alvo | `createCustomerRequest` exige `storeId` ou `professionCode` |
| Resposta inválida | `respondToProviderRequest` exige oferta `SENT` + request `OPEN`; valida combinação requestType×decision |
| Conversa em request encerrada | `handleServiceRequestMessages` bloqueia `CANCELLED/COMPLETED/EXPIRED` |
| Erro de rede (cliente) | `_submit`/`_confirmBooking` com `_submitting`/`_loading` + snackbar; `StoreService._mutate` lança `StoreApiException` |
| Sem GPS/endereço | `StoreServiceRequestPage._submit` exige `_serviceLocation` e `_selectedAddress` |

---

## 7. Lacunas / Observações Críticas

1. **Sem WebSocket:** coordenação é HTTP + push; atualização de status depende de reload (`_load`/`_loadStoreContent`) ou notificação.
2. **Reuso de UI:** prestador usa os mesmos widgets `StoreServiceRequestsPage`/`StoreServiceConversationPage` do cliente (difierência via `storeId != null` / `provider:true`).
3. **Preço do slot:** `StoreAvailabilitySlot` não tem preço; vem de `StoreData.services` por `serviceId`.
4. **Dois pontos de entrada de request:** `client_explore_screen` e `backend_storefront_page` — ambos instanciam `StoreServiceRequestPage`.
5. **Idempotência:** não há chave de idempotência explícita neste fluxo (ao contrário da corrida); duplo-toque em "Confirmar" é mitigado por `_loading`/`_submitting`.

---

## 8. Validação (para quem for implementar/alterar)

- **Flutter:** `flutter analyze` (0 erros) + testes `store_service_test.dart`, `store_appointments` (se houver), `beauty_*`, `client_store_discovery_test.dart`.
- **Backend:** `storeAppointmentsWorker.test.ts`, `storeServiceRequestWorker.test.ts`, `worker.test.ts`.
- **Cenário E2E manual:** agendar slot → confirmar no dashboard → validar `BOOKED`; criar QUOTE → responder QUOTE → escolher oferta → conversar → concluir.

---

## 9. Perguntas em Aberto

- Existe push handler que leve o cliente à tela de request ao receber `STORE_SERVICE_QUOTE`, ou o refresh é manual?
- `COMPLETED` de `StoreServiceRequest` é disparado por qual endpoint/ação (não mapeado nesta leitura)?
- Há TTL/expiração (`EXPIRED`) configurado para requests sem resposta, como o `OFFER_TTL_MS` das corridas?