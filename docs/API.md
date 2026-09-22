# 📚 API — VeloDireto Backend

Documentação completa dos endpoints REST e WebSocket.

- **Base URL:** `http://localhost:3001/api/v1`
- **Autenticação:** `Authorization: Bearer <JWT>` (emitido em `POST /auth/login` ou `POST /auth/register`)
- **Content-Type:** `application/json`
- **Formato de erro:** `{ "error": "mensagem" }` com status HTTP adequado (400/401/403/404/409/429/500)

## Papéis (roles)

| Role | Descrição |
|------|-----------|
| `CLIENT` | Passageiro — cria e acompanha solicitações, escolhe o pagamento e avalia |
| `PROVIDER` | Motorista — publica serviços, faz ofertas, executa corridas, confirma pagamento |
| `ADMIN` | Painel de operações — métricas, moderação, verificação, auditoria |

> Contas nascem sempre como `CLIENT`. A conversão para `PROVIDER` é feita em `POST /users/me/provider` ou `POST /providers/become`.

## Rate limiting

| Limiter | Janela | Limite | Aplicado a |
|---------|--------|--------|-----------|
| `api` | 60s | 300 req | Todas as rotas `/api/v1` |
| `auth` | 15min | 100 req | `/auth/*` |
| `user` | 60s | 600 req | Rotas autenticadas (identidade = userId) |

Respostas incluem os headers `RateLimit-Limit`, `RateLimit-Remaining` e, ao exceder, `Retry-After` com status **429**.

---

## 1. Health

| Método | Rota | Auth | Descrição |
|--------|------|------|-----------|
| GET | `/health` | — | Status do serviço e versão |

---

## 2. Auth (`/auth`)

| Método | Rota | Auth | Descrição |
|--------|------|------|-----------|
| POST | `/auth/register` | — | Cria conta (sempre `CLIENT`). Body: `{ name, password, email?, phone? }` |
| POST | `/auth/login` | — | Autentica por e-mail **ou** telefone. Body: `{ identifier, password }`. Retorna `{ token, user }` |
| POST | `/auth/logout` | ✅ | Invalida a sessão (incrementa `sessionVersion` — todos os tokens antigos deixam de valer) |
| GET | `/auth/me` | ✅ | Dados do usuário autenticado |
| DELETE | `/auth/me` | ✅ | Desativa a conta e incrementa `sessionVersion` |

> **Sessão:** o JWT carrega `sub` (userId), `role` e `sv` (sessionVersion). Cada request valida `active` + `sessionVersion` no banco — logout ou bloqueio revoga tokens imediatamente.

---

## 3. Users (`/users`) — ✅ requer auth

| Método | Rota | Auth | Descrição |
|--------|------|------|-----------|
| PATCH | `/users/me` | ✅ | Atualiza perfil próprio. Body: `{ name?, email?, phone? }` |
| POST | `/users/me/provider` | ✅ CLIENT | Converte a conta em prestador. Body: `{ bio?, serviceAreaRadiusKm? }` |
| DELETE | `/users/me` | ✅ | Desativa conta + perfil de prestador (se houver) |

---

## 4. Providers (`/providers`) — papéis indicados

| Método | Rota | Auth | Descrição |
|--------|------|------|-----------|
| GET | `/providers/me` | PROVIDER | Perfil completo do prestador (veículo, rating, disponibilidade) |
| PUT | `/providers/me` | PROVIDER | Atualiza perfil. Body: `{ bio?, serviceAreaRadiusKm?, vehicleType?, vehicleModel?, vehicleColor?, vehiclePlate? }` |
| GET | `/providers/history` | PROVIDER | Histórico de corridas do prestador (com preço combinado) |
| GET | `/providers/earnings` | PROVIDER | Ganhos: `{ received, pending, completedTrips, method }` |
| POST | `/providers/become` | CLIENT | Alternativa de conversão em prestador |
| GET | `/providers/services` | PROVIDER | Serviços ativos publicados pelo prestador |
| POST | `/providers/services` | PROVIDER | Publica serviço. Body: `{ title, category?, priceHint? }` |
| PATCH | `/providers/availability` | PROVIDER | Liga/desliga o radar. Body: `{ available: boolean }` |
| POST | `/providers/location` | PROVIDER | Atualiza posição. Body: `{ lat, lng, heading?, speedKmh? }` (broadcast WS para corridas ativas) |
| GET | `/providers/active-requests` | PROVIDER | Radar: solicitações PENDING/OFFERED + ofertas do prestador |

---

## 5. Services (`/services`) — ciclo da corrida

