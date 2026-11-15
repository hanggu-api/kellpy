# Perfil inicial da rede de motoristas

## Goal
Ao abrir a rede do motorista, exibir o perfil próprio no estilo aprovado e oferecer atalhos para conexões, chat e histórico, mostrando somente a contagem de passageiros que favoritaram.

## Tasks
- [x] Expor a contagem agregada no endpoint autenticado do perfil social do motorista, sem retornar dados dos passageiros → Teste do Worker aprovado.
- [x] Abrir o perfil próprio como tela inicial, mantendo Feed/Conexões/Grupos/Mensagens acessíveis e adicionando atalhos para Conexões, Mensagens e `/provider/activity` → Navegação widget aprovada.
- [x] Preservar o perfil de outros motoristas e o fluxo de desconexão → Testes sociais existentes aprovados.
- [ ] Validar Flutter, backend e build Android; deploy VPS bloqueado por falhas preexistentes de geração/types Prisma no backend.

## Done When
- [x] O perfil próprio aparece ao tocar em “Rede de motoristas”.
- [x] Atalhos abrem as áreas corretas, histórico existente e contagem agregada sem identificar passageiros.
- [ ] Testes, análise e build passam sem regressões nas outras áreas.
