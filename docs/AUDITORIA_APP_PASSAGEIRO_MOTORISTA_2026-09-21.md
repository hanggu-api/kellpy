# Auditoria dos apps de passageiro e motorista

**Data:** 21/09/2026  
**Escopo desta rodada:** `app_flutter` (aplicativo ativo), com comparação comportamental ao fluxo esperado de um app de transporte como o Uber.  
**Fora do escopo:** aprovação de produção, validação de contas reais, GPS em segundo plano, FCM real, lojas e carga.

## Como classificar

- **Certo:** há implementação coerente no app, contrato do backend e teste ou evidência local compatível.
- **Erro confirmado:** o código contradiz outro contrato, falha em teste ou pode produzir comportamento incorreto diretamente observável.
- **Risco:** o código parece funcionar no caminho feliz, mas falta prova em rede, dois aparelhos, segundo plano, revogação ou dados reais.
- **Correção:** ação concreta necessária, com teste de fechamento.

## Resultado executivo

O app principal é `app_flutter`; `mobile_app` é experimental conforme o README. Os testes Flutter passaram: **11 testes, 0 falhas**. A análise estática não concluiu por `Too many open files` no servidor do Dart, portanto isso não é aprovação de compilação/análise limpa.

O fluxo visual básico existe para os dois papéis: cadastro/login, escolha de carro ou moto, origem/destino, solicitação, oferta, aceite, chegada, início, conclusão, pagamento em dinheiro, avaliação e histórico. Os maiores bloqueadores não são telas ausentes; são contratos e estados que ainda não estão provados de ponta a ponta.

Na segunda execução, com `ulimit -n 65536`, `flutter analyze --no-pub` concluiu com **32 issues**: 5 warnings e 27 infos. Não houve erro de compilação. Os warnings incluem imports não usados em `api_config.dart` e nas telas de cliente, além de elementos privados não referenciados em `client_home.dart`; há também recomendações de API Flutter desatualizada (`RadioListTile.groupValue/onChanged`) e uso de `BuildContext` após gaps assíncronos em `ride_rating.dart`.

## Matriz por etapa

