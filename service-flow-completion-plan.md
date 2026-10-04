# Plano de finalização do fluxo de serviço

## Objetivo

Finalizar a corrida do pedido à conclusão com estados previsíveis, autorização verificável, recuperação de falhas e histórico auditável entre passageiro e motorista.

## Limites e premissas

- **Mercado Pago fora do escopo.** Não integrar checkout, Pix, cartão, webhooks, reembolsos ou novas cobranças do gateway. Não alterar esse fluxo sem uma solicitação posterior.
- O app atualmente aponta para `api-flowai.101service.com.br`, servida pela API Express/Prisma/PostgreSQL da VPS. Confirmar roteamento/health antes de escolher o runtime canônico.
- `backend/src/worker.ts` contém uma segunda implementação. Só manter paridade se o Worker realmente receber tráfego; não publicar os dois runtimes às cegas.
- Preservar as regras já definidas pelo produto: passageiro pode cancelar após a chegada conforme a taxa configurada; motorista pode cancelar e reofertar sem recompensa; compensação só quando o passageiro cancela após 5 minutos desde a chegada.
- A corrida termina em `COMPLETED`; meios de pagamento existentes permanecem como estão. A conclusão do serviço não pode depender de uma integração nova com Mercado Pago.

## Sequência de trabalho

1. **Fixar o runtime e o contrato vigente.** Confirmar DNS/URL usados pelo Flutter, VPS/Compose, banco ativo e se Worker/D1 recebe tráfego. Documentar transições, papéis, limites e regras de cancelamento em um único contrato; reconciliar as instruções antigas de fluxo que divergem do comportamento atual. → Verificar uma única fonte de verdade definida e cada endpoint/evento listado.

2. **Fechar a máquina de estados no backend.** Centralizar regras para `PENDING → OFFERED → ACCEPTED → ARRIVED → IN_PROGRESS → COMPLETED`, retorno controlado após `MISSED_PICKUP`, cancelamentos e expiração. Toda mutação deve verificar estado anterior, ator autorizado e corrida não terminal dentro da mesma transação. → Testes cobrem toda transição permitida/proibida, PIN inválido, motorista não atribuído, corridas terminais e duas mutações concorrentes.

3. **Tornar pedido, aceite e cancelamento idempotentes.** Tornar obrigatório no app o `Idempotency-Key` já aceito pelo backend; garantir que retries de criação retornem o mesmo pedido. Garantir que apenas um motorista vença aceite concorrente e que reoferta/cancelamento não duplica ofertas, dívidas, compensações ou notificações. → Repetir cada comando após timeout e comprovar exatamente um efeito persistido.

4. **Consolidar tarifa e política de espera/cancelamento.** Manter o servidor como fonte de distância, tarifa, espera, taxa e compensação. Persistir início/fim, segundos, fórmula/versão da regra, motivo e valores; não recalcular valores finais em Flutter. Revalidar geofence de 80 m, GPS recente, franquia de espera de 2 min e compensação após 5 min. → Relógio controlado testa limites imediatamente antes/no/depois dos prazos; total e ajustes fecham centavo a centavo. Nenhum checkout Mercado Pago entra nesta etapa.

5. **Endurecer localização e privacidade.** Validar latitude/longitude, timestamp, frescor, velocidade/heading e participante; rejeitar amostras antigas fora de ordem para não mover o carro para trás. Expor posição precisa somente aos participantes da corrida ativa; ocultar PIN e coordenadas de listagens/terceiros. → Testes negativos cobrem usuário externo, motorista não atribuído, replay, amostra velha e corrida encerrada; logs não contêm token nem coordenada precisa desnecessária.

6. **Adicionar recuperação redundante sem duplicar efeitos.** Tratar WebSocket como baixa latência, não como fonte de verdade: polling/reabertura deve restaurar o estado do backend. Usar retry com backoff para despacho/notificação e outbox transacional onde um commit de corrida não pode perder seu efeito posterior. Preservar a fila local de GPS, limites e deduplicação; descartar fila ao trocar usuário. → Testes simulam resposta perdida depois do commit, queda/reconexão WS, app reiniciado, API temporariamente indisponível e replay de fila sem duplicação.

