# Auditoria e plano de conclusão do Kelpy

**Atualizado em:** 29/11/2026
**Escopo:** app Flutter, Worker/D1, painel web e jornadas operacionais.
**Limite desta auditoria:** validação local e publicação do Worker
`uber-backend` em 29/11/2026; sem migrations nesta release e sem publicação do
site Flutter.

## Resumo executivo

O projeto possui fluxos implementados para cliente, motorista, comerciante,
entregador e administração. Cloudflare Workers/D1 é o runtime ativo. Ainda há
módulos antigos de API e dados a reconciliar antes de concluir a remoção total
das implementações anteriores. Existência de código não equivale a fluxo
aprovado em produção: pagamentos, push, localização em segundo plano e
publicação precisam de validação operacional.

### Estado de validação

| Área | Evidência mais recente | Estado |
|---|---|---|
| Flutter Web em staging | `bash tools/build_flutter_web.sh staging` validou bundle, manifests e assets | ✅ Build local |
| Inicialização Flutter Web pública | A URL publicada anteriormente serviu HTML em caminhos de assets e deixou o app no splash | 🔴 Bloqueio remoto ainda sem confirmação de correção |
| Flutter focado | `storefront_pages_test.dart`: 28 testes passaram; o fluxo de envio completo pelo WhatsApp também passou isoladamente | ✅ Seletores focados |
| Flutter completo | 673 passaram, 2 foram ignorados e nenhum falhou | ✅ Suíte completa |
| Flutter analyze | Nenhum issue | ✅ Limpo |
| Backend principal / Worker | 846 testes principais e 162 testes do Worker passaram; lint sem erros (17 warnings); typecheck, build e Wrangler dry-run passaram | ✅ Validado para release |
| Cloudflare Worker | Versão `66462f5d-434d-4e27-a83f-8dbaa6b17552` publicada; `/api/v1/health` respondeu `status: ok`; stream de logs de erro abriu sem eventos de exceção observados | ✅ Publicado e verificado |
| D1 | Wrangler confirmou nenhuma migration pendente | ✅ Sem alteração de schema no deploy |
| Frontend administrativo | Build/typecheck passaram na auditoria anterior; não há script de teste frontend no `package.json` | 🟡 Sem testes automatizados de UI |

O CI executa backend, frontend e Flutter, mas o script padrão do backend exclui
`src/worker.test.ts`. O CI também não executa os testes completos do Worker nem
um fluxo E2E de interface.

## Matriz de jornadas

Legenda: **Implementado** = rota/tela e lógica encontradas; **Testado** = há
testes relevantes aprovados; **Parcial** = código presente, mas há falhas de
teste ou dependências operacionais; **Não comprovado** = falta evidência de
execução ponta a ponta ou em aparelho real.

| Perfil/jornada | Estado | Evidência e lacunas |
|---|---|---|
| Visitante: início, cadastro e links públicos | Parcial | Rotas públicas existem em [main.dart](./app_flutter/lib/main.dart); o bundle local de staging compila. O site público ainda precisa servir os assets Flutter corretamente e ser validado no navegador após publicação. |
| Cliente: corrida de carro/moto | Implementado; E2E não comprovado | Home, localização, cotação, pagamento, acompanhamento e histórico têm rotas/telas. Testes focados existem, mas não houve validação ponta a ponta em aparelho e backend de staging para cada modalidade. |
| Cliente: alimentação | Parcial | Feed social, busca, produtos e rotas por estabelecimento existem. A expectativa antiga de catálogo foi alinhada ao feed; os testes direcionados passaram. A jornada ponta a ponta ainda precisa de validação em staging. |
| Cliente: lojas, farmácia e pedidos | Parcial | Busca, sacola, checkout, pedidos e telas de acompanhamento existem. Os 28 testes de `storefront_pages_test.dart` passaram, incluindo a montagem e o envio do pedido pelo WhatsApp; a jornada real ainda depende de validação em staging. |
| Motorista/prestador | Parcial | Home, disponibilidade, corridas, navegação, chat, perfil e pagamentos têm rotas. A transferência binária de arquivo tem teste falhando; validar upload real em staging e os fluxos de pagamento. |
| Comerciante/loja | Parcial | Painel, gestão de produtos/pedidos e onboarding estão presentes. A operação integrada precisa validar vínculo usuário-loja, aprovação, recebimento do pedido e tratamento de cancelamento em staging. |
| Entregador | Parcial | Rotas de home/perfil, ofertas, aceite, PIN, localização e confirmação existem. Os testes direcionados de PIN, pagamento Point e layout/mapa passaram; push e localização em segundo plano não foram comprovados em aparelho. |
| Administrador | Implementado; E2E não comprovado | O painel possui aprovações e solicitações de vínculo. O cadastro de lojas não tem rota independente, mas está acessível na aba **Lojas** dentro de **Usuários** ([Users.tsx](./frontend/src/pages/Users.tsx)); não deve ser marcado como inacessível. Validar aprovação e vínculo com a loja correta sem usar produção. |
| Backend/runtime | Parcial | Worker/D1 é o runtime ativo observado; módulos de API e dados ainda precisam de remoção após validação de paridade e reconciliação. |
| Pagamentos e notificações | Parcial | Integrações e webhooks existem em código. Há solicitação de reembolso Pix idempotente e teste de cancelamento com estorno; ainda é necessário confirmar credenciais OAuth, conciliação, resultado assíncrono e push em staging. |

### Falhas Flutter ainda abertas

