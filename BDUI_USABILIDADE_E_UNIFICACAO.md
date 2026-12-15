# Auditoria BDUI, usabilidade e unificação entre perfis

## Conclusão

O projeto não sofre por falta de telas; sofre por falta de plataformas internas comuns. Passageiro, motorista, entregador e comerciante resolvem os mesmos problemas com telas, navegação, mapas, upload e estados de operação diferentes. O manifesto v3 publicado é a base de contrato, mas ainda não resolve a fragmentação de jornada.

## Evidências coletadas

| Área | Evidência | Efeito para usuário e equipe |
|---|---|---|
| Telas | `provider_store_dashboard_screen.dart` tem 9.318 linhas; `provider_home.dart`, 5.229; `client_home.dart`, 4.491; home do entregador, 2.356 | Alterações simples têm alto risco e cada equipe recria padrões locais. |
| BDUI | 18 usos de `ScreenLayoutBody`, porém há fallback e validação particular por tela | O servidor não controla uma experiência consistente ponta a ponta. |
| Navegação | 13 implementações de `NavigationBar`, `NavigationRail` ou `BottomNavigationBar` | Rótulos, seleção, badges, rota ativa e acessibilidade divergem por perfil. |
| Mapa | 3 implementações (`osm_map`, fallback Mapbox web e widget Mapbox web) | Permissão, loading, erro, câmera e marcadores não têm comportamento único. |
| Mídia | 7 proprietários de `ImagePicker`, além de três protocolos de upload no Worker | Perfil, loja, chat e verificação apresentam erros/progresso/cancelamento diferentes. |
| Rotas | `main.dart`, `screen_route_registry.dart` e `screen_registry.ts` mantêm listas relacionadas | Há risco de rota existir em um app e não estar autorizada/publicada no outro. |
| Dados | Telas ainda fazem `http.Client` e HTTP direto em pontos específicos | Estado de carregamento, erro e reintento é inconsistente. |

## Regra arquitetural

Não haverá código separado porque a pessoa é passageira, motorista, entregadora ou comerciante. Cada aplicativo será uma composição dos mesmos módulos. O papel só altera configuração, permissões, dados e ações permitidas.

```text
Aplicativo por papel = módulos compartilhados + manifesto do papel + dados do domínio

Motorista   = Navigation + Profile + Readiness + Media + Conversation + Map + Operation + Wallet
Entregador  = Navigation + Profile + Readiness + Media + Conversation + Map + Operation + Wallet
Comerciante = Navigation + Profile + Readiness + Media + Conversation + Catalog + Operation + Wallet
Cliente     = Navigation + Profile + Media + Conversation + Map + Catalog + Operation + Wallet
```

Criar uma segunda tela, segundo chat, segundo upload, segundo pagamento ou segundo mapa só é permitido se houver uma diferença técnica real que não possa ser expressa por configuração. Diferença de texto, destinatário, cor, campos ou regra de acesso não justifica duplicação.

## Módulos únicos

| Módulo | Uma única implementação | Configuração que muda por papel/domínio |
|---|---|---|
| `Media` | seletor, câmera/galeria, recorte/edição, compressão, preview, progresso, retry, cancelamento e envio | finalidade, MIME, limite, proporção, destino, privacidade, política de edição |
| `Conversation` | lista, mensagens, leitura, digitação, anexos, retry, moderação e notificações | participantes, `conversationType`, permissão de escrever, contexto da operação |
| `PaymentAccount` | conectar, sincronizar, status, pendência, saldo, repasse, histórico e ação de correção | provedor, titular, documentos exigidos, taxas, conta destino e permissões |
| `Wallet` | saldo, extrato, recebíveis, transferência, bloqueio e estados de erro | fonte do saldo, moeda, permissões e regras de saque/repasse |
| `Map` | localização, permissão, câmera, marcadores, rota, loading, offline e erro | origem, destino, entidades visíveis, modo de operação e ações no marcador |
| `Operation` | detalhe, linha do tempo, estados, confirmação, cancelamento, atribuição e prova | grafo de estados e transições autorizadas para corrida, pedido ou entrega |
| `Profile` | dados pessoais, endereço, avatar, preferências e checklist | campos, validações, requisitos de prontidão e dados profissionais/comerciais |
| `Catalog` | lista, busca, categoria, detalhe, foto e disponibilidade | produto, serviço, prato, farmácia ou estabelecimento |
| `RoleNavigation` | barra, rail, badges, rota ativa e acessibilidade | itens visíveis, ordem, ícone, contador e rota por papel |

## Contrato de módulo

Cada módulo precisa ter as mesmas quatro partes, independentemente de quem o usa:

```text
ModuleDefinition       contrato publicado pelo Worker
ModuleController       estado, dados e transições do domínio
ModuleView             UI reutilizável e acessível no Flutter
ModulePolicy           permissões, limites e configurações por papel
```

Exemplo: um único `MediaModule` recebe `MediaPolicy.purpose` (`avatar`, `catalog`, `document`, `chat_attachment`, `proof_of_delivery`). A diferença fica no Worker: tamanho, MIME, R2 prefixo, privacidade, retenção e necessidade de revisão. O Flutter não cria um novo picker ou um novo upload por finalidade.

Exemplo: um único `ConversationModule` recebe `ConversationContext` (`ride`, `store_order`, `driver_network`). Participantes, permissões, contexto e moderação variam; UI, anexos, retry, leitura e sincronização são os mesmos.

Exemplo: um único `PaymentAccountModule` recebe `PaymentAccountContext` (`merchant`, `provider`, `freelancer`). Conexão, sincronização, pendências e histórico são comuns; provedor de pagamento, taxas e destino dos repasses vêm da política.

## Jornadas que devem ser iguais

| Necessidade | Passageiro | Motorista | Entregador | Comerciante | Plataforma única |
|---|---|---|---|---|---|
| Início operacional | pedir corrida/pedido | aceitar e executar corrida | aceitar e entregar pedido | receber, preparar e despachar pedido | `OperationalHome` com slots de mapa, fila, saldo e alertas |
| Trabalho ativo | acompanhar corrida/pedido | rota e etapas da corrida | rota e prova de entrega | painel de expedição | `TrackingSlot` + `OperationTimeline` + ações de etapa permitidas |
| Mensagens | chat de corrida/pedido | chat | chat | chat com cliente | `ConversationSlot` + um controlador de anexos |
| Perfil e prontidão | perfil, pagamento, verificação | veículo, disponibilidade, documentos | veículo, documentos, disponibilidade | loja, catálogo, pagamentos, documentos | `ProfileChecklist` e `ReadinessController` por papel |
| Mídia | avatar/comprovante | avatar/documento | avatar/documento/prova | logo, produto, categoria | `MediaUploadService` e políticas declaradas pelo backend |
| Navegação | Home, explorar, pedidos, perfil | Home, atividade, carteira, perfil | Home, entregas, perfil | Hoje, pedidos, loja, mais | `RoleNavigation` declarada no manifesto |

## Modelo de responsabilidade

```text
Worker
  ModuleManifest + ScreenManifest v3
    ├─ composição do documento
    ├─ audiência, ações, bindings e estados permitidos
    ├─ política de fallback
    ├─ navegação declarativa por papel
    ├─ política de mídia por finalidade
    ├─ participantes e regras de conversa
    └─ regras de sincronização de conta e pagamento

Flutter
  ScreenShell
    ├─ valida documento/manifesto e aplica fallback
    ├─ RoleNavigation compartilhada
    ├─ NativeSlot: Map, Tracking, Conversation, Payment, Media
    └─ Módulos reutilizáveis: Media, Conversation, PaymentAccount, Wallet,
       Map, Operation, Profile, Catalog e RoleNavigation
```

O Worker nunca envia código executável. Ele só escolhe componentes previamente registrados. O Flutter nunca decide permissão de domínio; ele somente executa uma ação que o manifesto e a API já permitem.

## Aplicação iniciada

O desenho e a sequência de implantação de conta financeira e carteira estão em [PaymentAccount + Wallet](PAYMENT_ACCOUNT_WALLET_MODULE.md). Ele é o contrato obrigatório antes de substituir fluxos de Point, Connect, recebíveis ou repasses nas telas.

O primeiro módulo compartilhado já está em uso no Flutter:

- `modules/media/media_upload_service.dart` concentra validação de política, stream, cabeçalhos, timeout e progresso de upload.
- Chat que usa `ProviderApi`, verificação privada, logotipo da loja, imagem de categoria e mídias de produto usam o mesmo transporte; fotos e vídeos do produto são enviados em partes com sessão cancelável.
- `modules/media/media_selection_service.dart` é a fronteira única para câmera e galeria; os perfis de motorista e entregador já a usam.
- A API de cada domínio continua interpretando sua própria resposta (por exemplo, `imageUrl`, `logoImage` ou mensagem de erro), sem duplicar a transmissão do arquivo.

