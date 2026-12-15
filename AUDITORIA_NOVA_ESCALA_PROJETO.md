# Auditoria nova do projeto — caminho para escala

Data: 14/12/2026

## Escopo e método

Auditoria estática inicial dos três produtos ativos: `app_flutter/`, `backend/` e `frontend/`. Foram cruzados inventário de arquivos, pontos de entrada, autenticação, chamadas de rede, consultas, polling, pagamentos, localização, testes e build. A análise “linha por linha” deve continuar por módulos; este documento registra a primeira rodada com evidências e prioridades.

## Diagnóstico executivo

O projeto já possui funcionalidades relevantes e uma base de testes acima da média para um produto em evolução. Ainda não está pronto para o padrão operacional de Uber/iFood porque o sistema não tem, de forma comprovada, quatro garantias centrais: observabilidade de ponta a ponta, consistência/idempotência em operações críticas, isolamento de domínios no backend e uma fronteira de segurança forte para sessões administrativas.

## Achados críticos

### 🔴 C1 — Sessão do painel administrativo exposta a XSS

Evidência: `frontend/src/api.ts:4,29-48,75-84` grava o JWT em `localStorage` e o injeta em toda requisição. Qualquer XSS no domínio pode ler o token e reutilizá-lo.

Ação: migrar o painel para cookie `HttpOnly; Secure; SameSite=Lax/Strict`, sessão rotativa curta, refresh protegido, revogação server-side e CSP sem `unsafe-inline`. O frontend não deve decidir segurança pelo payload decodificado; `getTokenRole()` serve apenas para UX.

Aceite: token não acessível por JavaScript; testes de sessão expirada, rotação, logout global e CSRF.

### 🔴 C2 — Worker monolítico mistura domínios e SDKs pesados

Evidência: `backend/src/worker.ts:90-160` importa liveness AWS, pagamentos, Firebase, localização e múltiplas famílias de rotas no mesmo entrypoint.

Ação: separar Workers público, rides/dispatch, payments e admin; compartilhar somente bibliotecas leves. Medir cada bundle com dry-run e manter contratos HTTP compatíveis.

Aceite: nenhum Worker público carrega SDK de pagamento/AWS/Firebase sem necessidade; p95 de cold start e tamanho gzip medidos por domínio.

### 🔴 C3 — Telas Flutter grandes demais para evolução segura

Evidência: `provider_home.dart` ~6.872 linhas, `client_home.dart` ~5.556 linhas e 269 arquivos Dart no app.

Ação: extrair por domínio: estado, API, polling/GPS, mapa, pagamentos e widgets. Cada extração deve preservar comportamento e receber teste de unidade/widget.

Aceite: nenhuma nova regra de negócio em tela; telas principais abaixo de 1.000 linhas e cobertura dos fluxos críticos.

### 🔴 C4 — Consistência de corrida, despacho e pagamento precisa ser demonstrada

Evidência: há múltiplas rotas de status, ofertas, pagamentos e WebSocket; a auditoria ainda não encontrou uma matriz única de transições, invariantes e chaves idempotentes para cada comando.

Ação: documentar máquina de estados de corrida/pedido, comandos idempotentes por `Idempotency-Key`, transações/locks para aceite e ledger imutável para dinheiro. Webhook deve ser fonte de verdade; polling apenas fallback.

Aceite: testes concorrentes de dois prestadores aceitando a mesma corrida, webhook duplicado, retry de pagamento e timeout entre gateway e D1.

## Achados altos

### 🟠 A1 — Rate limit em memória não serve como proteção distribuída

Evidência: `backend/src/lib/rateLimit.ts:9-24` mantém buckets em `Map` local. Em múltiplos processos/isolates, o limite não é global e o mapa pode crescer.

Ação: usar Durable Object/KV/Ratelimit da Cloudflare para limites distribuídos, com chaves por IP, usuário, rota e operação financeira.

### 🟠 A2 — Logs do frontend são verbosos em produção

Evidência: `frontend/src/api.ts:6-11,73,106,111` registra toda requisição e resposta. Mesmo com mascaramento parcial, URL, tamanho, mensagens e erros podem vazar contexto operacional e aumentar custo.

