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
| GET | `/services/pricing-config` | Público | Retorna a tarifa fixa de teste atual em centavos, sem detalhes de gateway. |
| POST | `/services` | CLIENT | Cria solicitação. Body: `{ title, category?, originAddress, originLat, originLng, destAddress, destLat, destLng, paymentMethod: "CASH" \| "CARD" }`. `CASH` inicia a busca imediatamente; `CARD` só inicia depois da autorização Stripe. |
| GET | `/services` | ✅ | Lista por papel: CLIENT vê as próprias, PROVIDER vê PENDING/OFFERED, ADMIN tudo |
| GET | `/services/:id` | ✅ | Detalhe (participantes e ADMIN) |
| POST | `/services/:id/locations` | CLIENT dono ou PROVIDER atribuído | Sincroniza lote de 1–100 pontos `{ points: [{ id, lat, lng, capturedAt }] }`; IDs repetidos são ignorados e pontos fora da janela de 30 dias são rejeitados |
| POST | `/services/offers/:offerId/accept-provider` | PROVIDER | Motorista aceita oferta do radar (transação serializável, 1 corrida ativa por prestador) |
| POST | `/services/offers/:offerId/decline` | PROVIDER | Motorista recusa a oferta privada do radar |
| POST | `/services/:id/route-change` | CLIENT dono da corrida | Altera destino durante `IN_PROGRESS`; o servidor calcula a diferença a partir do GPS recente do motorista e a registra como adicional auditável. Body: `{ destAddress, destLat, destLng }` |
| POST | `/services/:id/stops` | CLIENT dono da corrida | Solicita uma parada durante `IN_PROGRESS`; o servidor cota somente o trajeto adicional e o registra no demonstrativo. Body: `{ destAddress, destLat, destLng }` |
| POST | `/services/:id/status` | ✅ participantes | Transição de status. Body: `{ status: ARRIVED\|IN_PROGRESS\|COMPLETED\|CANCELLED, reason? }` |
| POST | `/services/:id/payment-authorization` | CLIENT dono da corrida | Confirma no backend uma autorização Stripe em `requires_capture`; somente então a corrida passa de `PAYMENT_AUTHORIZING` para `PENDING` e entra na busca por motorista. |
| POST | `/services/:id/payment` | PROVIDER | Confirma pagamento em dinheiro. Body: `{ method: 'CASH' }` |
| POST | `/services/:id/review` | ✅ participantes | Avaliação. Body: `{ rating: 1..5, comment? }` |

### Máquina de estados

```
PAYMENT_AUTHORIZING → PENDING → OFFERED → ACCEPTED → ARRIVED → IN_PROGRESS → COMPLETED
  \
   └── CANCELLED (cancelamento ou NO_DRIVER_FOUND após 5 min)
```

Uma corrida com cartão fica em `PAYMENT_AUTHORIZING` enquanto o passageiro confirma o PaymentIntent. Falha, cancelamento ou expiração impede o despacho e libera qualquer autorização pendente. Ao concluir, o backend captura até o valor autorizado; eventual diferença fica registrada como saldo pendente quando não puder ser cobrada automaticamente. A política de quem pode mudar cada status (`canChangeServiceStatus`) e a taxa de cancelamento (`cancellationFee`) vivem em `src/lib/serviceStatus.ts` e `src/lib/cancellationPolicy.ts`.

Cada resposta de corrida contém `baseFare`, `routeDistanceM`, `routeDurationS`, `fareAdjustments[]` e `finalAmount`. A tarifa-base é imutável; apenas adicionais registrados pelo servidor compõem o total final.

O `startPin` é retornado somente ao passageiro da corrida depois que o motorista confirma a chegada (`ARRIVED`) e quando as regras de pagamento permitem iniciar o embarque. O PIN não é enviado ao motorista; ele o informa no app e o servidor valida o código antes de mudar a corrida para `IN_PROGRESS`.

Os apps capturam posição a cada 15 segundos enquanto a tela da corrida está ativa. Amostras ficam em fila local quando a conexão falha, são reenviadas em lotes idempotentes e mantêm `capturedAt` para a interface distinguir posição recente de posição desatualizada. A API remove pontos com mais de 30 dias durante a sincronização.

## 5b. Payments (`/payments`)

| Método | Rota | Auth | Descrição |
|---|---|---|---|
| GET | `/payments/public-config` | Público | Retorna `{ provider: "stripe", mode, publishableKey, pixEnabled, payoutsEnabled }`; `mode` informa `test`, `live` ou `unconfigured` e nenhuma chave secreta é exposta. |
| GET | `/payments/cards` | CLIENT | Lista cartões Stripe salvos, indica o padrão e informa se cobranças fora de sessão foram autorizadas. Retorna somente bandeira, últimos quatro dígitos e validade. |
| GET | `/payments/cards/off-session-consent` | CLIENT | Informa se o passageiro autorizou cobranças automáticas fora de sessão. |
| POST | `/payments/cards/off-session-consent` | CLIENT | Recebe `{ enabled: boolean }` para autorizar ou revogar cobranças automáticas; a decisão fica registrada no perfil do passageiro. |
| POST | `/payments/cards/setup-intent` | CLIENT | Cria um SetupIntent `off_session` se houver autorização salva, ou `on_session` sem ela; a chave secreta fica no backend. |
| POST | `/payments/cards/:cardId/default` | CLIENT dono do cartão | Seleciona o cartão padrão para autorizações e cobranças futuras. |
| DELETE | `/payments/cards/:cardId` | CLIENT dono do cartão | Desvincula o cartão da conta Stripe do passageiro. |
| POST | `/payments/checkout/:serviceId` | CLIENT dono da corrida | Após `COMPLETED`, permite retentar ou liquidar saldo pendente de corridas Stripe com cartão; Pix só se habilitado e disponível. |
| POST | `/payments/connect/onboarding-link` | PROVIDER | Cria/reutiliza a conta Stripe Connect do motorista e retorna link de cadastro. |
| GET | `/payments/connect/status` | PROVIDER | Informa se a conta Stripe está conectada e habilitada para receber transferências. |
| POST | `/payments/webhooks/stripe` | Stripe + assinatura | Valida a assinatura do evento com o corpo original. Confirma cartões salvos, pré-autorizações e cobranças; transferências Connect e payouts bancários são controlados separadamente. |
| POST | `/payments/pix/verify` | CLIENT dono da corrida | Consulta o estado persistido do pagamento. |

