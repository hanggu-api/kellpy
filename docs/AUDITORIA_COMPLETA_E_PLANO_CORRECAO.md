# Auditoria do projeto e plano de correção

Data da primeira rodada: 24/09/2026

## Escopo e método

O repositório contém backend Express/Prisma, painel React/Vite, aplicativo Flutter principal (`app_flutter`), um esqueleto Flutter secundário (`mobile_app`), o projeto independente `autoalinha`, migrations, scripts e integrações externas.

A revisão será feita por lotes rastreáveis: cada lote identifica o contrato, lê a implementação dos dois lados, executa o teste mais barato disponível e classifica o resultado como **comprovado**, **parcial** ou **não comprovado**. O código auditável medido nesta rodada soma aproximadamente 31.746 linhas de TypeScript, Dart e SQL.

## Linha de base executada

- Backend: `npm test` passou com 21 arquivos e 67 testes.
- Backend: `npm run typecheck` passou.
- Painel web: `npm run build` passou.
- Flutter principal: `flutter test` passou.
- Flutter principal: `flutter analyze` reportou 33 achados de lint/depreciação; a análise também sofreu falha operacional de limite de arquivos em uma execução anterior, portanto ainda falta uma execução limpa documentada.
- `git diff --check` encontrou whitespace final em `app_flutter/lib/screens/shared/login_screen.dart`; há alterações locais pré-existentes e elas foram preservadas.

## O que já está comprovado

### Fluxo de corrida

O backend e o Flutter compartilham os eventos `service:accepted`, `service:status`, `service:waiting` e `location:update`. A tela de status mantém polling de 3 segundos como fallback, reconecta o WebSocket, atualiza a posição do motorista e abre a avaliação após `COMPLETED`.

O WebSocket valida token, usuário ativo, versão da sessão e participação na corrida antes de adicionar o cliente à sala. O aceite do motorista usa transação serializável e impede aceite duplicado.

### Qualidade local

Há testes unitários para autenticação, autorização, transições de status, WebSocket, cotação, cancelamento, geolocalização, pagamentos Mercado Pago e serviços de busca. Também há testes Flutter para contrato de eventos, provider e busca de endereços.

## Lacunas e riscos encontrados

### P0: bloquear antes de produção

1. **CORS contradiz a configuração de produção.** `backend/src/app.ts` usa `cors({ origin: true, credentials: true })`, aceitando a origem recebida, enquanto `backend/src/lib/config.ts` calcula uma lista restrita. A lista não controla o middleware real.
2. **Segredo JWT possui fallback fraco.** `backend/src/lib/config.ts` usa `uber_dev_secret_change_me` quando a variável não existe. Produção valida o segredo apenas quando `NODE_ENV=production`; o deploy precisa garantir essa variável e esse modo.
3. **Token público Mapbox está embutido no app.** Não é segredo de servidor, mas deve ter restrições de domínio/pacote e orçamento. Chaves Firebase/Google também precisam de restrições no provedor.
4. **Pagamento externo ainda não está homologado.** Existem checkout, idempotência e webhook no código, mas os testes atuais não provam Pix/cartão contra Mercado Pago real, repetição de webhook, reconciliação ou falha de rede.

### P1: validar o fluxo principal em integração

1. Executar duas sessões reais: passageiro e motorista, cobrindo `PENDING -> OFFERED -> ACCEPTED -> ARRIVED -> IN_PROGRESS -> COMPLETED`.
2. Validar `MISSED_PICKUP`, retorno a `ACCEPTED`, PIN inválido/correto, cancelamento por cada ator e cálculo de espera.
3. Desligar/reconectar o WebSocket em cada estado e confirmar que o polling restaura o mesmo estado.
4. Reabrir o app com corrida ativa e após conclusão; confirmar persistência e limpeza da corrida ativa.
5. Confirmar push com app fechado, incluindo aceite, chegada, início, conclusão e cancelamento.

### P1: contratos e dados

1. Comparar todos os DTOs de `ServiceRequest` entre Prisma, rotas, `service_model.dart` e painel web.
2. Validar migrations em banco vazio e banco já atualizado; não usar reset como prova de migração segura.
3. Testar concorrência de aceite, cancelamento e mudança de status com duas requisições simultâneas.
4. Confirmar que PIN, localização sensível e dados de pagamento não aparecem em listagens de usuários sem autorização.