Ação: logger por ambiente, sampling, request ID, nenhuma resposta bruta em produção e correlação com logs do Worker.

### 🟠 A3 — Observabilidade não fecha a jornada do usuário

Evidência: há logs e métricas pontuais, mas não há evidência de tracing comum entre app, Worker, D1, gateway, push e WebSocket.

Ação: definir métricas: criação até aceite, aceite até chegada, falha de pagamento, entrega, cancelamento, GPS stale, erro por versão e custo por rota. Propagar `requestId`/`traceId`.

### 🟠 A4 — Consultas e N+1 ainda precisam de auditoria por endpoint

Evidência: o repositório possui 1.069 `SELECT`, 63 `SELECT *` no levantamento anterior e loops com chamadas externas/banco em módulos como `stripePayout.ts`.

Ação: top 20 endpoints por tráfego; registrar rows lidas, duração, plano de consulta e tamanho de resposta; substituir projeções amplas e awaits sequenciais.

### 🟠 A5 — Cliente não tem camada uniforme de timeout, retry e cancelamento

Evidência: `frontend/src/api.ts:78-89` usa `fetch` sem `AbortSignal`/timeout global. O mesmo risco deve ser verificado nos clientes Dart.

Ação: cliente HTTP único com timeout por classe de operação, retry apenas para GET/erros transitórios, backoff com jitter, cancelamento ao desmontar tela e deduplicação.

## Achados médios

- `app_flutter/lib/firebase_options.dart` contém chaves públicas de configuração; não são segredos por si só, mas regras, restrições e domínios precisam estar configurados no provedor.
- O mapa e GPS precisam de política explícita por estado: descoberta, viagem ativa, background, baixa bateria e sinal perdido.
- O CSS ainda é monolítico; medir cobertura antes de dividir, para não trocar um problema de manutenção por duplicação.
- O painel React agora tem code-split e cache de assets; o build passou. Os avisos de `@keyframes` devem ser limpos para manter CI sem ruído.
- O template Vue foi arquivado em `frontend/legacy/vue-template`; remover dependências só depois de confirmar lockfiles e pipeline de deploy.

## Arquitetura alvo

1. **Identidade:** sessão HttpOnly, autorização server-side, RBAC/ABAC centralizado e trilha de auditoria.
2. **Domínios:** public catalog, rides/dispatch, payments, delivery, admin e notifications isolados.
3. **Estado:** máquina de estados explícita, eventos idempotentes e ledger para dinheiro/localização crítica.
4. **Dados:** D1 para transacional pequeno e bem indexado; R2 para arquivos; Durable Objects para coordenação em tempo real; filas para tarefas assíncronas.
5. **Clientes:** camada de dados única, cache por política, WebSocket como primário e fallback controlado.
6. **Operação:** SLOs, alertas, tracing, feature flags, rollout gradual e rollback testado.

## Ordem recomendada de execução

1. **P0 segurança:** sessão web, CSP, rate limit distribuído, auditoria de webhooks e segredos.
2. **P0 confiabilidade:** máquina de estados, idempotência, concorrência de aceite e ledger de pagamentos.
3. **P1 observabilidade:** request ID, métricas de jornada, logs estruturados e dashboards.
4. **P1 backend:** separar Workers e remover SDKs do caminho público.
5. **P1 dados:** top endpoints, `SELECT *`, N+1, índices baseados em `EXPLAIN` e cache público.
6. **P1 mobile:** extrair telas grandes, GPS adaptativo, cache/offline e testes de bateria.
7. **P2 produto:** acessibilidade, design system unificado, estados vazios/erro, suporte e experimentação.
8. **P2 operação:** CI com gates, canary, backups testados, disaster recovery e teste de carga.

## Critério de “nível grande app”

Não é apenas aparência ou bundle menor. O projeto deve demonstrar: zero perda/duplicação financeira em retries, nenhuma corrida aceita duas vezes, sessão revogável, p95 conhecido por jornada, alertas acionáveis, rollback em minutos, testes de carga e métricas reais de conversão/entrega.
