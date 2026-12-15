# Plano de modernização do superapp

## Objetivo

Evoluir o app Flutter para uma experiência moderna, rápida e consistente,
inspirada na clareza de produtos como Uber e iFood, sem copiar suas interfaces.
O foco é melhorar a experiência de mobilidade, descoberta de lojas, pedidos e
entregas mantendo bom desempenho em aparelhos como o Moto G34.

## Decisões iniciais

- Manter Flutter como plataforma principal.
- Manter `flutter_bloc`/Cubit para estado; não misturar Riverpod para os mesmos
  estados.
- Manter GoRouter para navegação, rotas protegidas, abas e links diretos.
- Usar o Design System existente em `DESIGN.md` e evoluí-lo antes de criar novos
  estilos.
- Reutilizar dependências já presentes no `app_flutter/pubspec.yaml`.
- Não instalar dezenas de pacotes automaticamente; cada adição deve resolver
  uma necessidade comprovada.
- Manter Mapbox no mobile e o fallback web já existente com `flutter_map`.

## Stack considerada

### Arquitetura e estado

- Feature-first e módulos reutilizáveis.
- Clean Architecture apenas onde reduzir acoplamento; evitar camadas inúteis.
- BLoC + Cubit, repositórios e injeção de dependências.
- GoRouter para navegação.

### Interface

- Material 3 personalizado pelos tokens de `DESIGN.md`.
- Flutter SVG, já utilizado no projeto, para vetores.
- Skeletonizer para carregamento progressivo, se ainda não houver solução local
  equivalente.
- Flutter Animate e Rive somente quando houver benefício visual/perceptível e
  impacto aceitável no desempenho.
- Componentes próprios compartilhados: botões, cartões, campos, bottom sheets,
  estados vazios, erros, skeletons e navegação inferior.

### Dados e comunicação

- Preservar o cliente HTTP atual enquanto ele atende aos contratos existentes;
  avaliar Dio somente durante uma migração concreta.
- Avaliar Freezed e json_serializable para novos módulos, sem reescrever tudo de
  uma vez.
- Manter WebSocket para atualizações de corrida e pedidos.
- Manter cache local atual; avaliar Drift apenas se a complexidade dos dados
  locais justificar a migração.
- Usar cached_network_image e connectivity_plus, já presentes.

### Mobilidade

- Mapbox Maps Flutter no mobile e fallback web existente.
- Geolocator para localização e acompanhamento.
- Firebase Messaging para notificações, com validação operacional em staging.
- Reconexão, polling de fallback, cache e economia de bateria como requisitos
  de produto, não apenas detalhes de biblioteca.

### Qualidade e observabilidade

- Flutter analyze, lint, testes unitários, widget, integração e E2E.
- Flutter DevTools para memória, CPU e frames.
- Sentry somente após definir custo, privacidade e ambiente de envio.
- Patrol apenas se os testes de interface atuais não cobrirem os fluxos
  críticos.

## Fases de execução

### Fase 0 — Auditoria e fundação

- Auditar `pubspec.yaml`, arquitetura atual, duplicações e dependências sem uso.
- Mapear telas, estados, rotas e fontes de dados por perfil: cliente, motorista,
  comerciante e entregador.
- Definir tokens completos de cor, tipografia, espaçamento, raio e elevação.
- Criar catálogo dos componentes compartilhados.
- Registrar baseline de `flutter test`, `flutter analyze`, tamanho do app e
  desempenho de abertura/mapa.

**Aceite:** existe uma matriz de telas e componentes; nenhuma biblioteca nova é
adicionada sem justificativa; os testes atuais continuam verdes.

### Fase 1 — Design System e shell do app

- Consolidar tema Material 3 e `AppAppearance` com os tokens de `DESIGN.md`.
- Padronizar botões, inputs, cards, bottom navigation, sheets, loading, erros e
  estados vazios.
- Padronizar áreas de toque de pelo menos 48dp, acessibilidade e contraste.
- Padronizar transições leves e feedback de ações.

**Aceite:** componentes principais são reutilizados em pelo menos duas áreas e
não há estilos visuais isolados concorrentes.

### Fase 2 — Navegação e arquitetura por funcionalidade

- Organizar gradualmente o código por feature, sem uma grande reescrita.
- Migrar telas novas e alteradas para BLoC/Cubit, mantendo contratos estáveis.
- Separar apresentação, lógica, repositórios e modelos.
- Melhorar estados de carregamento, erro, vazio, offline e reconexão.

**Aceite:** cada fluxo crítico tem estado explícito, ação válida e recuperação
de erro; logout e troca de usuário não deixam estado antigo na tela.

### Fase 3 — Experiência do cliente

- Modernizar login, cadastro e recuperação.
- Refinar Home com mapa, busca, destino e atalhos.
- Melhorar descoberta de lojas, categorias, produtos, sacola e checkout.
- Refinar cotação, confirmação de rota e acompanhamento da corrida.
- Unificar estados: aguardando, motorista chegou, embarque, viagem, pagamento
  e avaliação.

