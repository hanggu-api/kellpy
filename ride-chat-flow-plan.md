# Chat passageiro–motorista por corrida

## Goal
Disponibilizar um chat privado vinculado à corrida entre passageiro e motorista atribuído, ativo do aceite até conclusão/cancelamento e persistido no sistema sem aparecer na interface após o encerramento.

## Tasks
- [ ] Criar tabelas D1 aditivas para mensagens, mídia e presença do chat por corrida; implementar rotas autenticadas que validem passageiro/motorista atribuído e estados ativos `ACCEPTED`, `MISSED_PICKUP`, `ARRIVED` e `IN_PROGRESS`. → Verificar isolamento por corrida/participante, recusa fora dos estados ativos, mídia autorizada e persistência após o fim.
- [ ] Ligar eventos de mensagem, presença, digitação e leitura ao WebSocket específico da corrida, reutilizando os tipos e mecanismos de texto, foto, vídeo, áudio e localização do chat em grupo. → Verificar atualização em tempo real sem alterar conversas/grupos da rede social.
- [ ] Adaptar o chat compartilhado para o contexto de corrida e incluí-lo nos fluxos do passageiro e do motorista a partir do aceite; retirar o acesso da interface quando a corrida terminar ou for cancelada. → Verificar os dois papéis, estados pré-aceite e estados terminais.
- [ ] Acrescentar testes da API e testes Flutter para autorização, ciclo de vida, recursos de mídia/presença/leitura e atualização em tempo real. → Executar os testes de chat e de corrida relacionados.
- [ ] Rodar testes, lint, typecheck e build do backend e validações Flutter; seguir o procedimento de deploy e confirmar health check/logs após a validação. → Registrar os resultados e preservar os dados de produção.

## Done When
- Passageiro e motorista da corrida conseguem trocar os recursos definidos somente enquanto a corrida está aceita e ativa.
- Mensagens ficam associadas à corrida e armazenadas após encerramento, sem serem listadas ou acessíveis pela interface.
- Usuários de outras corridas e terceiros não conseguem ler, enviar nem baixar mídia desse chat.
- O chat social existente continua funcionando sem mudanças de comportamento.

## Notes
- A autorização deve ser conferida no servidor em cada operação; não confiar apenas em esconder controles no app.
- Preservar alterações já existentes no worktree, especialmente nas telas de corrida do Flutter.
- A migração será aditiva e não deve apagar nem reescrever dados de produção.
