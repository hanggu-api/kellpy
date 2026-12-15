# Kelpy: migração completa para Cloudflare

## Objetivo

Executar no Cloudflare toda a API e operação de backend do Kelpy: cadastro e autenticação, usuários e perfis, corridas e estados, despacho e rede de motoristas, notificações e tempo real, pagamentos, verificação, arquivos, suporte, catálogo, administração, integrações e tarefas agendadas.

## Situação atual — 30/11/2026

- Desenvolvimento local usa Wrangler; os proxies de Pages e o Worker de conteúdo encaminham chamadas somente para Workers Cloudflare.
- Validação local após esta etapa: 868 testes do backend e 195 testes do Worker passaram; typecheck e build passaram; lint sem erros e com 17 avisos preexistentes.
- O backup D1 foi verificado antes da migration `1080_app_assets.sql`, que criou a tabela e o índice `AppAsset`; não há migrations pendentes.
- Worker `uber-backend` publicado na versão `655e87f6-6465-4c10-b60b-bde28fe9ca86`; `/api/v1/health` respondeu `200` após o deploy e a observação curta de logs filtrada por erros não registrou falhas.
- Worker `velodireto-store-autocomplete` publicado na versão `5afc029a-628b-4e04-99b9-2a9928e5e89b`, com bindings D1, R2 e Service Binding para `uber-backend`; o smoke test da rota de cardápio retornou `400` para requisição sem lugar, conforme validação esperada. O health check de `uber-backend` retornou `200`.
- A migração do repositório ainda não está concluída: módulos de API e artefatos de schema antigos permanecem até confirmar paridade de rotas e reconciliação de dados D1. A publicação do Worker não equivale à remoção desses módulos nem à conclusão do corte total.

## Plano de execução

- [ ] **Mapear paridade total:** inventariar endpoints, middlewares, tarefas, eventos WebSocket, integrações e segredos; manter matriz de rotas → Worker → testes, sem endpoints silenciosamente omitidos.
- [ ] **Completar modelo D1 e compatibilidade de dados:** comparar schemas, migrations e consultas Worker; definir migrations aditivas/reversíveis e importação apenas dos dados locais disponíveis. Não inventar dados nem desativar usuários/motoristas com backfill que misture aprovação de identidade e veículo.
- [ ] **Portar toda a API e regras de negócio:** cobrir cadastro/login/recuperação/perfis, permissões e administração, viagens/cotações/estados/redispatch, favorito e rede de motoristas, pagamentos/webhooks, verificação, localização, uploads, notificações, suporte, geografia, busca/catálogos e demais rotas da matriz.
- [ ] **Completar serviços Cloudflare:** Workers para HTTP, D1 para dados relacionais, Durable Objects para WebSocket/estado em tempo real, R2 para arquivos e Queues/Cron/Workflows para tarefas confiáveis; documentar e configurar segredos/bindings fora do código.
- [ ] **Preservar contratos do aplicativo:** validar caminhos, payloads, autenticação, eventos e códigos de erro; atualizar API e WebSocket no Flutter somente quando as rotas correspondentes estiverem cobertas, mantendo URLs de rollback configuráveis.
- [ ] **Validar staging por fluxo:** executar testes unitários/integração e smoke tests autenticados para cadastro, corrida completa e mudanças de estado, notificação/push, motorista favorito/rede, pagamentos e webhooks, arquivos, tarefas e fluxos administrativos; resolver divergências antes do corte.
- [ ] **Preparar e executar o corte Cloudflare:** revisar bindings/segredos, aplicar schema de produção com backup e plano de rollback, publicar Worker e cliente apontando para Cloudflare, monitorar health/logs/webhooks e testar jornadas críticas.
- [ ] **Verificação final (última etapa):** rodar testes, lint, typecheck e build de produção; conferir matriz 100% coberta, endpoints usados pelo Flutter, métricas e alertas; registrar limitações de dados históricos que não podem ser recuperados.

## Critérios de conclusão

- Todos os endpoints registrados em `backend/src/app.ts` têm implementação Cloudflare equivalente ou exceção explicitamente aprovada e documentada.
- Os fluxos operacionais usados pelo app passam testes em staging com dados de teste, incluindo estados de corrida e notificações em tempo real.
- Nenhuma credencial está versionada; bindings e segredos necessários estão configurados no ambiente Cloudflare alvo.
- O app usa Cloudflare para chamadas de API e WebSocket; o rollback está documentado e pode ser feito por configuração.
- Produção e staging são verificados sem apagar recursos ou dados preexistentes.

## Decisões e limites conhecidos

