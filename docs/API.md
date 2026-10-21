# 📚 API — VeloDireto Backend

Documentação completa dos endpoints REST e WebSocket.

- **Base URL:** `http://localhost:3001/api/v1`
- **Autenticação:** `Authorization: Bearer <JWT>` (emitido em `POST /auth/login` ou `POST /auth/register`)
- **Content-Type:** `application/json`
- **Formato de erro:** `{ "error": "mensagem" }` com status HTTP adequado (400/401/403/404/409/410/429/500)

## Papéis (roles)

| Role | Descrição |
|------|-----------|
| `CLIENT` | Passageiro — cria e acompanha solicitações, escolhe o pagamento e avalia |
| `PROVIDER` | Motorista — publica serviços, faz ofertas, executa corridas, confirma pagamento |
| `ADMIN` | Painel de operações — métricas, moderação, verificação, auditoria |

> O cadastro de passageiro cria uma conta `CLIENT`. O cadastro de motorista cria o usuário como `PROVIDER` e seu perfil na mesma transação, sem iniciar onboarding Stripe. O motorista conecta a conta Mercado Pago e seleciona a Point no perfil.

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
| POST | `/auth/register/provider` | — | Cria usuário `PROVIDER` e perfil de motorista atomicamente. Body: `{ name, email, phone, password }`. Retorna `201` com `{ token, user, provider }`. |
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
| POST | `/users/me/provider` | ✅ CLIENT | Cria o perfil de motorista sem dados Stripe e retorna uma sessão `PROVIDER`. Body opcional: `{ bio?, serviceAreaRadiusKm? }`. |
| DELETE | `/users/me` | ✅ | Desativa conta + perfil de prestador (se houver) |

---

## 4. Providers (`/providers`) — papéis indicados

| Método | Rota | Auth | Descrição |
|--------|------|------|-----------|
| GET | `/providers/me` | PROVIDER | Perfil completo do prestador (veículo, rating, disponibilidade) |
| PUT | `/providers/me` | PROVIDER | Atualiza perfil. Body: `{ bio?, serviceAreaRadiusKm?, vehicleType?, vehicleModel?, vehicleColor?, vehiclePlate? }` |
| GET | `/providers/history` | PROVIDER | Histórico de corridas do prestador (com preço combinado) |
| GET | `/providers/earnings` | PROVIDER | Ganhos: `{ received, pending, completedTrips, method }` |
| POST | `/providers/become` | CLIENT | Alternativa de cadastro de motorista sem onboarding Stripe. Body opcional: `{ bio?, serviceAreaRadiusKm? }`. |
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
| POST | `/services/quote` | CLIENT | Calcula e assina por 5 minutos a cotação para categoria, endereços, coordenadas e pagamento. Body: `{ category, originAddress, originLat, originLng, destAddress, destLat, destLng, paymentMethod }`. Retorna tarifa-base, saldos anteriores, total, distância/duração e `fareQuoteToken`. |
| POST | `/services` | CLIENT | Cria solicitação com a cotação confirmada. Com `RIDE_POINT_ONLY=true` (padrão), `paymentMethod` deve ser `MERCADOPAGO_POINT`. O servidor rejeita token expirado ou divergente; a corrida só é despachada com a tarifa e a rota assinadas. |
| GET | `/services` | ✅ | Lista por papel: CLIENT vê as próprias, PROVIDER vê PENDING/OFFERED, ADMIN tudo |
| GET | `/services/:id` | ✅ | Detalhe (participantes e ADMIN) |
| POST | `/services/:id/locations` | CLIENT dono ou PROVIDER atribuído | Sincroniza lote de 1–100 pontos `{ points: [{ id, lat, lng, capturedAt }] }`; IDs repetidos são ignorados e pontos fora da janela de 30 dias são rejeitados |
| POST | `/services/offers/:offerId/accept-provider` | PROVIDER | Motorista aceita oferta do radar (transação serializável, 1 corrida ativa por prestador) |
| POST | `/services/offers/:offerId/decline` | PROVIDER | Motorista recusa a oferta privada do radar |
| POST | `/services/:id/route-change` | CLIENT dono da corrida | Altera e registra o destino durante `IN_PROGRESS`; não altera a tarifa confirmada. Body: `{ destAddress, destLat, destLng }` |
| POST | `/services/:id/stops` | CLIENT dono da corrida | Registra uma parada durante `IN_PROGRESS`; não altera a tarifa confirmada. Body: `{ destAddress, destLat, destLng }` |
| POST | `/services/:id/status` | ✅ participantes | Transição de status. Body: `{ status: ARRIVED\|IN_PROGRESS\|COMPLETED\|CANCELLED, reason? }` |
| POST | `/services/:id/payment-authorization` | CLIENT dono da corrida | Compatibilidade legada para corridas antigas com cartão; não é necessário nem usado por novas corridas Point. |
| POST | `/services/:id/payment` | PROVIDER | Compatibilidade para registrar dinheiro em fluxos legados. No fluxo Point, use o endpoint de fallback seguro abaixo. |
| POST | `/payments/mercadopago-point/rides/:id/point-order` | PROVIDER da corrida | Cria/reconcilia a ordem Point após o PIN de embarque. O pagamento é feito no terminal durante a corrida. |
| GET | `/payments/mercadopago-point/rides/:id/point-order` | Participante da corrida | Consulta o estado atual da ordem Point. |
| POST | `/payments/mercadopago-point/rides/:id/cash-fallback` | PROVIDER da corrida | Registra dinheiro somente após verificar que a ordem Point não foi aprovada e foi cancelada/expirada. |
| POST | `/services/:id/review` | ✅ participantes | Avaliação. Body: `{ rating: 1..5, comment? }` |