| Etapa | Situação | Evidência | Correção ou prova necessária |
|---|---|---|---|
| 1. Entrar e sair | **Erro confirmado / alto** | `AuthProvider.logout()` limpa autenticação, mas o `ServiceProvider` global mantém `_requests` e `_currentRequest`. | Adicionar reset por identidade/logout, descartar respostas antigas e testar usuário A → logout → usuário B. |
| 2. Abrir corrida por ID | **Erro confirmado / alto** | `RideStatusScreen` usa `currentRequest` sem validar primeiro se o ID é `widget.serviceId`; sem cache pode lançar exceção antes do refresh. | Buscar a corrida pelo ID recebido, exibir loading/erro e nunca usar corrida de outro ID. |
| 3. Solicitar corrida | **Parcialmente certo** | `ClientHomeScreen` exige origem, destino, categoria e envia coordenadas para `POST /services`. | Testar idempotência, duplo toque, timeout, rede perdida e resposta duplicada. |
| 4. Encontrar motorista | **Risco alto** | Passageiro atualiza corrida a cada 3s; motorista atualiza localização a cada 15s. | Testar dois aparelhos, reconexão, app bloqueado e posição com timestamp/expiração. |
| 5. Mostrar motorista | **Parcialmente certo** | Tela mostra nome, tipo, modelo, cor e placa; mapa atualiza por polling local. | Validar marcador com posição real, precisão, heading, motorista offline e ausência de coordenadas. |
| 6. Aceitar oferta | **Parcialmente certo** | Motorista usa `POST /services/offers/:offerId/accept-provider` e o backend serializa o aceite. | Testar concorrência entre motoristas e retirar oferta vencida da UI. |
| 7. Chegada | **Parcialmente certo** | Estados `ACCEPTED → ARRIVED` existem e há botão “Cheguei na origem”. | Definir geofence ou confirmação de distância; hoje o motorista pode avançar manualmente sem prova de proximidade. |
| 8. Iniciar corrida | **Parcialmente certo** | Estado `ARRIVED → IN_PROGRESS` está exposto ao motorista. | Testar passageiro vendo a mudança, cancelamento simultâneo e destino nulo. |
| 9. Navegação | **Risco alto** | App calcula rota e pode abrir Google Maps/Waze, mas a navegação não prova chegada nem sincroniza progresso. | Testar permissões, apps ausentes, retorno ao app e rota sem resultado. |
| 10. Concluir | **Parcialmente certo** | Estado `IN_PROGRESS → COMPLETED` existe. | Impedir conclusão fora da ordem no backend e testar cliente/motorista offline durante a transição. |
| 11. Pagamento | **Risco alto** | Motorista confirma somente `CASH`; a UI calcula taxa fixa de 2,5% no cliente. | Valor, taxa, moeda e status devem vir do backend; testar confirmação duplicada e pagamento não recebido. |
| 12. Avaliação | **Parcialmente certo** | Passageiro abre avaliação ao concluir e `submitReview` aceita qualquer resposta 2xx. | Testar avaliação única por participante, nota inválida, corrida cancelada e reabertura do modal. |
| 13. Cancelamento | **Parcialmente certo** | Passageiro envia `CANCELLED` com motivo e exibe taxa retornada. | Conferir todas as janelas permitidas, valor da taxa no servidor e comportamento de corrida já iniciada. |
| 14. Push | **Risco alto** | Há integração Flutter recente, mas a entrega real em foreground/background/app encerrado não foi demonstrada. | Testar token por sessão/dispositivo, renovação, logout, toque abrindo a corrida correta e FCM real. |
| 15. Segurança de sessão | **Erro confirmado no backend / crítico** | Auditoria anterior encontrou login social aceitando identificadores/e-mail sem validar token Google/Apple e WebSocket sem revogação posterior. | Validar token assinado, emissor/audiência, revogar sockets já conectados e adicionar testes negativos. |
| 16. GPS em segundo plano | **Risco alto** | O motorista usa timer de 15s dentro da tela; não há prova de serviço/background após bloqueio. | Implementar estratégia nativa suportada por Android/iOS e testar tela bloqueada/app suspenso. |

## Achados prioritários

### P0 — bloquear lançamento

1. **Identidade social não comprovada.** O login Google/Apple não pode aceitar `googleId`, `appleId` ou e-mail fornecidos pelo cliente como prova de identidade. A correção precisa nascer no backend, com token oficial verificado e testes negativos.
2. **Backend sem typecheck limpo.** O relatório de release registra divergências entre schema Prisma e chamadas TypeScript. Sem isso, o caminho de cadastro, localização e persistência não é confiável.
3. **Revogação de WebSocket incompleta.** Logout ou bloqueio deve retirar a capacidade de um socket já aberto receber eventos.

### P1 — corrigir antes de teste de aceitação

1. **Estado de corrida vazando entre usuários.** Criar `clearForUser()`/reset equivalente e vinculá-lo à mudança de identidade.
2. **Tela de corrida escolhendo request errado.** Corrigir a seleção por `serviceId` antes de renderizar.
3. **Pagamento e comissão calculados no cliente.** A UI deve exibir os valores calculados pelo servidor, sem assumir 2,5%.
4. **Rastreamento dependente de timers de tela.** Definir comportamento oficial quando o app está bloqueado, minimizado ou sem rede.
5. **Push sem prova ponta a ponta.** Validar nos dois papéis e nos três estados do app: aberto, background e encerrado.

## O que está correto nesta rodada