7. **Tornar a auditoria de domínio confiável.** Para cada mudança crítica, registrar ator, corrida, estado anterior/novo, horário do servidor, motivo, identificador da requisição, regra/tarifa aplicada e resultado. Hoje `writeAuditLog` engole falhas; estados críticos precisam de evento auditável atômico ou ledger append-only, com política de falha explícita. Separar auditoria de negócio de logs de diagnóstico e mascarar dados sensíveis. → Testes provam um evento por transição, ordenação, autoria correta, imutabilidade e comportamento definido quando a gravação de auditoria falha.

8. **Alinhar as telas Flutter aos estados do servidor.** Passageiro e motorista devem mostrar a mesma etapa, ações contextuais válidas, carregamento/erro/reconexão e última atualização GPS. Restaurar a corrida correta após restart; limpar estado e filas ao trocar usuário. WebSocket e polling não podem fazer a interface regredir para estado antigo. → Testes de widget/provedor cobrem todos os estados, botão incompatível ausente, refresh com resposta atrasada, logout/login de outra conta e retomada de corrida.

9. **Executar aceitação ponto a ponto e preparar release.** Rodar duas sessões (passageiro e motorista) com banco isolado: criar → ofertar → aceitar → deslocar → chegar → esperar → embarcar → acompanhar → concluir → consultar histórico. Repetir com dois aceites simultâneos, clique duplo, perda de rede, app em segundo plano, retry e cancelamento em cada fase. Rodar typecheck, lint, testes backend/Flutter e migration check; só depois publicar no ambiente apontado pelo app e conferir health/logs. → Matriz assinada com resultado esperado/obtido e nenhuma transição, cobrança ou avaliação duplicada. Pagamento real fica explicitamente não homologado por estar fora do escopo.

## Critérios de conclusão

- Uma corrida tem um único estado autoritativo e transições legais em todos os endpoints.
- Passageiro e motorista veem estado, localização e regras consistentes após retry, reconnect e restart.
- Um retry não duplica corrida, aceite, tarifa, compensação, evento ou notificação.
- Localização, PIN e ações são autorizados por participante e estado; nenhum segredo aparece em logs.
- Alterações críticas têm auditoria confiável, consultável e sem dados excessivos.
- A suíte automatizada e o roteiro de dois aparelhos passam no runtime canônico.
- Nenhum código novo de Mercado Pago, Pix, cartão ou webhook é implementado como parte deste plano.

## Observações para o agente executor

- Começar com inventário curto do runtime e uma matriz endpoint/evento/tela; não editar ambos os backends antes de confirmar qual recebe tráfego.
- Fazer mudanças por fatias: teste/regra de domínio, handler, cliente Flutter, validação; rodar o teste focado logo após cada fatia.
- Migrações devem ser aditivas e testadas contra banco vazio e cópia do banco atual. Nunca editar migration já aplicada nem resetar dados de produção.
- Não publicar sem backup, build, health check e confirmação explícita do ambiente alvo.

## Progresso da implementação — 30/09/2026

Implementado localmente no runtime Express/Prisma usado pelo app:

- Criação, aceite, recusa e transição de status gravam auditoria na mesma transação da mudança de negócio; falha de auditoria aborta a operação.
- Criação usa a chave idempotente para validar que o payload é o mesmo, retomar dispatch em corrida aberta e recuperar colisão concorrente da restrição única.
- Dispatch cria ofertas uma única vez por corrida/motorista; corrida terminal não recebe nova oferta.
- Taxa de cancelamento, compensação do motorista, estado interno da compensação e dívida pendente do passageiro são confirmados atomicamente.
- Localização exige corrida acompanhada e motorista atribuído, rejeita novos pontos após encerramento e descarta amostras fora de ordem antes de persistir/transmitir.
- Logout limpa a fila GPS da identidade encerrada; estado de corridas em memória é limpo ao trocar usuário e respostas antigas não podem repovoá-lo.

