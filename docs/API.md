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
| POST | `/services` | CLIENT | Cria solicitação. Body: `{ title, category?, originAddress, originLat, originLng, destAddress, destLat, destLng, paymentMethod, pixPrepaymentId? }`. `PIX` exige uma pré-cobrança aprovada e vinculada à mesma rota. `CARD` permanece pagamento na Point Smart 2. |
| GET | `/services` | ✅ | Lista por papel: CLIENT vê as próprias, PROVIDER vê PENDING/OFFERED, ADMIN tudo |
| GET | `/services/:id` | ✅ | Detalhe (participantes e ADMIN) |
| POST | `/services/:id/locations` | CLIENT dono ou PROVIDER atribuído | Sincroniza lote de 1–100 pontos `{ points: [{ id, lat, lng, capturedAt }] }`; IDs repetidos são ignorados e pontos fora da janela de 30 dias são rejeitados |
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

O `startPin` é retornado somente ao passageiro da corrida depois que o motorista confirma a chegada (`ARRIVED`) e quando as regras de pagamento permitem iniciar o embarque. O PIN não é enviado ao motorista; ele o informa no app e o servidor valida o código antes de mudar a corrida para `IN_PROGRESS`.

Os apps capturam posição a cada 15 segundos enquanto a tela da corrida está ativa. Amostras ficam em fila local quando a conexão falha, são reenviadas em lotes idempotentes e mantêm `capturedAt` para a interface distinguir posição recente de posição desatualizada. A API remove pontos com mais de 30 dias durante a sincronização.

## 5b. Payments (`/payments`)

| Método | Rota | Auth | Descrição |
|---|---|---|---|
| GET | `/payments/public-config` | Público | Retorna `{ provider: "stripe", publishableKey, pixEnabled, payoutsEnabled }`; nenhuma chave secreta é exposta. |
| GET | `/payments/cards` | CLIENT | Lista cartões Stripe salvos e indica o padrão. Retorna somente bandeira, últimos quatro dígitos e validade. |
| POST | `/payments/cards/setup-intent` | CLIENT | Exige `{ consent: true }` e cria um SetupIntent `off_session`; a chave secreta fica no backend. |
| POST | `/payments/cards/:cardId/default` | CLIENT dono do cartão | Seleciona o cartão padrão para autorizações e cobranças futuras. |
| DELETE | `/payments/cards/:cardId` | CLIENT dono do cartão | Desvincula o cartão da conta Stripe do passageiro. |
| POST | `/payments/checkout/:serviceId` | CLIENT dono da corrida | Somente para corridas legadas com `paymentGateway: "STRIPE"` e após `COMPLETED`: cria Pix Stripe ou permite retentar cartão Stripe. Corridas Mercado Pago e PagBank usam os fluxos próprios do gateway selecionado. |
| POST | `/payments/connect/onboarding-link` | PROVIDER | Cria/reutiliza a conta Stripe Connect do motorista e retorna link de cadastro. |
| GET | `/payments/connect/status` | PROVIDER | Informa se a conta Stripe está conectada e habilitada para receber transferências. |
| POST | `/payments/webhooks/stripe` | Stripe + assinatura | Valida a assinatura do evento com o corpo original. Confirma cartões salvos, pré-autorizações e cobranças; transferências e payouts a motoristas ficam desativados por padrão. |
| POST | `/payments/pix/verify` | CLIENT dono da corrida | Consulta o estado persistido do pagamento. |

As rotas Stripe desta seção são mantidas para compatibilidade com pagamentos legados e não definem os meios de pagamento de novas corridas. Novas corridas usam somente os métodos habilitados para o gateway de pagamentos selecionado; no Mercado Pago, o cartão online usa Checkout Transparente dentro do app e o Pix é pré-pago pela plataforma.

### Stripe e Connect