**Aceite:** os fluxos de corrida e pedido podem ser concluídos sem regressões,
com feedback visual consistente e testes focados aprovados.

### Fase 4 — Motorista, comerciante e entregador

- Melhorar radar de ofertas, aceite, navegação, chegada, início e conclusão.
- Melhorar ganhos, histórico, disponibilidade e suporte.
- Melhorar pedidos do comerciante, catálogo, preparação e acompanhamento.
- Melhorar ofertas do entregador, retirada/entrega por PIN e localização.

**Aceite:** os estados exibidos no app correspondem ao Worker/D1; ações
duplicadas, perda de rede e aceite concorrente permanecem idempotentes.

### Fase 5 — Performance, notificações e operação

- Medir e reduzir jank, rebuilds, consumo de memória e tempo de abertura.
- Usar carregamento progressivo, cache de imagens e paginação.
- Validar push em primeiro plano, segundo plano e app encerrado.
- Validar localização e consumo de bateria em aparelho real.
- Adicionar monitoramento sem expor tokens ou dados pessoais.

**Aceite:** métricas de desempenho têm baseline e meta; jornadas críticas foram
validadas em staging e em aparelho real.

## Regras para dependências

1. Verificar primeiro se o projeto já possui uma solução equivalente.
2. Preferir APIs nativas do Flutter quando forem suficientes.
3. Avaliar manutenção, tamanho, licença, compatibilidade web/mobile e custo.
4. Adicionar uma biblioteca por necessidade, com teste e documentação.
5. Não migrar HTTP, modelos, cache ou gerenciamento de estado em massa sem
   uma etapa de compatibilidade e rollback.

## Ordem de prioridade atual

1. Corrigir o bloqueio de inicialização do Flutter Web.
2. Auditar e consolidar o Design System.
3. Auditar o `pubspec.yaml` e componentes existentes.
4. Melhorar estados e arquitetura apenas nos fluxos que serão alterados.
5. Validar loja, pedidos, corrida, notificações e pagamentos em staging.
6. Medir performance e fazer piloto controlado antes de produção.

## Critério de conclusão

O app será considerado modernizado quando os fluxos principais tiverem uma
linguagem visual única, estados previsíveis, navegação fluida, desempenho
medido, testes automatizados, validação em staging e evidência em aparelho
real. A inspiração visual não deve substituir acessibilidade, estabilidade,
segurança ou clareza operacional.

## Status de implantação — 02/12/2026

- [x] Definida a execução em duas sequências: Flutter Web e depois app cliente.
- [x] Build Flutter Web de staging concluído em `app_flutter/build/web-staging`.
- [x] Manifests Flutter, `FontManifest`, `AssetManifest` e splash validados pelo
  script de build.
- [x] Auditoria inicial confirmou que BLoC, GoRouter, Mapbox, WebSocket,
  geolocator, Firebase Messaging, cache de imagens e connectivity_plus já estão
  presentes no projeto.
- [x] `flutter analyze` executado; restaram 5 avisos informativos, sem erros.
- [ ] Suíte Flutter completa: baseline chegou a 716 aprovados, 2 ignorados e
  falhas no grupo de feed social antes da interrupção.
- [ ] Corrigir e revalidar os testes do feed social antes da migração ampla de
  UI. O placeholder estático removeu os timeouts infinitos, mas os testes agora
  revelam uma corrida real: `pumpAndSettle` termina antes de o feed concluir o
  carregamento, deixando posts/categorias ausentes em quatro casos.
- [x] Substituir placeholders circulares infinitos de imagem, stories e feed por
  estados estáticos, reduzindo trabalho de renderização e evitando animações
  permanentes em conexões lentas.
- [ ] Auditar dependências não utilizadas e decidir caso a caso sobre Dio,
  Freezed, json_serializable, Drift, Flutter Animate, Rive, Skeletonizer, Sentry
  e Patrol.

### Decisão de stack após a primeira auditoria

Não será feita uma troca global de estado, HTTP, cache ou mapas. A stack atual
já cobre a maior parte do plano e tem código/testes em andamento. A
reavaliação será incremental: primeiro remover duplicações comprovadas e
melhorar os fluxos com falha; depois adicionar somente uma dependência quando
ela reduzir complexidade mensurável.

## Próxima frente de negócio — Mão de obra

A especificação aprovada para descoberta de profissionais, cadastro imediato
com selo pendente, contratação direta, propostas e mídia compartilhada está em
[`mao-de-obra-marketplace.md`](mao-de-obra-marketplace.md).

## Fonte

Plano fornecido pelo usuário em 02/12/2026, analisado em conjunto com o
`app_flutter/pubspec.yaml`, `DESIGN.md`,
`docs/INVESTOR_IMPLEMENTATION_ROADMAP.md` e
`relatorio-auditoria-e-plano-de-conclusao.md`.