| Método | Rota | Auth | Descrição |
|--------|------|------|-----------|
| POST | `/services` | CLIENT | Cria solicitação. Body: `{ title, category?, originAddress, originLat, originLng, destAddress, destLat, destLng, paymentMethod: PIX\|CARD\|CASH }` → tarifa-base calculada no servidor e despacho automático por até 5 min |
| GET | `/services` | ✅ | Lista por papel: CLIENT vê as próprias, PROVIDER vê PENDING/OFFERED, ADMIN tudo |
| GET | `/services/:id` | ✅ | Detalhe (participantes e ADMIN) |
| POST | `/services/offers/:offerId/accept-provider` | PROVIDER | Motorista aceita oferta do radar (transação serializável, 1 corrida ativa por prestador) |
| POST | `/services/offers/:offerId/decline` | PROVIDER | Motorista recusa a oferta privada do radar |
| POST | `/services/:id/route-change` | CLIENT dono da corrida | Altera destino durante `IN_PROGRESS`; o servidor calcula a diferença a partir do GPS recente do motorista e a registra como adicional auditável. Body: `{ destAddress, destLat, destLng }` |
| POST | `/services/:id/stops` | CLIENT dono da corrida | Solicita uma parada durante `IN_PROGRESS`; o servidor cota somente o trajeto adicional e o registra no demonstrativo. Body: `{ destAddress, destLat, destLng }` |
| POST | `/services/:id/status` | ✅ participantes | Transição de status. Body: `{ status: ARRIVED\|IN_PROGRESS\|COMPLETED\|CANCELLED, reason? }` |
| POST | `/services/:id/payment` | PROVIDER | Confirma pagamento em dinheiro. Body: `{ method: 'CASH' }` |
| POST | `/services/:id/review` | ✅ participantes | Avaliação. Body: `{ rating: 1..5, comment? }` |

### Máquina de estados

```
PENDING → OFFERED → ACCEPTED → ARRIVED → IN_PROGRESS → COMPLETED
  \
   └── CANCELLED (cancelamento ou NO_DRIVER_FOUND após 5 min)
```

A política de quem pode mudar cada status (`canChangeServiceStatus`) e a taxa de cancelamento (`cancellationFee`) vivem em `src/lib/serviceStatus.ts` e `src/lib/cancellationPolicy.ts`.

Cada resposta de corrida contém `baseFare`, `routeDistanceM`, `routeDurationS`, `fareAdjustments[]` e `finalAmount`. A tarifa-base é imutável; apenas adicionais registrados pelo servidor compõem o total final.

## 5b. Payments (`/payments`)

| Método | Rota | Auth | Descrição |
|---|---|---|---|
| POST | `/payments/checkout/:serviceId` | CLIENT dono da corrida | Cria uma Order Mercado Pago para Pix/cartão após `COMPLETED`; usa somente o `finalAmount` persistido. |
| POST | `/payments/webhooks/mercadopago` | Mercado Pago + assinatura | Recebe atualizações do tópico `order`, consulta a Order na API Mercado Pago, valida `external_reference` e `total_amount`, e atualiza o estado de forma idempotente. |
| POST | `/payments/pix/verify` | CLIENT dono da corrida | Consulta o estado persistido do pagamento. |

O pagamento em dinheiro continua em `POST /services/:id/payment`, exclusivamente para corridas cuja forma escolhida foi `CASH`.

### Integração recomendada

O projeto usa **Checkout API via Orders**. Para Pix, o backend cria uma Order após a corrida ser concluída e retorna QR Code, Pix Copia e Cola e `ticketUrl`. Para cartão, o aplicativo deve tokenizar o cartão com a `MERCADO_PAGO_PUBLIC_KEY` e enviar apenas o token, a bandeira e as parcelas; dados brutos de cartão nunca passam pelo backend. O Access Token fica somente no backend. O webhook deve ser uma URL HTTPS pública configurada para o tópico `order` e protegida por `MERCADO_PAGO_WEBHOOK_SECRET`; o backend rejeita chamadas sem assinatura válida, consulta a Order diretamente no Mercado Pago e nunca confia no valor enviado pelo cliente.

Para configurar:

1. Crie uma aplicação no painel do Mercado Pago e gere `MERCADO_PAGO_ACCESS_TOKEN` e `MERCADO_PAGO_PUBLIC_KEY` de teste.
2. Publique `POST /api/v1/payments/webhooks/mercadopago` e registre a URL em `MERCADO_PAGO_WEBHOOK_URL`.
3. Copie o segredo de assinatura do webhook para `MERCADO_PAGO_WEBHOOK_SECRET`.
4. Aplique a migration Prisma antes de iniciar o backend: `cd backend && npx prisma migrate deploy`.

O Flutter envia `POST /payments/checkout/:serviceId` com o JWT do cliente. Para Pix, exibe os dados Pix devolvidos pela API; para cartão, inclui apenas o token gerado pelo SDK. Não coloque Access Token, segredo ou valor final no aplicativo.

---

