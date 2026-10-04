# Plano de migração do backend para Cloudflare

## Objetivo

Deixar o `app_flutter` funcionando exclusivamente com Cloudflare Workers, D1, R2, Workers AI e Durable Objects, removendo Express, Prisma, PostgreSQL local e o WebSocket `ws` somente após a validação de produção.

## Estado atual comprovado

- O Flutter ainda chama dezenas de rotas do backend Express em `API_BASE_URL`.
- `backend/wrangler.toml` possui D1, R2 e Workers AI, mas o entrypoint ainda importa Express/Prisma.
- O D1 remoto `uber-db` existe e está vazio, exceto a tabela interna `_cf_KV`.
- O R2 `uber-assets` existe.
- Não há Durable Object configurado.
- A função serverless existente não cobre o contrato completo do Flutter.

## Execução por fases

### 1. Fundação Cloudflare

- Criar um Worker nativo TypeScript, sem Express, Prisma ou APIs Node.
- Configurar bindings D1, R2, Workers AI e Durable Object no Wrangler.
- Criar secrets: autenticação, Mercado Pago, Mapbox/Google, Firebase ou substituto Cloudflare.
- Criar ambiente `staging` separado do Worker e do D1 de produção.
- Verificar com `wrangler deploy --dry-run` e `wrangler dev`.

**Aceite:** Worker responde healthcheck e não importa dependências de Node/Express.

### 2. Dados e segurança

- Converter o modelo Prisma/PostgreSQL para SQLite/D1.
- Criar migrations D1 versionadas para usuários, prestadores, corridas, ofertas, localização, avaliações, pagamentos, suporte e verificação.
- Definir índices, chaves estrangeiras, constraints e estratégia de idempotência.
- Migrar dados existentes com exportação, transformação e contagem de reconciliação.
- Aplicar autenticação e autorização no Worker; nunca confiar em `userId` enviado pelo app.
- Manter dados sensíveis fora de respostas públicas.

**Aceite:** banco staging vazio sobe do zero; importação compara totais e amostras; operações sem token retornam 401.

### 3. API compatível com o Flutter

- Reimplementar primeiro `/auth`, `/users`, `/services`, `/providers` e `/reviews`.
- Reimplementar transições `PENDING → OFFERED → ACCEPTED → ARRIVED → IN_PROGRESS → COMPLETED`, cancelamento, `MISSED_PICKUP`, PIN e espera.
- Reimplementar `/geo`, busca, farmácias, alimentos, suporte e aprendizado.
- Preservar os nomes dos campos, códigos HTTP e eventos atuais para evitar alteração simultânea no Flutter.
- Criar testes de contrato Worker ↔ Flutter para cada endpoint.

**Aceite:** matriz de endpoints sem lacunas e todos os testes de contrato passam no staging.

### 4. Tempo real

- Criar um Durable Object por corrida ou por região controlada.
- Usar WebSocket Hibernation API, autenticação no handshake e autorização de participação na corrida.
- Persistir estado crítico no D1; usar o Durable Object somente para coordenação e entrega.
- Implementar heartbeat, reconexão, ordenação de eventos, deduplicação e fallback HTTP.
- Manter eventos `service:accepted`, `service:status`, `service:waiting`, `location:update` e `service:payment`.

**Aceite:** passageiro e motorista recebem os mesmos estados em duas sessões, inclusive após reconexão e hibernação.

### 5. Pagamentos, arquivos e notificações

- Migrar checkout Mercado Pago para Worker com segredo em `wrangler secret`.
- Validar assinatura de webhook, valor no servidor, idempotência e estados `PENDING`, `PAID`, `FAILED`, `REFUNDED`.
- Migrar documentos e imagens para R2 com URLs assinadas e expiração.
- Substituir ou isolar FCM em um serviço compatível com Worker; nenhum segredo fica no Flutter.
- Auditar cada transição financeira e upload.

**Aceite:** sandbox prova Pix, cartão, repetição, timeout, valor divergente e webhook inválido.

### 6. Flutter e painel

- Trocar `ApiConfig` para a URL do Worker Cloudflare e `WsService` para `wss://...`.
- Remover chamadas legadas ao Express do fluxo principal.
- Manter polling apenas como recuperação de falha do WebSocket.
- Atualizar testes e armazenamento de corrida ativa.
- Apontar o painel web para o mesmo Worker.

**Aceite:** Flutter compila sem URL local, executa login, corrida completa, localização, pagamento e reabertura de corrida.

### 7. Publicação e corte