- O fluxo ativo está concentrado em `app_flutter`; o README não trata `mobile_app` como app de produção.
- Os estados principais do backend e do Flutter usam a mesma nomenclatura: `PENDING`, `OFFERED`, `ACCEPTED`, `ARRIVED`, `IN_PROGRESS`, `COMPLETED` e `CANCELLED`.
- O backend publica `location:update`, que corresponde ao listener da tela `ride_status.dart`; a descrição antiga em `docs/API.md` está desatualizada, mas esse ponto específico não é um erro do runtime.
- O motorista bloqueia ações concorrentes com `_busy` e o cliente evita duplo refresh simultâneo em `ServiceProvider.refreshService` apenas de forma parcial; isso ainda precisa de teste de corrida.
- O código descarta controllers, timers, WebSocket, mapas e clientes HTTP nas telas principais.

## Plano das próximas rodadas

1. Corrigir e testar o estado global de autenticação/corridas.
2. Auditar contrato de cada transição no backend e criar testes de concorrência.
3. Exercitar manualmente dois aparelhos: solicitação → oferta → aceite → chegada → início → conclusão → pagamento → avaliação.
4. Validar GPS, reconexão e background em Android e iOS.
5. Validar login social, push e exclusão de conta com dados reais de homologação.

Este documento é a primeira linha de base; cada correção deve atualizar a matriz e incluir um teste que feche o achado.

## Correções aplicadas nesta rodada

- A espera agora é recalculada no endpoint de detalhe durante o período `ARRIVED`, aparece em `totalAmount`/`waitingFee` e é exibida no acompanhamento do passageiro.
- O modelo Flutter aceita destino opcional e dados de espera sem lançar exceção.
- A tela de acompanhamento seleciona a corrida pelo `serviceId`, sem reaproveitar outra corrida do cache.
- A avaliação bilateral tem índice único por corrida e avaliador; o modal do motorista volta a aparecer quando é fechado sem envio.
- Push de despacho/aceite/cancelamento direciona motorista para `/provider/home` e passageiro para sua corrida.
- Street View protegido pelo backend foi conectado à tela de chegada, com fallback quando não houver foto.
- Simulação GPS foi limitada ao modo debug; produção usa apenas a localização real.

### Validação após as correções

- Backend: 52 testes passaram, build TypeScript passou e schema Prisma válido.
- Flutter: testes passaram e não há erros no `flutter analyze`; permanecem warnings/infos de limpeza e APIs antigas, sem bloquear compilação.

### Pendências ainda conhecidas

- O valor da espera é calculado por refresh enquanto a corrida está em `ARRIVED`; ainda falta um job/evento contínuo para cobrar sem depender de polling.
- O app móvel ainda precisa ser compilado e instalado nos dispositivos para validar Street View, foreground, GPS e rotação em hardware real.
- A média/histórico da avaliação do passageiro ainda não existe no perfil; a avaliação já é persistida no backend.

## Fluxo-alvo do passageiro e motorista

Este é o fluxo que deve ser implementado antes de polir telas. O backend será a fonte de verdade; WebSocket e push apenas informam mudanças, e o polling serve como recuperação quando uma mensagem é perdida.

```text
CLIENTE_SOLICITA
	-> MOTORISTA_RECEBE_OFERTA
	-> MOTORISTA_ACEITA
	-> MOTORISTA_A_CAMINHO
	-> MOTORISTA_A_500M (aviso automático ao passageiro)
	-> MOTORISTA_CHEGOU (geofence, aviso automático e tela de espera)
	-> ESPERA_GRATUITA_2_MIN
	-> ESPERA_COBRADA (relógio e valor visíveis para os dois)
	-> PASSAGEIRO_EMBARCOU / MOTORISTA_INICIOU
	-> MOTORISTA_A_CAMINHO_DO_DESTINO
	-> MOTORISTA_FINALIZOU
	-> PAGAMENTO_CONFIRMADO
	-> AVALIAÇÃO
```

### Regras de negócio obrigatórias