- O ambiente anterior está indisponível; o código local é a fonte de implementação. Dados que existam exclusivamente nesse ambiente não podem ser copiados enquanto ele permanecer fora do ar.
- D1 é o banco-alvo aprovado; a primeira validação ocorre em staging e o corte final pode ter uma janela curta de manutenção.
- Cloudflare será responsável pela aplicação backend, armazenamento, estado em tempo real e execução de tarefas. Serviços externos exigidos pelo produto (por exemplo, Mercado Pago, Stripe, Google Maps/Places, Firebase/push e identidade Apple/Google) continuam sendo provedores externos integrados, não passam a ser operados pela Cloudflare.
- Não alterar o endpoint do Flutter nem produção antes da paridade e validação dos fluxos críticos.
- Preservar toda alteração local preexistente e os recursos Cloudflare já criados.

## Estado confirmado do staging (2026-10-26)

- Worker `uber-backend-staging` responde HTTP 200 em `/health` e `/api/v1/health`.
- A migration isolada `1000_driver_favorite_network.sql` foi aplicada ao D1 de staging. O backfill que misturava aprovação de identidade com aprovação do veículo foi removido antes da aplicação.
- O Worker já foi ampliado para cadastro de cliente por e-mail ou telefone, cadastro atômico de motorista, perfil autenticado, logout e troca de senha com revogação de sessão. As senhas novas usam formato bcrypt compatível com o backend atual; hashes PBKDF2 antigos são aceitos e atualizados após login válido.
- Testes focados do Worker: 40 passaram; backend: 502 passaram; typechecks e build de produção passaram. ESLint passou sem erros, com 8 avisos preexistentes em outros trechos.
- A versão anterior `c0984a93-9a9a-4c35-8fd2-f0a3c542925d` validou health checks e rejeição de cadastro inválido com `400`.
- A cobertura acima valida o deploy e a validação inicial, mas não substitui um teste autenticado completo no D1 de staging.
- O Worker ainda não tem paridade completa com todos os módulos atuais, incluindo despacho de favorito/rede. O app não foi apontado ao Worker; nenhuma migration/deploy de produção foi executada.

## Novo incremento em andamento

- Incluído cadastro de contatos de confiança (até cinco, unique por usuário/telefone), atualização validada do perfil e token FCM, remoção de token duplicado entre usuários e conversão validada de cliente para motorista com atualização de papel e perfil em batch.
- Migration aditiva `1001_trusted_contacts.sql` cria a tabela, índice, chave estrangeira e gatilho de limite no D1 de staging; já aplicada.
- Worker staging foi atualizado para `39b27b71-46cc-4e4d-9c12-fa025d8d6b80`. Os health checks retornaram `200`, `/api/v1/users/me` sem token retornou `401` e o Wrangler confirmou que não há migrations pendentes.
- Validação local desta publicação: 502 testes do backend e 43 testes focados do Worker passaram; lint passou com 8 avisos preexistentes; typechecks e build de produção passaram. O bundle do Worker também passou no `wrangler deploy --dry-run`.
- Segredos listados no Worker staging: `JWT_SECRET`, `GOOGLE_PLACES_API_KEY`, `MAPBOX_ACCESS_TOKEN`, `MERCADO_PAGO_ACCESS_TOKEN`, `MERCADO_PAGO_PUBLIC_KEY`, `MERCADO_PAGO_WEBHOOK_SECRET` e `SUPABASE_ANON_KEY`. **`FIREBASE_SERVICE_ACCOUNT_JSON` ainda não aparece no ambiente staging**, então envio push FCM requer configuração pelo responsável; não copie segredos para o repositório.
- Recursos Cloudflare existentes incluem D1 `uber-db` e R2 `uber-assets` para produção; não publiquei Worker nem apliquei migrations de produção.

## Notificações e despacho de motoristas (validação local concluída)

