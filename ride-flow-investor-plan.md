# Fluxo de corrida passageiro–motorista

## Objetivo

Entregar uma demonstração confiável para investidores em que passageiro e motorista veem o mesmo estado da corrida, com localização, chegada, espera, PIN de embarque e registro explícito quando o motorista passa do ponto sem embarcar o passageiro.

## Decisão de fluxo

`PENDING → OFFERED → ACCEPTED → ARRIVED → IN_PROGRESS → COMPLETED`

`ACCEPTED → MISSED_PICKUP → ACCEPTED` (motorista registra que passou do ponto; pode retornar ao embarque)

Cancelamento permanece permitido conforme as regras atuais. `ARRIVED` só significa chegada validada por localização; não inicia a viagem. `IN_PROGRESS` exige PIN válido informado pelo passageiro.

## Tarefas

- [ ] Banco/API: adicionar `MISSED_PICKUP`, transições, validação de ator, auditoria e evento/push sincronizado.
- [ ] API: criar ação segura para “Passei do ponto”, registrar horário/localização e permitir retorno para `ACCEPTED` sem perder o histórico.
- [ ] Motorista Flutter: separar visualmente rota até o passageiro, ponto do passageiro, chegada confirmada e estado “passou do ponto”; ações nunca devem iniciar a corrida automaticamente.
- [ ] Passageiro Flutter: interpretar `MISSED_PICKUP`, mostrar que o motorista passou do ponto e atualizar rota/status em tempo real e por polling.
- [ ] Modelo/estado compartilhado: incluir o novo status e metadados de chegada, espera e passagem no parsing dos dois lados.
- [ ] Testes: cobrir transições inválidas, PIN obrigatório, raio de chegada, evento para os dois participantes e retorno após `MISSED_PICKUP`.
- [ ] Demonstração: validar no emulador o roteiro aceite → motorista se desloca → passa do ponto → retorna → chega → passageiro informa PIN → viagem → conclusão.

## Critérios de aceite

- O passageiro permanece no ponto até `IN_PROGRESS`; passar pelo ponto nunca embarca automaticamente.
- Em `ARRIVED`, o motorista vê “Aguardando passageiro embarcar” e o passageiro vê “Motorista chegou”.
- Em `MISSED_PICKUP`, ambos veem “Motorista passou do ponto”; a viagem continua sem iniciar e o passageiro não é cobrado como embarcado.
- Somente `IN_PROGRESS` com PIN correto inicia a viagem.
- Reabrir/trocar de tela e reconectar o WebSocket preserva o mesmo estado vindo da API.
- Os testes backend e Flutter relacionados passam sem introduzir regressões no restante do projeto.

## Verificação final

Executar testes do backend, análise/formatação Flutter e o roteiro completo no emulador Android com logs de status, localização e eventos WebSocket.