As rotas de cartão Stripe permitem salvar e gerenciar cartões na Carteira e usar cartão em novas corridas. Com consentimento fora de sessão e cartão padrão, o backend tenta autorizar automaticamente; sem consentimento, o passageiro confirma a cobrança no PaymentSheet/Payment Element. A corrida só é despachada depois de a Stripe confirmar `requires_capture`.

### Stripe e Connect

Os dados do cartão são inseridos no componente seguro Stripe, nunca no backend. Sem consentimento no perfil, o cartão é salvo para pagamentos que exigem confirmação do passageiro; com consentimento, o SetupIntent é configurado para uso fora de sessão. Revogar a autorização impede o backend de usar o cartão em cobranças automáticas, sem removê-lo da Carteira.

Como o motorista só é conhecido depois do despacho, o backend cobra na conta da plataforma. Transferir valores ao saldo Stripe Connect do motorista é opcional e fica desativado por padrão; cadastro e aceite de corridas não exigem onboarding Connect. Quando habilitado, após a confirmação do pagamento de uma corrida concluída, a plataforma retém a taxa fixa configurada e transfere o restante à conta Connect. Isso não envia automaticamente o saldo para o banco do motorista.

Configure as variáveis Stripe no ambiente do backend: `STRIPE_SECRET_KEY`, `STRIPE_PUBLISHABLE_KEY` e `STRIPE_WEBHOOK_SECRET`. Pix fica desabilitado por padrão; habilite `STRIPE_PIX_ENABLED=true` somente depois de confirmar que Pix está disponível na conta Stripe. Transferências Connect ficam desabilitadas por padrão (`STRIPE_TRANSFERS_ENABLED=false`); para ativá-las em sandbox, habilite `STRIPE_TRANSFERS_ENABLED=true`. Com chave live também é exigido `STRIPE_LIVE_TRANSFERS_ENABLED=true`. Payouts bancários permanecem separados e desativados por padrão (`STRIPE_PAYOUTS_ENABLED=false`); ative essa flag somente se também quiser iniciar payouts para a conta bancária conectada. `STRIPE_LIVE_PAYOUTS_ENABLED=true` adicionalmente exige aprovação explícita para payouts com chave live. `STRIPE_APPLICATION_FEE_CENTS` usa 50 por padrão e só se aplica quando houver transferência. Registre no Stripe os eventos `setup_intent.succeeded`, `payment_intent.amount_capturable_updated`, `payment_intent.payment_failed`, `payment_intent.canceled` e `payment_intent.succeeded` em `/api/v1/payments/webhooks/stripe` para os ambientes de staging e produção.

Antes de iniciar o backend, aplique as migrations aditivas `20261004120000_stripe_connect_account`, `20261004143000_stripe_saved_cards` e `20261004150000_stripe_off_session_consent` com `cd backend && npx prisma migrate deploy`. A chave secreta e o segredo de webhook ficam somente no backend; os clientes recebem apenas a chave publicável e o segredo de uso imediato do SetupIntent/PaymentIntent.

No Worker Cloudflare, aplique a migration D1 `0011_stripe_payments.sql` em cada banco antes de ativar as rotas Stripe. Os dados do cartão são informados nos componentes Stripe hospedados; o app não envia PAN nem CVV ao backend.

## 6. Geo (`/geo`) — ✅ requer auth (mapas custo zero via OSM)

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/geo/providers/nearby?lat&lng&radiusKm` | Prestadores disponíveis ordenados por distância (H3 + Haversine, posições ≤ 2min) |
| GET | `/geo/places/autocomplete?input&lat?&lng?&radius?` | Autocomplete (Nominatim; Google se `MAPS_PROVIDER=google`) |
| GET | `/geo/places/details?placeId` | Detalhes do lugar |
| GET | `/geo/places/profile?placeId&name?&lat?&lng?` | Perfil da place page (Google + catálogo local: nota, fotos, redes, horários) |
| GET | `/geo/places/menu?placeId&name?&lat?&lng?` | Cardápio da place page (categorias + itens com preço/descrição/foto). Sem cadastro → `categories: []` |
| GET | `/geo/places/menu/photo/:file` | Foto do cardápio (pública, cache 7 dias; arquivos de `prisma/data/menu_images/`) |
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
| DELETE | `/admin/services/:id` | Remove permanentemente a corrida e seus registros relacionados, notificações e auditoria (inclusive ofertas); zera os saldos pendentes agregados do passageiro |
| GET | `/admin/audit-logs?take` | Logs de auditoria (ordem desc) |
| GET | `/admin/verification/cases?status` | Casos de verificação (com assets, sem chaves S3) |
| POST | `/admin/verification/cases/:id/approve` | Aprova verificação |
| POST | `/admin/verification/cases/:id/reject` | Rejeita verificação |

> A exclusão não estorna pagamentos nem apaga registros no processador externo, e não pode recolher notificações já entregues.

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