Cartões Stripe ainda podem ser gerenciados na Carteira e são mantidos para compatibilidade com pagamentos legados. Eles não são uma forma de pagamento de novas corridas. A Carteira também pode tokenizar e salvar cartões em um customer Mercado Pago da plataforma, mas esses cartões ainda não são usados para cobrar corridas automaticamente: o pagamento da corrida é feito com OAuth do motorista, e a compatibilidade entre o customer/cartão da plataforma e o split do vendedor não está confirmada.

Como o motorista só é conhecido depois do despacho, o backend cobra na conta da plataforma. Transferir valores ao motorista por Stripe Connect é opcional e fica desativado por padrão; cadastro e aceite de corridas não exigem onboarding Connect nesta etapa. Quando transferências forem habilitadas intencionalmente, a plataforma retém a taxa fixa configurada e as tarifas de processamento Stripe são cobradas conforme a configuração da conta Stripe.

Configure as variáveis Stripe no ambiente do backend: `STRIPE_SECRET_KEY`, `STRIPE_PUBLISHABLE_KEY` e `STRIPE_WEBHOOK_SECRET`. Pix fica desabilitado por padrão; habilite `STRIPE_PIX_ENABLED=true` somente depois de confirmar que Pix está disponível na conta Stripe. Repasses ficam desabilitados por padrão (`STRIPE_PAYOUTS_ENABLED=false`); para ativá-los em sandbox, habilite explicitamente `STRIPE_PAYOUTS_ENABLED=true`, e para ativá-los com chave live também é exigido `STRIPE_LIVE_PAYOUTS_ENABLED=true`. `STRIPE_APPLICATION_FEE_CENTS` usa 50 por padrão e só se aplica quando houver transferência. Registre no Stripe os eventos `setup_intent.succeeded`, `payment_intent.amount_capturable_updated`, `payment_intent.payment_failed`, `payment_intent.canceled` e `payment_intent.succeeded` em `/api/v1/payments/webhooks/stripe` para os ambientes de staging e produção.

Antes de iniciar o backend, aplique as migrations aditivas `20261004120000_stripe_connect_account`, `20261004143000_stripe_saved_cards` e `20261004150000_stripe_off_session_consent` com `cd backend && npx prisma migrate deploy`. A chave secreta e o segredo de webhook ficam somente no backend; os clientes recebem apenas a chave publicável e o segredo de uso imediato do SetupIntent/PaymentIntent.

No Worker Cloudflare, aplique a migration D1 `0011_stripe_payments.sql` em cada banco antes de ativar as rotas Stripe. Os dados do cartão são informados nos componentes Stripe hospedados; o app não envia PAN nem CVV ao backend.

### Checkout Transparente Mercado Pago (POC)

O passageiro seleciona `MP_CHECKOUT` para cartão de crédito online; `CARD` continua sendo pagamento na Point Smart 2. Após a corrida ser concluída, o app chama `GET /payments/mercadopago/rides/:serviceId/card-config` para obter a chave pública da conta OAuth do motorista e o valor final. Para tokenizar, usa `createCardToken` do SDK oficial MercadoPago.js e inclui `identificationType: "CPF"` e o CPF do titular; envia depois o token de uso imediato, método, emissor e CPF a `POST /payments/mercadopago/rides/:serviceId/card`. O WebView carrega o formulário com a origem HTTPS oficial do app, exigida pelo SDK para processar dados de cartão. O app não redireciona o passageiro para Checkout Pro. O backend cria o pagamento na conta conectada do motorista com chave de idempotência e só confirma quando a resposta do Mercado Pago corresponde ao ID, corrida, valor em centavos, moeda BRL e tipo `credit_card`; o estado pode ser consultado em `GET /payments/mercadopago/rides/:serviceId/status`. PAN, CVV e token de cartão não são persistidos pelo backend. Este fluxo solicita os dados do cartão para cada pagamento: não cobra automaticamente um cartão salvo na carteira.