- Corridas novas agora registram o motorista favorito em `ServiceRequest.preferredProviderId`. O Worker procura primeiro esse motorista por 10 segundos; se ele não estiver elegível, envia o aviso informativo ao favorito e tenta primeiro os motoristas conectados diretamente à rede. Sem candidatos na rede, usa motoristas próximos.
- O filtro de candidatos exige motorista ativo/disponível, veículo e identidade aprovados, localização atualizada nos últimos 2 minutos, categoria compatível, raio de atendimento e ausência de outra corrida ativa.
- Um Cron do Cloudflare executa a cada minuto para expirar ofertas, avisar os motoristas quando ofertas/corridas deixam de estar disponíveis e avançar para a rede ou para outros motoristas próximos. Recusa explícita também inicia o fallback sem esperar o Cron.
- Ofertas, recusas, expiração e cancelamentos passam a criar notificações persistidas, além de eventos nos Durable Objects e push FCM quando o secret/projeto Firebase estiver configurado. O app direciona toques nas notificações dos motoristas à tela inicial do motorista.
- A migration aditiva `1002_driver_dispatch_indexes.sql` cria índices para as consultas de localização recente e expiração. Aplicar somente ao D1 de staging durante validação; não foi aplicada em produção.
- O feed do motorista omite ofertas pendentes expiradas; uma tentativa de aceitar oferta expirada retorna `409`, encerra a oferta e inicia o fallback sem esperar o Cron.
- O Worker atende agora os endpoints essenciais de cotação (`POST /services/quote`), configuração de pagamento (`GET /services/pricing-config`), nova busca (`POST /services/:id/redispatch`), troca entre Point/dinheiro (`POST /services/:id/payment-method`) e confirmação de autorização já registrada (`POST /services/:id/payment-authorization`). Corridas `MERCADOPAGO_POINT` são aceitas no cadastro e encaminhadas ao despacho.
- A cotação Cloudflare usa a distância em linha reta e devolve `durationS: 0`/`routePolyline: null`; falta alinhá-la ao cálculo de rotas atual antes de afirmar paridade de preço/duração.
- A migration `1002` foi aplicada ao D1 de staging de forma idempotente; os dois índices que já existiam foram preservados. `wrangler d1 migrations list` confirmou que não restam migrations pendentes.
- Worker staging publicado em `208f5cb9-2371-4ac7-99c5-870b01aeb0f2` (`https://uber-backend-staging.carrobomebarato.workers.dev`). Health e `/api/v1/health` retornaram `200`; `/api/v1/services/pricing-config` retornou Point e CASH; cotação sem sessão retornou `401` como esperado.
- Build Flutter Web de staging disponível localmente em `app_flutter/build/web-staging`, gerado por `bash tools/build_flutter_web.sh staging`; sua configuração embutida foi conferida para API e WebSocket de staging. O build não foi publicado no Cloudflare Pages.
- Validação local: 506 testes do backend, mais 45 testes focados do Worker/despacho, passaram; lint passou com 8 avisos preexistentes; typecheck, build de produção do backend, dry-run do Worker e build Web Flutter de staging passaram.
- Ainda falta executar um smoke test autenticado de passageiro/motorista com contas de teste, testar pagamento Point ponta a ponta e completar rotas consumidas pelo app que ainda não existem no Worker (entre elas operações Point do motorista, segurança da corrida e liveness). O app/Pages de produção não foi apontado ao Worker.
- Nenhuma alteração foi publicada em produção. O envio FCM real também continua dependente de `FIREBASE_SERVICE_ACCOUNT_JSON`, que ainda não está configurado no staging.

## Perfil e operação do motorista no Cloudflare (2026-10-26)

- O Worker agora retorna o perfil do motorista com localização e serviços ativos, sem incluir credenciais Mercado Pago/Stripe criptografadas nem detalhes internos de erro do Connect.
- `GET /providers/readiness` valida perfil ativo, identidade aprovada, veículo aprovado e GPS atualizado nos últimos dois minutos. `PATCH /providers/availability` só permite ficar disponível quando todos esses requisitos passam; desligar disponibilidade continua permitido.
- `PUT /providers/me` valida os dados do veículo, atualiza marca/ano e exige nova aprovação — deixando o motorista indisponível — quando algum dado veicular muda. A categoria carro/moto também sincroniza os serviços ativos.
- `GET /providers/history` oferece até 50 corridas anteriores com o valor da oferta aceita; `GET /providers/earnings` calcula valores recebidos/pendentes e métricas diárias de atividade e distância.
- `PUT /providers/me/avatar` agora valida JPEG/PNG/WebP e limite de 512 KB antes de persistir a imagem e registrar auditoria.
- A migration aditiva `1003_provider_profile_fields.sql` adiciona ao D1 os campos de veículo e integrações que o schema de staging ainda não possuía; aplicada somente em `uber-db-staging`, sem modificar nem apagar dados existentes.
- Worker staging publicado em `ad8cc685-0391-47ab-afa7-895c3b2e7ac7`. `/health` e `/api/v1/health` responderam `200`; o Wrangler confirmou que não há migrations pendentes; o endpoint autenticado de prontidão rejeitou requisição sem token conforme esperado.
- Validação local: 506 testes backend + 46 testes do Worker passaram; lint sem erros (8 avisos preexistentes); typecheck, build de produção e `wrangler deploy --dry-run` passaram.
- Não executei chamadas autenticadas com conta persistente de staging, não publiquei o Flutter Pages e não alterei produção.

