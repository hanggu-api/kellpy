# Server-Driven UI completo

## Objetivo

Permitir que o painel altere remotamente a composição, textos, estilos, campos e
fluxos declarativos dos aplicativos de passageiro e motorista, sem recompilar
os aparelhos, mantendo validação, permissões e operações críticas seguras.

## Tarefas

- [x] Compartilhar versões do contrato (`schemaVersion`, `minAppVersion`),
  catálogo de telas, ações e bindings permitidos entre Worker e Flutter;
  cobrir payloads incompatíveis e campos não registrados com testes.
- [ ] Completar o inventário de telas dos dois perfis, separando apresentação,
  estado/consulta e operações protegidas; manter fallback local para telas
  ainda não migradas.
- [ ] Completar o ciclo de layouts no Worker Cloudflare/D1: histórico de
  revisões, preview e rollback, além de armazenamento, publicação e validação.
- [ ] Evoluir o `LayoutEditor` para editar a composição declarativa completa,
  condições e preview dos dois perfis; os blocos registrados básicos e
  sugestões de bindings já estão disponíveis.
- [ ] Ampliar a migração progressiva no Flutter. O compositor, blocos
  declarativos, bindings registrados, formulários, navegação allowlisted e
  conteúdo nativo obrigatório estão ligados; operações e telas restantes
  precisam continuar sendo migradas.
- [x] Persistir layouts válidos, verificar schema/versão mínima do app e usar
  cache/fallback local quando o layout remoto falha ou é incompatível.
- [x] Servir documentos JSON de telas registradas pelo Worker Cloudflare/D1 e
  renderizá-los no Flutter em torno do conteúdo nativo registrado.
- [ ] Concluir testes end-to-end e rollout em aparelho. Testes do Worker,
  registry, compositor e serviço SDUI cobrem a implementação atual; Worker e
  Flutter Web foram publicados em produção, mas ainda falta validar uma edição
  autenticada do documento e confirmar a mudança em um app móvel instalado.

## Próxima entrega: Home do passageiro dirigida por JSON

- [x] Adicionar uma coluna de documento JSON versionado em `HomeLayout` via
  migração D1 aditiva, preservando as linhas de blocos legadas.
- [x] Fazer o Worker validar o documento e servi-lo como árvore completa; a
  configuração será atualizada diretamente no D1, sem depender do editor de
  aparência.
- [x] Criar no Flutter um renderizador recursivo para containers e componentes
  visuais registrados; o JSON controla hierarquia, ordem, cores e espaçamento.
- [x] Expor mapa, busca de destino, opções de corrida, pagamento e preferências
  como componentes nativos registrados, preservando estado e ações sensíveis.
- [x] Manter cache do último documento compatível e fallback local para falhas
  de rede, JSON inválido ou componentes não suportados.
- [x] Validar testes do Worker/Flutter e build Web; aplicar migrations
  `1016`–`1018` no staging e publicar o Worker em staging
  (`d81deeed-b9cd-4f77-8106-ad2a41f2f17f`) e produção
  (`f70075e9-e8cf-4a35-b471-a05dda9ee21b`) em 2026-11-05. O Flutter Web foi
  publicado na branch de produção `main` do Pages
  (`c68186db-58cd-4b6c-9fb8-80dce2aff9ac`); healthchecks, endpoint público de
  layout e resposta HTTP 200 do site foram confirmados. O Flutter aceita
  `API_BASE_URL` e `WS_BASE_URL` via `--dart-define`, mantendo produção como
  padrão.
- [ ] Validar publicação/edição de um documento de tela autenticado no D1 de
  staging e testar em um app instalado; não foi alterado conteúdo de layout
  remoto nem publicado em produção.

## Concluído quando

- A composição visual da Home do passageiro é controlada pelo JSON completo
  retornado pelo D1.
- Um app instalado baixa a nova composição sem atualização da loja.
- Payloads incompatíveis ou ações não autorizadas são rejeitados com fallback.
- O código Dart nunca executa código arbitrário vindo do servidor.
- Os fluxos críticos continuam protegidos por regras nativas e backend.

## Decisões

- “Praticamente toda a interface e os fluxos” será implementado como DSL
  declarativa com catálogo de ações registradas; não haverá download/execução
  de Dart, JavaScript ou outro código.
- A primeira tela será a Home do passageiro; o layout completo será escrito
  diretamente como JSON no D1. O Flutter renderiza a árvore com componentes
  registrados, sem deixar a composição visual hardcoded nessa tela.
- Componentes de negócio (mapa, busca, viagem e pagamento) permanecem
  implementados nativamente e são posicionados/configurados pela árvore JSON.
- Em caso de indisponibilidade, usar o último layout compatível em cache e
  depois um fallback local seguro.
- Novos tipos de componente ou novas capacidades de negócio ainda exigirão
  atualização do app; mudanças de composição e configuração não.
- O rollout será incremental para evitar quebrar corridas em andamento.
- Documentos de telas fora das Homes podem organizar texto e espaçamento, mas
  devem conter somente o slot `native_content`; autenticação, formulários e
  operações continuam implementados e autorizados nativamente.