1. **Aceite:** quando o motorista aceita, o passageiro recebe evento WebSocket e push com `serviceId`; a tela abre o acompanhamento correto.
2. **A caminho:** `ACCEPTED` significa somente deslocamento até a origem. O botão do motorista deve dizer `Cheguei no passageiro`, não `Iniciar viagem`.
3. **500 m:** o servidor calcula a distância usando a última posição válida. Ao cruzar 500 m, grava o marco uma única vez e envia aviso ao passageiro. O aviso deve ser idempotente.
4. **Chegada:** o motorista só pode marcar `ARRIVED` dentro de uma distância definida da origem, inicialmente 80 m, com localização atualizada e não expirada. A validação não pode depender apenas do texto exibido no app.
5. **Espera:** ao entrar em `ARRIVED`, o servidor grava `waitingStartedAt` e calcula `waitingFreeUntil = waitingStartedAt + 2 minutos`. O cliente vê “Motorista aguardando” e o contador. Antes do prazo não há cobrança.
6. **Cobrança de espera:** após os 2 minutos, o servidor calcula o valor por unidade de tempo, grava os segundos cobrados e o total, e envia atualização aos dois participantes. O app nunca calcula comissão ou tarifa final sozinho.
7. **Embarque:** somente o motorista pode iniciar a corrida, e apenas de `ARRIVED` para `IN_PROGRESS`. A transição direta `ACCEPTED → IN_PROGRESS` deve ser removida.
8. **Destino:** em `IN_PROGRESS`, o destino vira o próximo ponto ativo. A interface do motorista deve apresentar uma ação única `Ir para o destino`; a ação de simulação GPS deve existir apenas em ambiente de teste, nunca no fluxo de produção.
9. **Primeiro plano:** com o app aberto, uma mudança `ARRIVED` exibe um overlay/modal de prioridade sobre o mapa. Com o app em segundo plano, usa-se push/deep link para abrir a corrida; não se deve prometer que iOS/Android permitirão sobrepor qualquer outro app sem as permissões e políticas específicas do sistema.
10. **Street View:** ao chegar, o passageiro pode ver uma foto do ponto de embarque quando o backend conseguir uma imagem válida. A foto deve ser solicitada pelo backend, com chave protegida, cache e fallback para mapa; não usar uma URL estática OSM como se fosse Street View.
11. **Finalização e pagamento:** concluir a corrida não significa que o pagamento foi confirmado. O motorista confirma o método recebido; o servidor controla `paymentStatus`, valor da espera e idempotência.
12. **Avaliação do passageiro:** depois que a viagem for concluída e o pagamento estiver tratado, o passageiro deve receber um modal de avaliação do motorista. A avaliação deve permitir nota de 1 a 5, comentário opcional e envio idempotente. Se o passageiro fechar o modal, a avaliação permanece pendente e aparece novamente na próxima abertura da corrida, sem bloquear indevidamente o acesso ao histórico.
13. **Avaliação do motorista:** o motorista também deve receber um modal para avaliar o passageiro após a conclusão. O fluxo deve ter a mesma proteção contra envio duplicado, nota inválida e avaliação de corrida cancelada. Cada participante pode avaliar uma única vez, e o backend deve registrar claramente quem avaliou quem.
14. **Mapa de navegação:** durante o deslocamento, o mapa deve usar zoom contextual próximo ao veículo, manter o veículo visível e ajustar a câmera conforme a fase: aproximação do passageiro, embarque e deslocamento ao destino. O zoom não deve ficar tão próximo que esconda a próxima curva nem tão distante que torne o trajeto ilegível.
15. **Mapa orientado pelo rumo:** quando houver `heading` válido do GPS e o veículo estiver se movendo, a câmera deve girar para acompanhar o sentido do veículo, com o marcador orientado na mesma direção. Quando o GPS estiver parado, impreciso ou sem rumo válido, o mapa deve manter a última orientação estável ou voltar ao norte, sem girar aleatoriamente.

### Estados e dados necessários

Manter os estados públicos existentes, mas endurecer a máquina para:

```text
PENDING/OFFERED -> ACCEPTED -> ARRIVED -> IN_PROGRESS -> COMPLETED
												 \-> CANCELLED
ARRIVED -----------------\-> CANCELLED
IN_PROGRESS --------------\-> CANCELLED
```

Adicionar ao `ServiceRequest`, em migração Prisma, os dados auditáveis de espera e chegada: `waitingStartedAt`, `waitingFreeUntil`, `waitingChargedAt`, `waitingSeconds`, `waitingFee`, `arrivedAt` e, se necessário, `lastProviderLocationAt`. Os marcos existentes `passenger500mNotifiedAt` e `driverArrivalNotifiedAt` devem continuar idempotentes e receber índice/teste.

### Ordem de implementação

1. **Contrato e banco:** corrigir typecheck Prisma/TypeScript; criar campos de chegada/espera; definir constantes de 500 m, 80 m e 2 minutos; escrever testes puros da máquina de estados e do cálculo de espera.
2. **Backend de transições:** bloquear `ACCEPTED → IN_PROGRESS`; validar geofence e frescor da localização; criar endpoint/evento de resumo da espera; tornar notificações e pagamento idempotentes.
3. **Eventos:** padronizar payloads `service:accepted`, `service:status`, `location:update`, `service:waiting` e `service:payment`, sempre com `serviceId`, status, timestamps e valores do servidor.
4. **Tela do motorista:** substituir a lista de botões concorrentes por uma única ação contextual: `A caminho`, `Cheguei`, `Iniciar embarque`, `Ir para o destino`, `Finalizar`. Remover simulação do build de produção.
5. **Tela do passageiro:** criar uma única tela de acompanhamento com estados explícitos, contador de espera, aviso de 500 m, chegada, foto/mapa do ponto e atualização de pagamento.
6. **Notificação e primeiro plano:** abrir a corrida pelo `serviceId`; no foreground mostrar overlay; em background abrir deep link ao tocar na notificação; testar app aberto, minimizado, encerrado e sem rede.
7. **Street View:** implementar metadados/foto no backend com chave protegida, limites de uso, cache e fallback visual; validar que a foto corresponde ao ponto e não é apresentada quando indisponível.
8. **Avaliações dos dois lados:** criar modal de avaliação do motorista para o passageiro e modal de avaliação do passageiro para o motorista; controlar pendência, envio único, reabertura e sincronização com histórico.
9. **Mapa contextual:** centralizar a lógica de câmera em um controlador único, com zoom por fase, atualização de posição sem saltos, rotação por `heading`, fallback sem rumo e botão para voltar a acompanhar o veículo depois de uma interação manual.
10. **Teste de aceitação:** dois dispositivos reais, GPS real e relógio controlado: solicitar → aceitar → cruzar 500 m → chegar → esperar 2min → embarcar → mapa acompanhar o rumo → destino → concluir → avaliar motorista → avaliar passageiro → pagar → verificar histórico.

### Critérios de pronto

- Nenhuma transição ilegal passa pela API.
- O passageiro recebe um único aviso de 500 m e um único aviso de chegada.
- O relógio de espera continua correto após reconexão, reload e troca de aparelho.
- A cobrança nasce e é recalculada somente no backend.
- O motorista não vê simultaneamente ações de chegada, início e destino.
- O passageiro nunca vê corrida de outro usuário ou outro `serviceId`.
- O overlay de chegada funciona com o app aberto; o push/deep link funciona em background e app encerrado dentro das limitações da plataforma.
- Ao concluir, o passageiro vê o modal de avaliação do motorista e o motorista vê o modal de avaliação do passageiro; fechar o modal não perde a pendência e reenviar não cria duplicidade.
- O mapa mantém o veículo visível com zoom adequado, gira suavemente conforme o `heading` válido e possui fallback estável quando o GPS não fornece direção.
- O fluxo completo passa em teste automatizado e em teste manual com dois dispositivos.