- Publicar staging e executar smoke/E2E.
- Fazer backup/export do banco antigo.
- Publicar produção com migração D1 e secrets confirmados.
- Fazer canário com tráfego controlado.
- Monitorar erros, latência, WebSocket, D1, R2 e pagamentos.
- Remover Express, Prisma, Docker e simuladores somente após janela de estabilidade e rollback documentado.

**Aceite final:** nenhum endpoint do Flutter aponta para backend antigo; Worker, D1, R2 e Durable Object estão ativos; fluxo real passou; rollback está testado.

## Regras de segurança

- Não aplicar migrations destrutivas no D1 de produção sem backup/export.
- Não usar `--force` em upgrades ou deploys sem validar staging.
- Não apagar `backend/` antes do corte aprovado.
- Não declarar produção pronta usando apenas `dry-run`, build ou teste unitário.

## Progresso atual

- [x] Wrangler autenticado e permissões D1/R2/Workers verificadas.
- [x] D1 de staging criado: `uber-db-staging` (`d9ac86c7-3949-4d99-961e-d5c46816ac92`).
- [x] R2 de staging criado: `uber-assets-staging`.
- [x] `wrangler.staging.toml` criado e dry-run validado.
- [x] Migration D1 inicial criada a partir do modelo atual e aplicada no staging (31 tabelas de negócio).
- [x] Worker nativo inicial criado com healthcheck, serviços básicos e transições condicionais.
- [x] Durable Object `RideRoom` criado e publicado no staging.
- [x] Staging publicado em `https://uber-backend-staging.carrobomebarato.workers.dev`.
- [x] Smoke test de health, autenticação, criação e listagem de corrida passou.
- [x] Worker aceita JWT HMAC de staging e sincroniza o usuário no D1.
- [x] Perfil/prestador, localização, avaliações, suporte, mapas básicos, farmácias básicas, uploads R2 e pagamentos básicos publicados no staging.
- [x] E2E remoto de dois usuários passou: criação, oferta, aceite, chegada, início e conclusão.
- [x] WebSocket remoto passou com participante aceito, outsider rejeitado e entrega entre dois sockets.
- [x] Flutter web compilado apontando para o Worker staging via `--dart-define`.
- [x] Flutter principal autentica e carrega perfil, FCM e localização pelo Worker Cloudflare.
- [x] APK debug foi compilado com `API_BASE_URL`/`WS_BASE_URL` do Worker, instalado e aberto no Android físico `moto g34 5G`.
- [x] Corrigida a configuração padrão do Flutter: `.env` e `ApiConfig` agora apontam para o Worker Cloudflare staging; `flutter run` confirmou `baseUrl: https://uber-backend-staging.carrobomebarato.workers.dev/api/v1` no Android físico.
- [x] Worker staging publicado novamente com endpoints de compatibilidade para IA, alimentação e aprendizado; análise/testes Flutter passam.
- [ ] Mercado Pago sandbox ainda bloqueado: a credencial configurada é de conta real (`APP_USR`); nenhum pedido real foi criado.
- [x] Webhook Mercado Pago direcionado ao Worker Cloudflare: `POST https://uber-backend-staging.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago` (staging). O endpoint valida `x-signature`, consulta a Order no Mercado Pago e atualiza D1 idempotentemente.
- [x] Corrigido o formato da assinatura Mercado Pago: `x-signature.v1` é HMAC-SHA256 hexadecimal, não Base64URL; webhook assinado validado remotamente com resposta `200`.
- [x] Lote de fundação/autenticação/corrida repetido após correção do payload mínimo de criação: health, registro, `/users/me`, perfil provider e criação de serviço passaram no Worker remoto.
- [x] E2E remoto cliente/prestador passou: oferta, aceite, `ARRIVED`, `IN_PROGRESS`, `COMPLETED` e pagamento `CASH` atualizado para `PAID` no D1.
- [ ] Rotas avançadas (food/IA/liveness/learning) têm compatibilidade inicial, mas ainda precisam paridade funcional completa e E2E dos fluxos reais.
- [x] `places_scraper` conectado ao backend remoto: grava direto no D1 staging via REST API (`places_scraper/cloudflare_d1.py`), dedup por `googlePlaceId` + cache `(nome, lat, lng)` e destino selecionável (`cloudflare|postgres|both`). Validado em 24/09 com farmácias de Imperatriz: 100 registros em `ImportedPlace`, 0 erros, reexecução 100% deduplicada.
- [ ] Produção não foi publicada e o backend antigo não foi removido até obter credencial sandbox, validar pagamentos e concluir E2E no dispositivo.