### Máquina de estados

```
PAYMENT_AUTHORIZING → PENDING → OFFERED → ACCEPTED → ARRIVED → IN_PROGRESS → COMPLETED
  \
   └── CANCELLED (cancelamento ou NO_DRIVER_FOUND após 5 min)
```

Os estados `PAYMENT_AUTHORIZING` e `CARD` permanecem para compatibilidade com corridas Stripe antigas. Novas corridas usam Point e não aguardam autorização de cartão: a ordem é criada depois da validação do PIN e o pagamento acontece no terminal durante a viagem.

Cada resposta de corrida contém `baseFare`, `routeDistanceM`, `routeDurationS`, `fareAdjustments[]` e `finalAmount`. A tarifa confirmada e os saldos anteriores que fazem parte do total ficam fixos na criação. Espera, desvios, paradas e mudança de destino não aumentam o valor desta versão.

O `startPin` é retornado somente ao passageiro da corrida depois que o motorista confirma a chegada (`ARRIVED`) e quando as regras de pagamento permitem iniciar o embarque. O PIN não é enviado ao motorista; ele o informa no app e o servidor valida o código antes de mudar a corrida para `IN_PROGRESS`.

Os apps capturam posição a cada 15 segundos enquanto a tela da corrida está ativa. Amostras ficam em fila local quando a conexão falha, são reenviadas em lotes idempotentes e mantêm `capturedAt` para a interface distinguir posição recente de posição desatualizada. A API remove pontos com mais de 30 dias durante a sincronização.

Os apps capturam posição a cada 15 segundos enquanto a tela da corrida está ativa. Amostras ficam em fila local quando a conexão falha, são reenviadas em lotes idempotentes e mantêm `capturedAt` para a interface distinguir posição recente de posição desatualizada. A API remove pontos com mais de 30 dias durante a sincronização.

## 5b. Payments (`/payments`)

Novos pagamentos usam exclusivamente Mercado Pago Point quando
`RIDE_POINT_ONLY=true` (padrão). O backend envia a ordem ao terminal depois da
validação do PIN; o passageiro paga presencialmente. A cobrança solicita
`marketplace_fee: 0.50` para a comissão fixa da plataforma. O uso de split em
produção depende de aprovação/configuração da conta Mercado Pago.