O `ConversationModule` também foi iniciado: `ConversationContext` concentra o tipo de conversa (`ride`, direta, grupo, canal ou pedido), participantes, caminhos de mensagem/mídia e capacidades. Corrida e rede de motoristas já entram pelo `ConversationPage`; texto, imagem, vídeo, áudio, documento e localização compartilham o mesmo compositor, presença, leitura, push e transporte de mídia nesses contextos. O chat de pedido passou a usar `StoreOrderConversationDataSource`, a mesma fronteira de mensagens e estado do módulo: cliente, comerciante e entregador mantêm o endpoint textual atual sem duplicar controle de conversa. A migração dos anexos de pedido exige ampliar o schema e o armazenamento privado do pedido antes de ativá-los na interface.

As próximas migrações de mídia devem trocar o `ImagePicker` direto restante por `MediaSelectionService`; a política remota por finalidade e o ciclo de sessão (`create`, `confirm`, `cancel`) seguem como P2.

## Prioridades de implementação

### P0 — evitar divergência nova

1. Completar o `ScreenManifest` com `navigation`, `states` e `mediaPolicies`; Flutter usa-o para montar `RoleNavigation` e validar slots. A rota de boot pode continuar nativa, mas toda rota precisa ter uma chave de manifesto.
2. Criar `ScreenShell` e aposentar novos usos diretos de `ScreenLayoutBody`, `LayoutService` e `http.Client` dentro de telas.
3. Criar contrato de ação único: `ScreenAction { id, enabled, confirmation, analyticsEvent }`. Ações desconhecidas devem ser bloqueadas antes da UI.
4. Proibir novos documentos `blocks` v2; leitura v2 permanece apenas no adaptador de compatibilidade.

### P1 — unificar o que o usuário percebe todos os dias

1. `RoleNavigation`: um componente para passageiro, motorista, entregador e comerciante; destino, ícone, badge, título e condição vêm do manifesto.
2. `MapSlot` e `TrackingSlot`: uma interface de câmera, rota, marcadores, permissão, sem GPS, carregamento e erro. Corrida e entrega passam dados, não widgets de mapa.
3. `OperationTimeline`: estados e transições para corrida, pedido e entrega. Cada domínio fornece o grafo permitido; a apresentação, confirmação e acessibilidade são comuns.
4. `ConversationSlot`: mensagens, anexos, retry, leitura e erro compartilhados para corrida, pedido e rede de motoristas.

### P2 — remover duplicação operacional

1. `MediaUploadService`: `createSession`, `upload`, `confirm`, `cancel` e progresso. Worker fornece política por finalidade: prefixo, MIME, tamanho, TTL, privacidade e destino. Perfis, loja, chat e verificação deixam de chamar `ImagePicker`/HTTP diretamente.
2. `ReadinessController`: checklist comum de identidade, ativo operacional, localização, recebimento e documentos; cada papel declara requisitos e texto.
3. Extrair telas gigantes por domínio: controller, slots, componentes de apresentação e serviços. A primeira meta é nenhuma tela nova ultrapassar 400 linhas; as atuais serão reduzidas por fatias funcionais.

## Sequência de migração sem quebrar produção

1. **Perfil/verificação**: migrar cliente, motorista e entregador para `ScreenShell`, `ProfileChecklist` e `MediaUploadService`. É o melhor piloto porque tem menor criticidade em tempo real.
2. **Comerciante**: migrar navegação, catálogo e expedição para `RoleNavigation`, `OperationTimeline` e upload comum.
3. **Passageiro/motorista/entregador ativos**: migrar mapa, tracking, chat e ações de etapa somente depois de métricas estáveis nos pilotos.
4. Remover o adaptador `blocks` v2 somente quando não existirem layouts publicados dependentes dele.

## Critérios obrigatórios por migração

- Documento inválido, ação desconhecida ou slot ausente não pode abrir tela vazia: deve renderizar fallback seguro e registrar diagnóstico.
- Toda operação tem loading, erro compreensível, reintento e estado vazio padronizados.
- A ação crítica exige confirmação explícita quando houver impacto financeiro, cancelamento ou mudança irreversível.
- Cada fluxo tem teste de contrato Worker↔Flutter, teste de acessibilidade e teste de transição de estado.
- A tela não pode acessar HTTP, `ImagePicker` ou implementação de mapa diretamente; deve usar controlador/slot compartilhado.

## Decisão de gestão

Não dividir o produto por “equipe de tela”. A divisão correta é por plataformas de produto:

1. **Módulos compartilhados**: Media, Conversation, PaymentAccount, Wallet, Map e Operation.
2. **Experiência operacional**: RoleNavigation, TrackingSlot, OperationTimeline e Readiness.
3. **Catálogo e contexto**: perfil, loja, produtos, serviços, corridas e pedidos somente como dados/configuração dos módulos.
4. **Plataforma BDUI**: manifesto, documento, validação, catálogo de módulos e observabilidade.

Cada uma entrega componentes compartilhados para todos os papéis; os domínios só fornecem dados, permissões e regras de transição.