O endpoint legado `/payments/mercadopago/rides/:serviceId/checkout-pro` permanece temporariamente para compatibilidade, mas o app atual não o chama. Para a prova de conceito real, `RIDE_FARE_POC_CENTS=50` fixa o total cobrado em R$ 0,50 para as novas corridas em produção; use `RIDE_FARE_POC_CENTS=0` para desativar. O valor fixo prevalece durante essa opção sobre adicionais e saldos pendentes da corrida; saldos anteriores não são consumidos nem apagados. Configure uma URL HTTPS Mercado Pago Redirect URI terminada em `/callback` ou `/oauth/callback`. O pagamento é criado na conta Mercado Pago conectada do motorista e envia `marketplace_fee` conforme a taxa de plataforma configurada (2,5%).

### Carteira Mercado Pago (cartões salvos)

O sandbox da Carteira deve usar o par Public Key e Access Token exibido em **Suas integrações > aplicação > Testes > Credenciais de teste**. O prefixo `APP_USR-` também pode aparecer nessa tela; não determine o ambiente pelo prefixo isoladamente. A VPS confirmou que o token configurado pertence a uma conta marcada `test_user`, mas a API respondeu à criação de customer com HTTP 401, `cause.code=300`, `Unauthorized use of live credentials`. Esse texto é uma resposta do Mercado Pago e, por si só, não demonstra que as credenciais foram copiadas da seção errada. Ao substituir a aplicação integrada, atualize também `MERCADOPAGO_CLIENT_ID` e `MERCADOPAGO_CLIENT_SECRET`, usados no OAuth dos motoristas; mantenha `MERCADOPAGO_REDIRECT_URI` e cadastre a mesma URL de callback na nova aplicação. O script `tools/configure_mercadopago_sandbox_credentials.sh` solicita Public Key, Access Token, Client ID e Client Secret sem exibir os segredos, faz backup protegido e grava o conjunto no `.env` da VPS. Consulte [Credenciais oficiais](https://www.mercadopago.com.br/developers/pt/docs/your-integrations/credentials), [Contas de teste](https://www.mercadopago.com.br/developers/pt/docs/your-integrations/test/accounts) e a [referência OpenAPI Customers/Cards](https://github.com/mercadopago/openapi/blob/master/by-product/customers/spec3.yaml).

O app móvel pode listar, tokenizar, salvar e remover cartões do passageiro na conta Mercado Pago da plataforma. A tela coleta os dados localmente no WebView e usa o SDK oficial MercadoPago.js `createCardToken`; somente o token de uso único é enviado ao backend. O servidor guarda a associação do usuário ao customer e registra data/versão do consentimento; nunca persiste PAN ou CVV. A chave pública é retornada por `GET /payments/mercadopago/cards/config`. Em sandbox, use exatamente o par mostrado na seção **Credenciais de teste** da aplicação e `MERCADOPAGO_SANDBOX_MODE=true`; não exija um prefixo específico, pois a seção pode mostrar chaves `APP_USR-`. Em produção, use o par de produção da mesma aplicação, `MERCADOPAGO_SANDBOX_MODE=false` e somente habilite cadastro de cartões após aprovar os requisitos de conformidade. Em sandbox, os passageiros mantêm suas contas Flowai normais e usam cartões de teste do Mercado Pago; para criar customer na API de teste, o backend usa um e-mail `test_payer_<id>@testuser.com` derivado do ID interno do passageiro, em vez de enviar o e-mail real ao Mercado Pago. Em produção, é usado o e-mail real da conta e o cadastro também exige `MERCADOPAGO_SAVED_CARDS_ENABLED=true`. Consulte [Credenciais](https://www.mercadopago.com.br/developers/pt/docs/your-integrations/credentials), [Contas de teste](https://www.mercadopago.com.br/developers/pt/docs/your-integrations/test/accounts) e [Cartões de teste](https://www.mercadopago.com.br/developers/pt/docs/your-integrations/test/cards).

O endpoint de configuração informa `reason` sem expor valores: `credentials_missing`, `production_gate_disabled` ou `null` quando habilitado. Depois de corrigir as variáveis seguras do servidor, use “Atualizar configuração” na Carteira; o app não precisa ser reinstalado para receber o novo estado. Se um customer antigo for recusado com HTTP 401 em sandbox, o salvamento cria/reutiliza o customer de teste correto e só atualiza a associação local depois que o cartão for aceito; esse reparo nunca é executado em produção. Se a API recusar as credenciais da plataforma com HTTP 401/403 ao criar ou acessar o customer, a rota retorna `MERCADOPAGO_CREDENTIALS_REJECTED`, sem trocar a associação local. Configure o par Access Token/Public Key da mesma aplicação e ambiente no painel Mercado Pago; a conta do passageiro Flowai não precisa ser uma conta Mercado Pago.

Rotas autenticadas como CLIENT: `GET /payments/mercadopago/cards` lista apenas metadados mascarados; `POST /payments/mercadopago/cards` exige `{ token, consent: true }`; `DELETE /payments/mercadopago/cards/:cardId` remove o cartão salvo no customer do próprio passageiro. A relação de customer usa a tabela existente `MercadoPagoCustomer`; a migration `20261013103000_mercadopago_card_storage_consent` adiciona apenas os campos de auditoria do consentimento.

As chamadas da Carteira enviam `X-Request-Id`; falhas de cartão retornam `diagnostics` com operação, status, códigos e referências do backend/Mercado Pago, quando disponíveis. O app exibe essas informações na Carteira e no log de diagnóstico, omitindo o token e redigindo números de cartão, e-mails e credenciais.

**Atenção:** a referência OpenAPI oficial de customers/cartões declara que salvar cartões traz a integração para o escopo PCI DSS. A configuração de produção permanece desabilitada por padrão e não deve ser ativada antes de avaliar e aprovar os requisitos de conformidade aplicáveis. O cartão salvo fica na conta da plataforma, enquanto a cobrança atual da corrida usa a conta OAuth do motorista. Portanto, salvar cartão não habilita cobrança automática nem split de 2,5%; isso requer validação adicional do Mercado Pago. Fontes oficiais: [OpenAPI Customers/Cards](https://github.com/mercadopago/openapi/blob/master/by-product/customers/spec3.yaml) e [MercadoPago.js SDK](https://github.com/mercadopago/sdk-js/blob/master/docs/core-methods.md).

### Pix pré-pago Mercado Pago (POC)

Para novas corridas `PIX`, o app cria uma cobrança antes de solicitar motorista com `POST /payments/mercadopago/rides/pix-prepayments` (envia `Idempotency-Key` e categoria/endereço/coordenadas). O backend cria o Pix na conta da plataforma usando `MERCADOPAGO_PLATFORM_ACCESS_TOKEN` e retorna `prepaymentId`, valor, QR/código copia e cola e expiração. O app consulta `GET /payments/mercadopago/rides/pix-prepayments/:prepaymentId/status`; a aprovação é conferida diretamente com o Mercado Pago no servidor. Somente depois de `PAID` o app envia `POST /services` com `paymentMethod: "PIX"` e `pixPrepaymentId`; o backend valida passageiro, valor e hash da rota, reivindica a cobrança dentro da transação e só então despacha a corrida.

Quando uma corrida Pix é cancelada antes de concluir, inclusive por falta de motorista, o worker do backend detecta o caso e solicita reembolso idempotente ao Mercado Pago, com retentativas e backoff para falhas transitórias. Pix pago sem corrida vinculada também é reembolsado após a janela de expiração. Após a conclusão, o painel administrativo em `/pix-settlements` lista os valores devidos; o operador informa a referência de um repasse feito manualmente. A baixa só registra a operação para auditoria e não movimenta dinheiro. O modelo não usa split ou transferência automática. A migration aditiva `20261009223000_mercadopago_pix_precharge` precisa ser aplicada antes de ativar essa versão; valide cobrança e reembolso com as credenciais apropriadas antes de habilitar em produção.

---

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