A suíte Flutter completa passou: 673 testes aprovados, 2 ignorados e nenhuma
falha. A verificação de tokens visuais passou após a migração de estilos para
`AppAppearance`; o analyzer também não reporta issues.

## Plano priorizado e critérios de aceite

### P0 — Fechar o bloqueio de inicialização Web

1. Preparar um preview/staging isolado do Pages e servir nele o bundle correto
   de `app_flutter/build/web-staging`; não presumir que o diretório de build
   local já está publicado.
2. Verificar no navegador staging: `main.dart.js`, `assets/FontManifest.json`,
   `assets/NOTICES` e asset do splash retornam conteúdo e MIME types corretos.
3. Confirmar que o app sai do splash com API disponível e mostra erro recuperável
   quando o bootstrap falha.
4. Só então decidir sobre release em produção; manter produção sem escrita até
   existir autorização e janela de publicação.

**Aceite:** inicialização repetível no navegador; nenhum manifesto/asset recebe
HTML; tentativa novamente funciona após falha transitória.

### P1 — Concluir a qualidade Flutter

1. Manter estilos compartilhados nos tokens/helpers de `AppAppearance`;
   alterações futuras devem preservar o teste de centralização visual.
2. Continuar validando a suíte Flutter completa e `flutter analyze` antes de
   releases.

**Aceite:** `flutter test` completo passa; `flutter analyze` sem warnings; os
testes de erro e recuperação continuam cobrindo os fluxos críticos.

### P1 — Fazer o CI cobrir o runtime implantado

1. Adicionar job explícito para os testes de `backend/src/worker.test.ts`.
2. Adicionar typecheck e `wrangler deploy --dry-run` com configuração de staging.
3. Adicionar teste automatizado de rotas/componentes do painel; hoje o frontend
   só possui build/typecheck no pipeline.
4. Manter builds Flutter de debug e Web apontados a staging no CI.

**Aceite:** o pipeline falha se testes Worker, typecheck, build ou dry-run
falharem; nenhuma etapa do CI escreve em produção.

### P1 — Validar ciclo de loja e entrega em staging

1. Criar/confirmar usuário de cada papel e vincular comerciante à loja correta.
2. Percorrer pedido: cliente cria → loja aceita/prepara → entregador aceita →
   retirada com PIN → localização → entrega com PIN → cliente confirma.
3. Percorrer exceções: sem entregador, aceite concorrente, liberação,
   cancelamento antes/depois da retirada, falha de rede e reenvio idempotente.
4. Confirmar quem paga o frete, status informativo de acerto e ausência de
   valores/ações indevidos no app do entregador.
5. Testar notificações com o app em primeiro plano, segundo plano e encerrado.

**Aceite:** estados persistidos e coerentes em Worker/D1; somente um aceite
concorrente vence; PIN não aparece em logs; falhas recuperáveis não duplicam
pedido/pagamento.

### P1 — Confirmar pagamentos antes de liberar produção

1. Configurar OAuth/secrets apenas em staging e validar conexão Mercado Pago.
2. Testar webhook, confirmação do pagamento, idempotência, conciliação e estados
   de falha/disputa.
3. Executar em staging o fluxo de reembolso Pix já implementado, incluindo
   resposta pendente, confirmação assíncrona e repetição idempotente; validar
   credenciais Point/Stripe/Pagarme usadas por cada papel.
4. Validar regras de cobrança/entrega e preço por rota com configurações reais
   de staging.

**Aceite:** nenhum pedido é marcado pago sem confirmação verificável do backend;
webhooks repetidos não duplicam efeitos; reembolso e disputa têm estado auditável.

### P2 — Unificar documentação e operação

1. Declarar formalmente Cloudflare Workers/D1 como runtime exclusivo após
   concluir paridade das rotas e reconciliação dos dados.
2. Atualizar README e planos históricos para não induzirem execução local contra
   produção.
3. Antes de qualquer release, revalidar migrations D1, fazer backup conforme o
   procedimento aprovado e revisar as alterações locais preexistentes.
4. Revisar a permissão `ACCESS_BACKGROUND_LOCATION` no Android contra o uso real
   e a política de privacidade; validar em aparelho corrida, retirada, entrega,
   notificações, localização, PIN, permissões e retomada após reinício.

**Aceite:** documentação aponta um caminho de execução/deploy; release tem
rollback e evidência em aparelho; nenhuma alteração local alheia é incluída.

## Próximo passo recomendado

A qualidade Flutter está aprovada: suíte completa verde e analyzer limpo. O
Worker Cloudflare foi publicado e a saúde pós-deploy está confirmada. O bloqueio
P0 do site público continua sem confirmação e precisa de validação separada.

## Evidência e referências

- CI: [ci.yml](./.github/workflows/ci.yml)
- Script de testes backend: [package.json](./backend/package.json)
- Runtime Cloudflare: [worker.ts](./backend/src/worker.ts) e
  [wrangler.production.toml](./backend/wrangler.production.toml)
- Rotas Flutter: [main.dart](./app_flutter/lib/main.dart)
- Rotas e permissões do painel: [App.tsx](./frontend/src/App.tsx) e
  [Layout.tsx](./frontend/src/components/Layout.tsx)
- Tela administrativa de solicitações: [StoreRequests.tsx](./frontend/src/pages/StoreRequests.tsx)
- Configuração de lojas: [Stores.tsx](./frontend/src/pages/Stores.tsx) e
  [Users.tsx](./frontend/src/pages/Users.tsx)
- Plano operacional de pedidos e entregas: [plano-delivery-kelpy.md](./plano-delivery-kelpy.md)