## Configuração do terminal Point do motorista no Cloudflare (2026-10-26)

- O Worker agora expõe `GET /payments/mercadopago-point/provider/status`, `GET /payments/mercadopago-point/provider/devices` e `POST /payments/mercadopago-point/provider/device/selection`.
- O status não expõe credenciais. A listagem renova tokens OAuth expirados e descriptografa credenciais `mpv1` com AES-GCM, compatível com o formato já usado pela API e com a chave compartilhada `MERCADOPAGO_ENCRYPTION_KEY`.
- A seleção exige que o terminal pertença à conta Mercado Pago do motorista. Ao trocar de terminal, o Worker bloqueia uma corrida ou pagamento Point pendente e coloca o motorista offline antes de gravar a seleção.
- O estado `configured` segue os campos Cloudflare `MERCADOPAGO_POINT_*`, com fallback para as configurações online `MERCADOPAGO_*` conforme o backend atual; nenhum segredo foi gravado no repositório.
- Worker staging publicado em `0f38c066-8738-42e8-992f-a47f9b6d2a5a`. Health respondeu `200`; a rota de status sem token respondeu `401`, confirmando que exige autenticação. O `wrangler tail` registrou as duas solicitações como `Ok`.
- Validação local: 506 testes do backend e 52 testes do Worker passaram; lint sem erros (8 avisos existentes); typecheck, build e `wrangler deploy --dry-run --config wrangler.staging.toml` passaram.
- Ainda faltam o OAuth de conexão/desconexão, ativação/desativação do modo PDV, cobranças avulsas do motorista e teste autenticado real com conta/terminal Mercado Pago configurados. O app e a produção continuam sem apontar para este Worker.

## Compartilhamento seguro do trajeto no Cloudflare (2026-10-26)

- O Worker implementa `POST /services/:id/share-link`, `DELETE /services/:id/share-link` e `GET /public/track/:token`, compatíveis com `RideSafetyService` do Flutter.
- O link é emitido apenas pelo passageiro dono da corrida em status compartilhável, usa token aleatório de 256 bits, persiste somente SHA-256, expira em 24 horas e pode ser revogado. O endpoint público valida expiração/revogação e limita os dados à corrida, veículo/localização do motorista e paradas; corrida concluída/cancelada não revela localização do motorista.
- A migration aditiva `1004_ride_share_access.sql` cria a tabela e índice em D1 de staging, sem alterar registros existentes. `wrangler d1 migrations list` confirmou que não há migrations pendentes.
- Worker staging publicado em `f7867f5f-7c05-4833-8e01-91d7cba5b9c9`. Health respondeu `200`, criação de link sem token respondeu `401`, token público inválido respondeu `404` e `wrangler tail` registrou as solicitações como `Ok`.
- Validação local: 506 testes do backend e 54 testes do Worker passaram; lint sem erros (8 avisos existentes); typecheck, build e dry-run passaram.
- Ainda falta validar o compartilhamento por uma sessão autenticada real. Produção não foi alterada.

## SOS do passageiro via Cloudflare (2026-10-26)

- O Worker implementa `POST /services/:id/sos`: valida passageiro, titularidade e estado da corrida, exige contatos de confiança, cria link de acompanhamento temporário e envia o SMS via Twilio.
- O envio trata sucesso parcial explicitamente: responde `202` quando todos os SMS são aceitos pelo provedor e `502` com contagens de aceitos/falhos quando há falhas. Também responde `503` se a integração ainda não estiver configurada.
- O envio real depende de configurar `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN` e `TWILIO_FROM_NUMBER` como secrets no Worker. Não há credenciais Twilio no repositório; chamadas reais ainda precisam ser testadas.
- O CORS agora permite `DELETE`, necessário para a revogação do link de compartilhamento no app web.
- Worker staging publicado em `3685adfe-22a9-431a-8d43-b3e11f1da295`. Health respondeu `200`, SOS sem sessão respondeu `401`, token público inválido respondeu `404` e preflight `DELETE` respondeu `204`. D1 remoto confirmou que não há migrations pendentes.
- Validação local: 506 testes do backend e 58 testes do Worker passaram; lint sem erros (8 avisos preexistentes); typecheck, build de produção e dry-run passaram.
- Ainda falta validar SOS e compartilhamento com sessão autenticada, configurar/testar Twilio e avançar nas rotas e integrações restantes. Produção e Flutter Pages não foram alterados.