## 6. Geo (`/geo`) — ✅ requer auth (mapas custo zero via OSM)

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/geo/providers/nearby?lat&lng&radiusKm` | Prestadores disponíveis ordenados por distância (H3 + Haversine, posições ≤ 2min) |
| GET | `/geo/places/autocomplete?input&lat?&lng?&radius?` | Autocomplete (Nominatim; Google se `MAPS_PROVIDER=google`) |
| GET | `/geo/places/details?placeId` | Detalhes do lugar |
| GET | `/geo/reverse?lat&lng` | Geocodificação reversa |
| GET | `/geo/directions?originLat&originLng&destLat&destLng` | Rota: `{ encoded, distanceM, durationS, provider }` (OSRM) |
| GET | `/geo/pois?input&lat?&lng?&radius?` | POIs reais via Overpass (restaurantes, farmácias, postos…) |

---

## 6b. Pharmacies (`/pharmacies`) — ✅ requer auth (catálogo Imperatriz-MA)

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/pharmacies/nearby?lat&lng&radiusKm` | Farmácias abertas ordenadas por distância (haversine). Inclui endereço, telefone, site, instagram, logo |
| GET | `/pharmacies/medicines?q` | Busca remédios no catálogo (autocomplete) |
| GET | `/pharmacies/medicines/:id/nearby?lat&lng&radiusKm` | ⭐ Ao clicar no remédio: farmácias COM estoque, ordenadas por distância + preço |
| GET | `/pharmacies/:id` | Detalhe da farmácia + remédios em estoque |

Seed: `npx tsx prisma/seed_pharmacies.ts` (9 farmácias reais via OSM + 8 remédios demo).

---

## 7. Verification (`/verification`) — papéis indicados

| Método | Rota | Auth | Descrição |
|--------|------|------|-----------|
| GET | `/verification/me` | ✅ | Casos de verificação do usuário |
| POST | `/verification/client/liveness/session` | CLIENT | Cria sessão de liveness ( facial ) |
| GET | `/verification/client/liveness/credentials` | CLIENT | Credenciais AWS Rekognition da sessão |
| GET | `/verification/client/liveness/:sessionId` | CLIENT | Estado da sessão |
| POST | `/verification/provider/assets/presign` | PROVIDER | URL pré-assinada (S3) para upload de documento |
| POST | `/verification/provider/submit` | PROVIDER | Submete caso de verificação do motorista |

> As chaves S3 nunca são expostas nas respostas do painel — apenas metadados.

---

## 8. Admin (`/admin`) — 🔒 somente ADMIN

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/admin/dashboard` | Métricas: `{ users, providers, services, inProgress, completed, recent[15] }` |
| GET | `/admin/users?page&take` | Lista paginada. Máx. `take=500`. → `{ data, pagination }` |
| PATCH | `/admin/users/:id/status` | Bloqueia/ativa. Body: `{ active: boolean }` |
| GET | `/admin/providers?page&take` | Lista paginada com `_count.requests/reviews` |
| GET | `/admin/services?page&take` | Lista paginada de serviços |
| GET | `/admin/audit-logs?take` | Logs de auditoria (ordem desc) |
| GET | `/admin/verification/cases?status` | Casos de verificação (com assets, sem chaves S3) |
| POST | `/admin/verification/cases/:id/approve` | Aprova verificação |
| POST | `/admin/verification/cases/:id/reject` | Rejeita verificação |

---

## 9. WebSocket — `ws://host:3001/ws`

**Conexão:** `?token=<JWT>&serviceId=<id opcional>`

- Token obrigatório e validado (assinatura + `active` + `sessionVersion` no banco).
- Com `serviceId`, só entram cliente, prestador designado e ADMIN (verificação de pertinência na sala).
- Payload máximo: 16 KB.

### Eventos enviados ao cliente

| Evento | Quando | Payload |
|--------|--------|---------|
| `service:created` | Solicitação criada | `{ id, status }` |
| `service:dispatch` | Despacho automático/renovação de oferta | `{ serviceId, offerId, retry? }` |
| `service:offer` | Nova oferta ou contraproposta | `{ serviceId?, offerId, price }` / `{ negotiation }` |
| `service:negotiation` | Nova rodada de negociação | `{ negotiation }` |
| `service:accepted` | Corrida aceita | `{ serviceId, providerId, … }` |
| `service:status` | Mudança de status | `{ serviceId, status }` |
| `service:payment` | Pagamento confirmado | `{ serviceId, … }` |
| `service:fare` | Demonstrativo atualizado | `{ serviceId, finalAmount, fareAdjustments[] }` |
| `service:expired` | Nenhum motorista aceitou em 5 min | `{ serviceId, reason: 'NO_DRIVER_FOUND' }` |
| `provider:location` | Posição do motorista (durante corrida ativa) | `{ lat, lng, heading?, speedKmh? }` |

---

## 10. Códigos de erro comuns

| Status | Causa típica |
|--------|--------------|
| 400 | Payload inválido (validação Zod) ou dados incompletos |
| 401 | Token ausente/inválido, sessão revogada (`sv` divergente) |
| 403 | Papel sem permissão ou não-participante da corrida |
| 404 | Recurso inexistente |
| 409 | Conflito de estado: corrida já aceita/fechada, oferta duplicada, corrida ativa existente, status inválido |
| 429 | Rate limit excedido |
| 500 | Erro interno (mensagem genérica, detalhes só no log do servidor) |