| Método | Rota | Auth | Descrição |
|---|---|---|---|
| GET | `/payments/mercadopago-point/provider/status` | PROVIDER | Estado da conta Mercado Pago e configuração Point. |
| POST | `/payments/mercadopago-point/provider/connect` | PROVIDER | Inicia OAuth Mercado Pago para o motorista. |
| GET | `/payments/mercadopago-point/provider/devices` | PROVIDER | Lista terminais Point conectados. |
| POST | `/payments/mercadopago-point/provider/device` | PROVIDER | Seleciona e ativa o terminal no modo PDV. |
| POST | `/payments/mercadopago-point/rides/:id/point-order` | PROVIDER da corrida | Cria/reconcilia a ordem Point após o PIN; a chave idempotente é reutilizada em tentativas incertas. |
| GET | `/payments/mercadopago-point/rides/:id/point-order` | Participante | Consulta o estado da ordem. |
| POST | `/payments/mercadopago-point/rides/:id/cash-fallback` | PROVIDER da corrida | Registra dinheiro apenas após confirmação de que a ordem Point foi cancelada/expirada e não foi paga. |
| POST | `/payments/mercadopago-point/webhook` | Assinatura Mercado Pago | Recebe notificações Point; o backend confirma o estado consultando o Mercado Pago. |
| * | `/payments/*` (Stripe) | — | Retorna `410 STRIPE_FLOW_RETIRED` no modo Point-only, exceto webhooks e páginas de retorno legadas. O processamento de webhooks Stripe permanece para corridas antigas. |

Veja [mercadopago-point-split.md](../backend/docs/mercadopago-point-split.md) para
configuração, fluxo de corrida, split e limites do fallback.
`POST /verification/provider/sync-stripe-documents` também retorna
`410 STRIPE_FLOW_RETIRED` no modo Point-only.

## 6. Geo (`/geo`) — ✅ requer auth (mapas custo zero via OSM)

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/geo/providers/nearby?lat&lng&radiusKm` | Prestadores disponíveis ordenados por distância (H3 + Haversine, posições ≤ 2min) |
| GET | `/geo/places/autocomplete?input&lat?&lng?&radius?` | Autocomplete (Nominatim; Google se `MAPS_PROVIDER=google`) |
| GET | `/geo/places/details?placeId` | Detalhes do lugar |
| GET | `/geo/places/profile?placeId&name?&lat?&lng?` | Perfil da place page (Google + catálogo local: nota, fotos, redes, horários) |
| GET | `/geo/places/menu?placeId&name?&lat?&lng?` | Cardápio da place page (categorias + itens com preço/descrição/foto). Sem cadastro → `categories: []` |
| POST | `/geo/places/public-links` | Cria ou atualiza o link permanente de um estabelecimento (autenticado); devolve seu `slug` |
| GET | `/geo/places/public-links/:slug` | Dados públicos do estabelecimento registrado |
| GET | `/geo/places/public-links/:slug/profile` | Perfil público de uma loja registrada |
| GET | `/geo/places/public-links/:slug/menu` | Cardápio público de uma loja registrada |
| GET | `/geo/places/menu/photo/:file` | Foto do cardápio (pública, cache 7 dias; arquivos de `prisma/data/menu_images/`) |
| GET | `/geo/reverse?lat&lng` | Geocodificação reversa |
| GET | `/geo/directions?originLat&originLng&destLat&destLng` | Rota: `{ encoded, distanceM, durationS, provider }` (OSRM) |
| GET | `/geo/pois?input&lat?&lng?&radius?` | POIs reais via Overpass (restaurantes, farmácias, postos…) |

Os endpoints públicos de loja aceitam somente slugs cadastrados pelo endpoint autenticado. O slug é único e permanece igual quando o nome da loja é atualizado.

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
