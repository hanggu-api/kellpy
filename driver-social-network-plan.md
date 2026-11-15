# Rede social dos motoristas

## Objetivo
Transformar a área de rede já existente em uma rede social para motoristas, inspirada na organização do Instagram e nos detalhes visuais do FlutterSocialAppUIKit. Primeiro entregar conexões, feed, grupos e conversas; não incluir stories, chamadas de áudio/vídeo ou rastreamento ao vivo.

## Regras decididas
- Conexões continuam mútuas: convite enviado, aceite recebido. “Motoristas conectados” abre o perfil com nome, data do aceite, quantidade atual de passageiros que favoritaram o motorista e ação para desconectar.
- Feed é aberto a todos os motoristas aprovados. Publicações incluem texto e fotos, com curtidas e comentários.
- Qualquer motorista conectado pode criar grupo. Grupos abertos podem ser vistos e acessados por qualquer motorista aprovado; grupos privados aparecem somente a membros e convidados.
- Conversa direta exige conexão ativa. Conversas diretas e de grupo aceitam texto, arquivos de áudio/vídeo e localização pontual enviada sob ação do usuário; nunca coletar ou transmitir localização em segundo plano.
- Produção mantém validação atual. Contas fictícias aprovadas manualmente existem apenas no D1 de staging e ficam indisponíveis para corridas.

## Experiência
- Ao abrir Rede, mostrar primeiro o perfil próprio com atalhos para Conexões, Chat e histórico de Corridas feitas; Feed, Conexões, Grupos e Mensagens continuam acessíveis pela navegação inferior, e o perfil próprio pode ser reaberto pelo ícone de perfil. Perfil de outros motoristas abre a partir do feed/lista.
- Referência visual: FlutterSocialAppUIKit, com acentos roxos, sombras suaves, tipografia e avatares aplicados apenas na rede social; o restante do app mantém a aparência original. Preservar as quatro áreas existentes, dados reais da API, a faixa horizontal de conexões e a separação de conversas diretas e de grupo. Não usar listas/mockups do repositório de referência.
- Cartão de conexão mostra os dados acordados; desconectar pede confirmação e encerra a permissão de novas mensagens diretas.
- Perfil próprio mostra somente o total agregado de passageiros que favoritaram o motorista; não expõe nomes ou avatares dos passageiros. Corridas feitas abre o histórico completo já existente no app.
- Perfis e listas sociais usam a foto real do backend quando disponível; sem foto, geram ilustração DiceBear Notionists a partir de SHA-256 do ID estável do motorista. Nunca enviar nome, e-mail ou foto para gerar o avatar, e manter o ícone local como fallback offline.
- Feed oferece criar publicação (texto/foto), curtir e comentar. Grupo aberto oferece prévia e botão Entrar; privado só é acessível por convite.
- Composer de chat oferece texto, seleção de arquivos de áudio/vídeo e compartilhamento da localização atual uma única vez. Áudio/vídeo são anexos, não chamadas ao vivo.

## Plano de execução
- [x] **Dados:** acrescentar modelos Prisma e migrações aditivas PostgreSQL/D1 para grupos, membros, convites, posts, fotos, curtidas, comentários e mensagens de grupo; estender mensagem direta para anexos/localização. Adicionar índices para feed, membros e histórico paginado.
- [x] **API e segurança (Worker):** retornar `respondedAt` e contagem de favoritos; implementar feed, conexões, grupos, convites, entrada/saída e mensagens. Toda leitura/escrita exige papel PROVIDER e verifica autor, conexão ou associação ao grupo.
- [ ] **Paridade Express:** os novos fluxos foram entregues apenas no Worker de staging; a implementação Express não faz parte desta publicação.
- [x] **Mídia/localização (Worker):** reservar arquivo com metadados, validar MIME/tamanho e gravar no R2 privado; servir mídia por rota autenticada após checar visibilidade do post ou pertencimento à conversa/grupo. Excluir objetos quando conteúdo dono for removido. Coordenadas são mensagem pontual e visíveis apenas aos participantes autorizados.
- [x] **Flutter:** substituir a lista única por abas e telas de feed/perfil/grupos/chat, integrar seleção de arquivos de áudio/vídeo e localização pontual; usar APIs atuais e preservar tema, acessibilidade e estados de carregamento/erro. Gravação de mídia não está incluída.
- [x] **Validação local:** backend: 70 arquivos/517 testes, typecheck e build aprovados; lint sem erros (8 avisos preexistentes em outros arquivos). `flutter analyze` dos arquivos alterados, testes focados do cliente HTTP, builds debug Web/Android e `prisma validate` aprovados.
- [x] **Migração e publicação staging:** backup recente do D1, migração 1009 aplicada, Worker publicado e health/authentication guards verificados. Nenhuma alteração em produção.
- [x] **Dados de demonstração no staging:** coorte de 20 motoristas, incluindo `motoristateste01@gmail.com`; 40 conexões dentro da coorte, 20 publicações, 40 comentários, 100 curtidas, 2 grupos (incluindo o perfil alvo no grupo privado), 21 conversas diretas, 42 mensagens diretas e 8 mensagens de grupo. Carga SQL idempotente; nenhum usuário ou credencial criado/alterado.
- [ ] **Validação ponta a ponta:** ainda falta exercitar os fluxos autenticados com contas de staging. A coorte e as contagens da carga foram verificadas diretamente no D1; produção permanece inalterada.

## Critérios de aceite
- Perfil e lista exibem data da conexão e contagem atual correta de passageiros que favoritaram; desconectar exige confirmação e impede novo chat direto.
- Feed aberto mostra texto/fotos a motoristas aprovados; curtidas e comentários persistem.
- Grupo aberto permite entrada a qualquer motorista aprovado; privado só aceita convidados; mensagens e anexos nunca vazam para não membros.
- Chat direto só funciona enquanto a conexão estiver ativa; localização só é enviada por ação explícita e não é atualizada automaticamente.
- Migrações e validações passam, fluxos funcionam no staging e produção permanece inalterada.

## Status da publicação inicial em 2026-10-28
- Worker de staging: `uber-backend-staging`, versão `630d2d4c-f048-44e2-891e-28554cafef64`.
- `GET /health` respondeu HTTP 200; chamadas sem autenticação a feed e grupos responderam HTTP 401. O tail curto não mostrou erros do Worker.
- A suíte Flutter completa ainda tem duas falhas não relacionadas às telas sociais: expectativa de cor do tema e layout de catálogo (277 testes passaram). Os arquivos dessas áreas não foram alterados nesta tarefa.
- Não houve validação de fluxos autenticados nem publicação da paridade Express; esses itens permanecem pendentes. Produção não foi tocada.