Validação local: backend com 133 testes e typecheck aprovados; Flutter com 60 testes e análise dos arquivos alterados sem issues. O lint direcionado das rotas não tem erros, mas mantém um warning preexistente em `_rideLocationHistory`; o lint global ainda falha ao tentar analisar testes fora do `tsconfig`.

Avanço em 30/09/2026: outbox de serviço persiste, na transação correspondente, despacho inicial e notificação da solicitação; cada oferta criada grava também um evento idempotente para notificar o motorista; expiração sem motorista grava auditoria e evento de notificação atomicamente. Renovação de ofertas expiradas agora atualiza prazo/tentativas, auditoria e evento de retry atomicamente; o consumidor só publica para oferta/corrida ainda ativa. O processador faz retry com lock e backoff fixo, e notificações usam chave única para evitar registros duplicados. Adicionadas migrations para payloads da outbox e deduplicação de notificações. No cálculo de tarifa, atualização dinâmica de espera usa compare-and-set por estado/início de espera; mudança de destino e parada revalidam `IN_PROGRESS` dentro da transação e gravam auditoria junto ao ajuste. Espera passou a usar fórmula única versionada (`waiting-v1`), aplicada no refresh e no embarque por PIN, com franquia/taxa registradas em ajuste, auditoria e evento. O endpoint direto `/cancel` agora persiste transição, taxa do passageiro, compensação/pagamento e auditorias na mesma transação; foi corrigido para considerar `waitingStartedAt` ao validar a compensação após cinco minutos. `/providers/earnings` passou a usar `finalAmount` para valores recebidos/pendentes e a taxa central `FARE_CONFIG.platformFeeRate` para o líquido diário; mantém fallback para `offer.price` em registros antigos.

Validação desta fatia: Prisma schema válido, typecheck aprovado, 144 testes backend aprovados. ESLint direcionado aos módulos de produção sem erros, com o warning preexistente em `_rideLocationHistory`; o ESLint não analisa testes fora do `tsconfig` do backend. Flutter analyze nos quatro arquivos do fluxo de corrida não encontrou issues. `flutter test` teve 56 aprovados e 2 falhas em `test/widget_test.dart` (login: resposta SDUI HTTP 400 durante teste, expectativa de texto desatualizada e assertion no teardown); não são testes do fluxo de corrida.

Validação isolada: as 38 migrations aplicaram em um Postgres efêmero vazio. Dois apps debug autenticaram contra o Express local; a jornada API passou por `OFFERED → ACCEPTED → MISSED_PICKUP → ACCEPTED → ARRIVED → IN_PROGRESS` (PIN válido) `→ COMPLETED`, com total e histórico iguais nas duas sessões. Após reconectar o moto g34, uma segunda rodada mostrou a oferta na tela do motorista e o toque em “Aceitar” mudou a corrida para `ACCEPTED`. A tela do passageiro não entrou em tracking porque a corrida foi criada diretamente pela API e não havia id correspondente em `ActiveServiceStorage`; a prova visual dos estados seguintes ficou pendente. Os apps voltaram ao APK debug padrão sem limpar dados, `adb reverse` está vazio e o Postgres/Express efêmeros foram encerrados; containers persistentes não foram tocados.
Etapa seguinte em 01/10/2026: no emulador, registrei uma conta temporária e criei uma corrida pela UI do passageiro, selecionando destino no mapa e Carro. A corrida chegou a `OFFERED` e o id ficou salvo em `ActiveServiceStorage` para o usuário; os processos de backend/banco foram encerrados e o emulador voltou ao APK padrão. O moto g34 estava offline nesta rodada, então aceite e sincronização visual passageiro-motorista não foram testados.

Ainda pendente antes de declarar o fluxo concluído: com o moto g34 conectado, autenticar as contas descartáveis no backend isolado, aceitar a corrida criada pela UI e confirmar visualmente `MISSED_PICKUP`, retorno, chegada, PIN e conclusão nos dois aparelhos; adicionar/rodar cobertura Flutter específica da jornada além da análise estática. As migrations não foram aplicadas na VPS e nenhuma alteração foi publicada; pagamentos Mercado Pago permanecem fora do escopo.