### P2: qualidade e manutenção

1. Corrigir os 33 lints/depreciações Flutter depois que o fluxo integrado estiver verde.
2. Adicionar testes de contrato HTTP e um E2E isolado com banco descartável.
3. Executar lint do backend e verificar scripts de deploy, Docker, healthcheck e logs sem tokens.
4. Remover ou marcar explicitamente `mobile_app` como protótipo; ele contém apenas uma tela placeholder e não deve entrar no release.
5. Auditar `autoalinha` e scripts de scraping separadamente, pois não fazem parte do fluxo principal de corrida.

## Plano de execução

### Fase 1 — segurança e ambiente

- Corrigir o middleware CORS para usar `config.corsOrigins` em produção.
- Falhar o processo quando produção não tiver `NODE_ENV`, `JWT_SECRET`, banco e credenciais obrigatórias.
- Revisar tokens públicos, Android package/SHA, secrets ignorados e arquivos de assinatura.
- Confirmar domínio HTTPS, WebSocket seguro, healthcheck e uma única API apontada pelo app.

**Aceite:** origem não autorizada recebe bloqueio; produção não inicia com segredo ausente; app e API usam o mesmo ambiente.

### Fase 2 — corrida ponta a ponta

- Executar e registrar o roteiro passageiro–motorista completo.
- Corrigir somente os contratos que falharem no roteiro.
- Repetir o roteiro com perda de rede, corrida reaberta e app em background.

**Aceite:** os dois participantes veem os mesmos estados, sem avanço automático indevido e sem perda após reconexão.

### Fase 3 — pagamentos e efeitos externos

- Testar Pix e cartão em sandbox, webhook assinado, webhook repetido, valor divergente e timeout.
- Verificar estados `PENDING`, `PAID`, `FAILED` e comportamento de corrida em dinheiro.
- Confirmar notificações e auditoria para cada transição financeira.

**Aceite:** nenhuma cobrança duplicada; valor recebido é conferido no servidor; webhook não assinado não altera dados.

### Fase 4 — dados, painel e secundários

- Fechar matriz Prisma/API/Flutter/web.
- Validar migrations e concorrência.
- Revisar painel administrativo, verificações, farmácias, alimentos, busca e suporte.
- Decidir formalmente o destino de `mobile_app` e auditar `autoalinha` em lote separado.

### Fase 5 — release

- Rodar typecheck, lint, testes, build Flutter, build web e E2E em ambiente limpo.
- Fazer teste visual em Android e iOS, GPS, permissões, push e atualização em background.
- Criar checklist de rollback, observabilidade, suporte e publicação.

## Próximo lote recomendado

O próximo lote deve corrigir e testar primeiro o CORS e a configuração de produção, depois executar o roteiro integrado da corrida com duas sessões. Não considerar o app pronto para investidores ou loja apenas porque os testes unitários e builds locais passaram.

## Execução da segunda rodada

- CORS e configuração de produção foram reforçados: produção exige `JWT_SECRET`, `DATABASE_URL` e `CORS_ORIGIN`; o desenvolvimento mantém origens dinâmicas compatíveis com credenciais.
- O healthcheck da API foi adicionado ao Compose da VPS e a rota de lugares deixou de registrar parâmetros de busca no stdout.
- O contrato de listagem de corridas ganhou teste HTTP para valores financeiros normalizados e para não expor `startPin`.
- `flutter analyze` está limpo e `flutter test` passou com 16 testes.
- O banco local informa que a migration `20260922100000_ride_quote_and_adjustments` está aplicada, mas seu checksum registrado difere do arquivo local. Isso é um bloqueio para declarar as migrations reconciliadas; não deve ser resolvido editando silenciosamente uma migration já aplicada.
- `npm audit fix` reduziu as vulnerabilidades reportadas de 15 para 12 sem upgrades breaking; as restantes exigem atualização major de Vite, React Router e Firebase Admin.
- O Compose local foi validado. O Compose da VPS não foi iniciado porque depende do arquivo secreto `deploy/vps/.env`, ausente por design; falta validar o deploy em uma VPS com credenciais reais.
- A migração para Cloudflare Workers/D1 ainda não pode ser considerada concluída: o D1 remoto `uber-db` está vazio, contendo apenas `_cf_KV`, enquanto o Worker atual ainda importa Express/Prisma. O R2 `uber-assets` existe, mas não há ainda Durable Object nem paridade das rotas/pagamentos/uploads. O Flutter não deve ser apontado para esse Worker até essa paridade ser implementada e testada.

O plano técnico detalhado da migração está em [`cloudflare-migration-plan.md`](../cloudflare-migration-plan.md).

## Execução da terceira rodada — linha de base e correções

A auditoria apontava como pendentes a linha de base verde e o roteiro integrado da corrida. Ambos foram executados e revelaram defeitos reais.

### Linha de base

- Backend: `npm test` com 25 arquivos e 85 testes aprovados; `npm run typecheck` e `npm run typecheck:worker` aprovados; `npm run lint` sem erros (10 avisos de variáveis não usadas).
- Painel web: `npm run build` aprovado.
- Flutter principal: `flutter test` com 28 testes aprovados.
- Banco local: `prisma migrate status` informa 33 migrations e schema atualizado. A divergência de checksum de `20260922100000_ride_quote_and_adjustments` registrada na rodada anterior não se reproduz.

### Defeitos corrigidos

1. **`typecheck` do Node estava quebrado.** `src/lib/rideEvents.ts` usava o tipo global `DurableObjectNamespace`, que só existe via `@cloudflare/workers-types` e não é carregado pelo `tsconfig.json` do Node. O arquivo passou a declarar o contrato estrutural mínimo (`RideRoomNamespace`/`RideRoomStub`), compatível com os dois tsconfig.
2. **`npm run lint` estava quebrado.** `src/worker.ts` e `src/rideRoom.ts` não pertencem ao `tsconfig.json` do projeto configurado no parser, produzindo erros de "file was not found in any of the provided project(s)". O `eslint.config.mjs` ganhou um bloco específico para esses dois entrypoints usando `tsconfig.worker.json`.
3. **O roteiro de fluxo estava truncado.** `scripts/ride_flow_check.py` declarava a função `check()` e encerrava sem executar nenhum cenário, sempre com sucesso. O `BASE` fixo no staging foi tornado configurável por `RIDE_FLOW_BASE`, e o roteiro passou a cobrir 25 verificações com código de saída por resultado.
4. **O motorista não conseguia voltar ao ponto após passar dele.** A tabela de transições permite `MISSED_PICKUP → ACCEPTED`, mas `statusSchema` não aceitava `ACCEPTED` e `canChangeServiceStatus` não tinha a regra. As duas camadas foram corrigidas, com teste de unidade cobrindo passageiro, motorista não designado e origem inválida da transição.
5. **A proximidade do motorista promovia a corrida para `ARRIVED` sem o motor de status.** `POST /providers/location` executava um `updateMany` que mudava `ACCEPTED → ARRIVED` ao detecting o motorista a menos de 80 m. Isso burrava a auditoria, gerava dois push conflitantes e tornava a confirmação explícita do motorista um no-op com HTTP 403. A rota agora apenas notifica a proximidade; a chegada só vale pela confirmação em `/services/:id/status`, que valida raio, frescor da localização, auditoria e evento. Coberto por `src/routes/providers.location.test.ts`, que falha se a promoção automática voltar.

### Verificação integrada

O roteiro completo foi executado contra o backend local com PostgreSQL e aprovada em todas as 25 verificações: passageiro não auto-avança, motorista não designado é rejeitado, chegada fora do raio é recusada, `MISSED_PICKUP` e o retorno a `ACCEPTED` funcionam, chegada dentro do raio é aceita, `IN_PROGRESS` exige PIN correto, o PIN não vaza ao motorista, a franquia de espera de 2 min é respeitada e a taxa é cobrada acima dela, o estado terminal não reinicia a viagem.

### Pendências que permanecem

- O roteiro valida a API, não os dois aparelhos. A homologação visual com passageiro e motorista em Android continua pendente e não pode ser substituída por este roteiro.
- A publicação dessas correções no backend usado pelos aparelhos (`flowi.101service.com.br` e o Worker de staging) ainda não ocorreu; o Flutter aponta para um ambiente que não recebe estas mudanças.
- A migração para Cloudflare Workers/D1 continua sem paridade de rotas, pagamentos e uploads, conforme a rodada anterior.
- Pagamentos reais do Mercado Pago (Pix/cartão, webhook repetido, valor divergente) seguem sem homologação em sandbox.
