# Plano final de produto e execução — Flowai/Kelpy

**Objetivo:** transformar os fluxos existentes em um produto integrado, seguro e operável em produção, preparado para ser apresentado a investidores com **dados reais e operações reais**.  
**Não é objetivo:** criar modo investidor, ambiente de demonstração dentro do produto, pedidos fictícios, pagamentos simulados apresentados como reais ou permissões apenas visuais. Ambientes de teste/sandbox podem existir exclusivamente para desenvolvimento e validação, separados da produção.  
**Estado deste documento:** plano de execução baseado no inventário inicial do repositório e nas decisões já registradas. A Fase 0 completa a auditoria de rotas, permissões e dependências antes de qualquer migração ou mudança transversal.

---

## 1. Decisões já definidas

Estas decisões são a base do plano e não devem ser reabertas sem uma nova solicitação:

1. **Arquitetura de produção:** Flutter para os aplicativos; Cloudflare Workers, D1 e R2 como backend/armazenamento de produção. Tratar os servidores Express/Prisma, frontends e ferramentas paralelos como legados ou ferramentas auxiliares até provar que são usados pelo caminho de produção.
2. **Produto para investidores:** apresentar o próprio produto de produção, com negócios, usuários, pedidos, pagamentos e dados reais obtidos de forma autorizada. Não criar um modo especial com dados inventados.
3. **Sequência:** começar pela fundação compartilhada de identidade, papéis, autorização, estados, auditoria e chat contextual; depois entregar verticais completas, uma por vez.
4. **Chat:** toda conversa transacional deve ter um identificador e um proprietário de contexto — corrida, pedido, entrega ou agendamento/serviço. Participam somente as pessoas autorizadas naquele contexto. Ao concluir/cancelar, bloquear novas mensagens e reter o histórico por 30 dias, sujeito à política legal de retenção e exclusão.
5. **Farmácia:** cesta de uma farmácia por pedido; receita pode ser enviada como imagem/PDF, mas preparo e dispensação ficam bloqueados até aprovação de pessoa explicitamente autorizada pela farmácia. Revisão e acesso à receita são auditáveis.
6. **Restaurante/mesa:** QR fixo por mesa; sessão de mesa criada no servidor e limitada a seis horas; visitante pode consultar o cardápio e pedir sem login somente dentro de sessão ativa; garçom acessa por convite e permissão mínima; Pix ou pagamento presencial, confirmado no backend.
7. **Pedidos/entrega:** um carrinho pertence a uma loja; operação inicial de entrega pela loja e entregadores vinculados por convite. Courier não controla pagamentos/recebíveis. Entrega exige confirmação segura de retirada e recebimento.
8. **Pagamentos:** Mercado Pago é o caminho prioritário (Pix, Marketplace/OAuth e Point conforme o fluxo). Só marcar pago com confirmação confiável do provedor. Taxa da plataforma e remuneração do entregador são valores e eventos separados. Dinheiro/cartão na entrega só quando a loja habilitar e a operação correspondente estiver disponível.
9. **Segurança de corrida:** botão SOS e compartilhamento são recursos de segurança no fluxo da corrida, não promessa de acionar autoridades. O SOS existente informa que não liga para emergência; manter essa comunicação explícita. Link público é revogável, temporário e revela somente o mínimo para acompanhamento.
10. **Entrega mobile:** validar cada fatia; gerar APK Android apenas depois da validação final solicitada. Não gerar Flutter Web nem publicar Cloudflare Pages como parte da entrega de APK.

---

## 2. Leitura inicial do repositório e realidade atual

### 2.1 Superfícies do produto encontradas

O repositório contém mais de um conjunto de software. A execução deste plano deve confirmar cada dependência da produção e evitar tratar todo diretório como parte do mesmo aplicativo:

| Área | Evidência encontrada | Tratamento no plano |
|---|---|---|
| Aplicativo principal | `app_flutter/lib/main.dart`, rotas em `app_flutter/lib/widgets/screen_route_registry.dart`, serviços em `app_flutter/lib/services/` | Aplicativo mobile prioritário; mudanças em fatias verificáveis |
| API de produção | `backend/src/worker.ts` e handlers em `backend/src/*Worker.ts` | Cloudflare Worker; validar rotas e bindings antes de alterar |
| Persistência/arquivos | `backend/cloudflare_migrations/`, D1 e binding R2 do Worker | Migrações aditivas; backup antes de migração produtiva |
| Modelo relacional legado/ferramentas | `backend/prisma/schema.prisma`, `backend/src/routes/`, dependências Express/Prisma em `backend/package.json` | Verificar uso real; não introduzir novo caminho de gravação sem justificar |
| Frontend adicional | `frontend/`, `cloudflare/`, `backend-go/`, `autoalinha/`, `pixel_emulator/` e ferramentas | Fazer inventário de ownership/deploy na Fase 0; não ampliar escopo por inferência |

O app Flutter já registra rotas de passageiro, motorista/provedor, comerciante, entregador, farmácia, QR/garçom, corrida, chat, pagamentos e storefront em `app_flutter/lib/main.dart`. Existem handlers de catálogo, serviços, agenda, jantar/mesas, lojas, chat e pagamentos no Worker. Isso comprova componentes existentes, **não** comprova que todo percurso esteja conectado, acessível pelo papel certo ou pronto para produção.

### 2.2 Fatos e lacunas já visíveis

- O enum relacional `UserRole` de `backend/prisma/schema.prisma` contém `CLIENT`, `PROVIDER` e `ADMIN`, enquanto o app também reconhece `STORE_OWNER` e `DELIVERY_DRIVER`. O acesso de loja também usa membership/convites (`StoreAdmin`, `StoreStaff`). A Fase 0 deve mapear a fonte de verdade de cada papel e não assumir que o enum legado governa o Worker.
- A mesa/garçom e o checkout QR já têm handlers, migrations e testes (`storeDiningWorker`, `storefrontWorker`, `1114_store_dining_and_staff.sql`, `1115_guest_dining_checkout.sql`). A nova execução deve preservar o checkout anônimo seguro já acordado.
- As migrations `1114_store_dining_and_staff.sql` e `1115_guest_dining_checkout.sql` já foram aplicadas à produção no trabalho anterior. A Fase 0 deve confirmar o estado remoto e **não reaplicá-las**.
- Produtos já têm opções e variantes em migrations como `1025_store_inventory_and_delivery.sql` e `1078_store_product_options.sql`. Isso não garante estoque e preço por variante, atributos obrigatórios por indústria nem validação uniforme em todos os canais.
- Agenda tem tabelas de serviço, profissional, disponibilidade e agendamento. O handler cancela certos estados, mas o conjunto de regras de remarcação, prazos, sinal e faltas precisa ser especificado e testado.
- A tabela de receita `PharmacyPrescriptionRequest` aceita `PENDING`/`REVIEWED`; o handler atual permite revisão de usuário que passa por `isManagedPharmacyStore` e exclui o arquivo após revisão. Não há, nesse modelo, estados separados de **aprovada/rejeitada**, identificação explícita do revisor nem evidência de autorização profissional regulatória. Ainda precisa ser rastreado se cada transição de pedido/preparo consulta essa receita; não presumir que o bloqueio esteja aplicado apenas porque existe a tela de revisão.
- O app já tem SOS/compartilhamento em `ride_safety_service.dart` e `ride_safety_actions.dart`; o SOS envia solicitação de SMS aos contatos de confiança e não aciona emergência. O fluxo precisa verificar a validade/revogação do link e os estados reais da corrida.
- A criação do link em `worker.ts` grava `RideShareAccess.expiresAt` como `9999-12-31`; a rota pública rejeita corridas concluídas/canceladas e encerra o acesso quando detecta estado terminal. Portanto, “expira no fim da corrida” hoje depende da checagem de estado público, não de um prazo de banco curto. A Fase 10 deve substituir/limitar esse prazo e testar limpeza/revogação.
- Há chat de corrida, chat de pedido por canal Loja/Entregador e conversas sociais de motoristas. O chat da corrida só aceita participantes e estados ativos; as conversas sociais são independentes de pedido/serviço e conflitam com a regra universal desejada. A Fase 1 deve decidir a migração dessas conversas para o modelo contextual sem apagar conteúdo antes de política de retenção e exportação.
- A árvore já estava com **2.111 caminhos alterados** no início desta auditoria. As alterações preexistentes pertencem ao estado de trabalho atual: não reverter, formatar em massa, mover, limpar nem publicar esses caminhos como parte deste plano. O primeiro trabalho deve ser aditivo e restrito aos arquivos autorizados.

### 2.3 Inventário inicial de rotas mobile

Rotas observadas em `app_flutter/lib/main.dart` (a Fase 0 confrontará todas com autorização/API):

- Público/conta: `/`, `/login`, `/register`, `/loja`, `/loja/:slug`, `/:slug`, `/ride-share/:token`.
- Passageiro: `/client/home`, `/client/profile`, `/client/explore`, `/client/favorites`, `/client/trusted-contacts`, `/client/history`, `/client/store-orders`, `/client/food`, `/client/pharmacies`, `/client/beauty`, `/client/beauty/booking`, `/client/ride-details/:id`, `/client/ride-radar/:id`, `/client/ride-chat/:id`, `/client/notifications`, `/client/verification`.
- Loja/restaurante: `/store-owner/home`, `/provider/storefront`, `/provider/stores/:storeId/dining`, `/store-owner/stores/:storeId/dining`, `/client/dining-scan`, `/client/dining-order-confirmation`, `/client/store-staff`, `/client/waiter/:storeId`, `/store-order-chat/:id/:channel`.
- Motorista/provedor: `/provider/home`, `/provider/profile`, `/provider/verification`, `/provider/wallet`, `/provider/activity`, `/provider/settings`, `/provider/ride-chat/:id`, `/provider/network/*`, `/provider/trusted-contacts`, `/provider/point`, `/provider/point-charge`.
- Entregador: `/delivery-driver/home`, `/delivery-driver/profile`.

Essa lista é uma amostra funcional confirmada, não uma especificação final de API. Em cada fase, a rota de tela deve ser rastreada até serviço Flutter, endpoint Worker, autorização, persistência, notificação e estado de erro.

---

## 3. Papéis, hierarquia e painéis

### 3.1 Regra de autorização

O papel selecionado no cliente só controla navegação e apresentação. **A API verifica identidade, participação, membership ativa, escopo do recurso e estado permitido em cada operação.** Não conceder acesso por e-mail, nome, rota escondida ou posse de um `storeId` enviado pelo app.

Separar:

1. **Papel da pessoa** (identidade e capacidade geral).
2. **Vínculo** (pessoa participa daquela loja, corrida, pedido ou agenda).
3. **Ação permitida** (ler, criar, aprovar, cancelar, reembolsar, convidar).
4. **Estado** (a ação ainda é válida naquele ponto do fluxo).

Uma pessoa pode ter mais de um vínculo; a experiência não deve exigir contas duplicadas sem uma justificativa de autenticação/negócio. Manter as regras já existentes de cadastro separado onde elas forem necessárias, mas documentar os vínculos efetivamente retornados pelo backend.

### 3.2 Matriz de pessoas e responsabilidades

| Papel | Painel/rota principal | Pode fazer | Não pode fazer |
|---|---|---|---|
| Visitante | Home pública, storefront, QR da mesa | Consultar conteúdo público; iniciar pedido apenas no QR com sessão de mesa ativa; acessar somente recibo/status via token temporário | Consultar histórico do usuário; criar pedido comum; usar chat de loja sem pedido; acessar dados pessoais de outros clientes |
| Cliente/passageiro | `/client/*` | Perfil, endereço, corrida, pedido, agendamento, pagamento próprio, avaliação e chat pertencente ao seu recurso | Alterar operação/estado da loja ou corrida alheia; ver dados além do necessário |
| Motorista/provedor | `/provider/*` | Cadastro/verificação; disponibilidade; aceitar e operar corridas elegíveis; chat somente da corrida atribuída; navegação e recebimento conforme integração | Ver passageiro fora do serviço atribuído; modificar preço/pagamento confirmado; atuar antes da elegibilidade documental |
| Entregador | `/delivery-driver/*` | Cadastro/verificação; receber oferta de loja vinculada; aceitar/liberar antes da retirada; confirmar PIN de retirada e entrega; atualizar localização durante entrega ativa | Conectar-se a qualquer loja por conta própria; cobrar comissão/recebível no app; alterar pagamento do pedido |
| Proprietário da loja | `/store-owner/home`, painel storefront | Reclamar/cadastrar estabelecimento sujeito à aprovação; gerenciar memberships, catálogo, equipe, preços, pedidos, agenda e meios de recebimento da própria loja | Acessar/administrar loja sem vínculo ativo; aprovar exceções fora de alçada; ver receita médica sem motivo de trabalho autorizado |
| Gerente/administrador da loja | Painel da loja | Operar recursos delegados pelo owner, dentro de permissões e da loja vinculada | Criar owner, transferir propriedade ou acessar outras lojas sem concessão explícita |
| Garçom | Tela dedicada de mesas | Ver mesas/sessões autorizadas, registrar pedido e acompanhar estado; usar canal contextual do pedido | Gerenciar catálogo, pagamentos/conta da loja, convites ou permissões administrativas |
| Farmacêutico/revisor autorizado | Fila restrita da farmácia | Ver arquivo da solicitação atribuída, registrar decisão e justificativa e liberar fluxo somente quando aprovado | Aprovar por papel genérico de cliente/provedor; remover evidências de auditoria; preparar/dispensar solicitação pendente/rejeitada |
| Profissional/estabelecimento de serviço | Painel da loja/provedor | Definir serviços, profissionais, disponibilidade e atender agendamentos/solicitações vinculados | Acessar agenda de outro estabelecimento; alterar silenciosamente histórico ou cobrança |
| Operador/suporte interno | Painel administrativo existente | Investigar casos, suporte, moderação e ações excepcionais auditadas | Tornar-se participante invisível de conversa ou alterar pagamentos sem autorização e trilha de auditoria |
| Administrador da plataforma | Painel admin | Configurar políticas globais, revisar claims, gerir categorias e investigar eventos conforme privilégio mínimo | Usar acesso global sem motivo, trilha e separação de funções |

### 3.3 Entregáveis da fundação de autorização

- Definir o esquema oficial de papéis e memberships para os papéis atualmente distribuídos entre `CLIENT/PROVIDER/ADMIN`, `STORE_OWNER`, `STORE_ADMIN`, `WAITER`, `DELIVERY_DRIVER` e autorização farmacêutica.
- Especificar a matriz endpoint × papel × membership × estado; aplicar no Worker e validar chamadas diretas sem UI.
- Garantir owner bootstrap/transferência com confirmação e auditoria; convite com expiração, uso único e revogação; membership removida perde acesso imediatamente.
- Definir políticas de sessão, revogação, recuperação, rate-limit, device/token e notificações de segurança.
- Criar testes negativos para IDs de outra loja, outro pedido, outro cliente, convite vencido, papel removido, token expirado e replay.

---

## 4. Cadastro comercial e catálogo por tipo de negócio

### 4.1 Cadastro comum de estabelecimento

Todo cadastro deve usar a taxonomia interna de negócios e capacidades, onboarding de local/endereço, revisão de claim quando aplicável e configuração explícita das capacidades. Reutilizar o onboarding atual de Mapbox e `StoreBusinessCategory`; não exigir Google Business Profile. Campos comuns:

- identidade legal/comercial e responsável; nome de exibição; categoria primária e secundárias; descrição;
- endereço/localização validada, área de atendimento, horários e feriados;
- contatos públicos, logotipo/capa e mídias com origem/licença;
- capacidades habilitadas: catálogo, preparo, retirada, delivery, agenda, orçamento, visita ao local, serviço emergencial;
- equipes e permissões; políticas de cancelamento e antecedência; meios de pagamento; integrações OAuth/Point;
- estado de verificação, pendências, revisor e histórico de alterações.

O cliente só vê ações compatíveis com as capacidades publicadas. Categoria não deve ser utilizada como substituto de autorização.

### 4.2 Campos e regras específicas

| Vertical | Cadastro do estabelecimento | Oferta/item e validações |
|---|---|---|
| Restaurante/lanchonete/padaria | Tipo de cozinha; horários; retirada/delivery/salão; zona e taxa; prazo/preparo; mesas/QR; equipe de garçons | Nome, descrição, preço, imagem/vídeo; ingredientes, alergênicos e substituições; opções/adicionais com preço, grupos obrigatórios/opcionais, limites; combos; tempo de preparo; estoque/indisponibilidade; observação do pedido |
| Farmácia | Identificação/licenças e responsável; área/horário; gestão de estoque e equipe autorizada; política de receita e entrega | Produto, apresentação/dosagem quando aplicável, fabricante, preço e estoque; controlar produto que exige receita; upload privado validado; decisão **PENDING/APPROVED/REJECTED/NEEDS_INFO** com autor, horário e justificativa; impedir preparo, pagamento final/dispensação e entrega até a aprovação necessária |
| Moda/roupa/calçado | Categorias, tamanhos e tabela de medidas, retirada/delivery e política de troca | Modelo, cor, tamanho, material, SKU, imagens por variante, estoque/preço por variante, grade e indisponibilidade; não tratar variantes como texto livre sem validação quando afetarem estoque |
| Eletrônicos/materiais diversos | Categorias e especificações aplicáveis; retirada/delivery; garantia e nota fiscal quando suportadas | Marca, modelo, voltagem, potência/capacidade, compatibilidade, dimensão/material, SKU, estoque, preço, garantia, lote/série quando necessário; filtrar opções incompatíveis antes de comprar |
| Beleza/consultórios e serviços agendados | Profissionais, serviços, duração, preço, endereço, agenda, intervalos, antecedência, política de cancelamento/remarcação e atendimento no local/externo | Serviço, profissional, duração, preço/sinal, recursos necessários, disponibilidade; reserva atômica do slot e prevenção de conflito; confirmação, lembrete, remarcação e histórico |
| Serviços por orçamento/emergência | Profissões/capacidades, região, raio, horário de atendimento, preço por modelo, documentos e meios de contato | Descrição, local, categoria/profissão, mídia/fotos, urgência, escopo, orçamento/proposta, material, marcos, aceite e conclusão; emergência não deve ser confundida com corrida nem promessa de atendimento imediato |
| Comércio genérico | Categoria ampla, catálogo, meios de cumprimento e políticas | Produto, atributos tipados por categoria, variantes, preço, estoque, mídia, garantia/validade quando aplicável, entrega ou retirada |

As capacidades acima devem ser modeladas/validadas pelo backend e refletidas em formulários e telas; não criar uma tela universal com campos irrelevantes. O catálogo universal existente (`universalCatalogWorker.ts` e migrations 1097–1107) deve ser conciliado com o catálogo de loja antes de duplicar estoque, pedido ou pagamento.

---

## 5. Fluxos ponta a ponta e estados

### 5.1 Corrida, segurança e pagamento

1. Cliente define origem/destino, categoria do veículo, preço/tender disponível e confirma solicitação autenticada.
2. Worker valida coordenadas, preço, idempotência, disponibilidade, sessão e método de pagamento; abre ciclo de ofertas.
3. Motorista aprovado e online recebe oferta; ao aceitar, fica vinculado; passageiro recebe identidade/veículo e atualizações de estado.
4. Antes da viagem: rota até embarque, localização fresca, validação do PIN e chat restrito aos participantes.
5. Durante a corrida: localização e progresso; compartilhar viagem cria link revogável; SOS segue o aviso explícito de que envia SMS aos contatos e não chama emergência.
6. Concluir: calcular e confirmar valor; captura/Point/cash conforme tender; registrar recibo, avaliação, evento e encerramento de chat.
7. Toda transição incerta de pagamento deve ser reconciliada antes de permitir outro tender; impedir dupla cobrança.

Estados a documentar e testar: `PENDING` → `OFFERED` → `ACCEPTED` → `ARRIVED` → `IN_PROGRESS` → `COMPLETED`, mais recusa, expiração, no-show, cancelamentos, disputa e falha de pagamento. Os estados exatos precisam ser extraídos dos handlers e consolidados com as variantes reais já usadas.

**SOS/compartilhamento já encontrados:** `RideSafetyActions` expõe compartilhar, SOS e revogar; `RideSafetyService` chama trusted contacts, `/services/:id/share-link`, `/services/:id/sos` e acompanhamento público. Validar no servidor prazo real do token, revogação, destinatários e estados permitidos. Não mostrar endereços/identificadores completos a visitantes.

### 5.2 Pedido de loja, restaurante, QR e entrega

1. Descoberta por busca/categoria/feed; conferir loja aberta, capacidade, estoque, área e horário.
2. Criar carrinho de uma loja; selecionar variante/opções; servidor recalcula subtotal, desconto, taxa e disponibilidade.
3. Checkout: endereço/mesa/retirada; endereço e preço de entrega verificados no servidor; opção de pagamento restrita à capacidade e ao método habilitado pela loja.
4. Criar pedido com idempotência. Pedido QR anônimo só aceita mesa + sessão ativa; token de recibo/status é temporário e específico ao pedido.
5. Loja aceita ou solicita tratamento permitido; preparo só começa depois das condições do negócio (inclusive receita aprovada).
6. Atribuir entregador autorizado da loja, quando aplicável; entrega própria pode ser executada pela equipe da loja conforme fluxo registrado.
7. PIN de retirada e PIN de recebimento; GPS atual e eventos; cliente vê tracking e chat da loja/entregador sem sair do pedido.
8. Confirmar pagamento apenas pelo provedor/backend; encerrar chats e gravar estado final, comprovante, reclamação e avaliação.

Estados mínimos para consolidar: criado/aguardando confirmação, aceito, preparando, pronto, aguardando retirada, entregador atribuído, coletado, em rota, entregue, cancelamento solicitado, cancelado, falha/reembolso e disputa. Não permitir saltos de estado que desrespeitem preparo, receita, retirada, confirmação de pagamento ou autorização.

**Restaurante de mesa:** proprietário/gerente abre sessão de até 6h; QR fixo aponta para mesa; cliente sem login recebe cardápio e solicita pedido; garçom usa convite ativo e escopo mínimo; finalizar mesa fecha a sessão. Sessão expirada impede novo pedido, mesmo se o QR físico continuar igual.

### 5.3 Farmácia e receita

1. Cliente escolhe uma farmácia; produto com exigência regulatória ativa o upload privado da receita.
2. Backend valida formato, tamanho, integridade e vínculo cliente/farmácia; guarda arquivo privado em R2, sem URL pública.
3. Pedido fica em estado de revisão e nunca é enviado para preparo/dispensação enquanto pendente.
4. Usuário com papel profissional/autorização válida e vínculo ativo revisa a solicitação, registra aprovado/rejeitado/mais informação, justificativa e trilha de auditoria.
5. A aprovação libera apenas os próximos passos permitidos; rejeição ou solicitação de informação notifica o cliente e oferece canal vinculado àquela solicitação.
6. Excluir ou expirar a imagem conforme política segura após decisão e necessidade legal; registrar evento sem reter conteúdo sensível desnecessário.
7. Somente depois de conferência de pedido, estoque e regra regulatória há preparo, pagamento conforme fluxo legal e entrega/retirada.

O estado `REVIEWED` isolado não pode ser interpretado como aprovado. Definir regras por categoria de medicamento e validação regulatória com responsável competente antes de produção.

### 5.4 Agendamento de beleza/serviço

1. Cliente escolhe local, serviço, profissional e slot realmente disponível.
2. Reserva transacional bloqueia slot e captura o vínculo de preço/duração vigentes.
3. Estabelecimento confirma ou recusa; pagamento de sinal/valor, se aplicável, deve estar associado ao agendamento.
4. Chat contém apenas contexto e participantes do agendamento; mensagens não se transformam em contato livre fora do serviço.
5. Conclusão, ausência, cancelamento e remarcação atualizam slot, pagamento, agenda, lembrete e métricas de uma só vez.

O handler atual permite cancelamento de `PENDING`/`CONFIRMED` e não expõe, no caminho verificado, uma operação explícita de remarcação. Antes de codar a nova política, estabelecer janela de cancelamento, taxas/sinal, número de remarcações e comportamento de falta, tudo configurável e apresentado antes da confirmação.

### 5.5 Orçamento, visita e serviço emergencial

Criar solicitação com categoria/profissão, localização, evidências e modalidade; selecionar profissionais/lojas elegíveis; receber propostas comparáveis; cliente escolhe; registrar marcos, materiais, visita e aprovação de conclusão; resolver disputas e garantia. Manter separado de pedidos de catálogo, agenda e corridas, integrando apenas identidade, pagamento, localização e chat contextual.

---

## 6. Pagamentos, cancelamentos e reembolsos

### 6.1 Regras de pagamento

- Uma única camada de domínio deve normalizar status e eventos entre corrida, catálogo, loja, serviço e Point; a implementação deve reutilizar `paymentProcessor`/ledger já existentes onde couber.
- Mercado Pago Marketplace usa OAuth do vendedor e split conforme a regra de cada vertical. Segredos e tokens ficam no Worker/armazenamento protegido; nunca no APK.
- Pix: criar cobrança com expiração, processar webhook validado e reconciliar consulta de status; cliente nunca define `PAID`.
- Point na entrega: a conta/terminal pertence ao recebedor definido para aquele fluxo. Courier pode operar terminal autorizado sem receber credencial/controle de conta.
- Dinheiro na entrega somente se explicitamente habilitado pela loja e compatível com o pedido. Não criar botão de confirmação que o cliente controle sozinho.
- Taxa da plataforma, valor do vendedor, custo de entrega, saldo do courier e reembolso são registros distintos.
- Requisições de criação/captura/reembolso são idempotentes, auditadas e resistentes a callback duplicado ou fora de ordem.
- Produção só usa credenciais e webhooks reais. Testes automatizados e sandbox não podem gerar registros que pareçam transações reais na produção.

### 6.2 Cancelamentos existentes a preservar e integrar

As regras abaixo são decisões anteriores registradas; o plano deve verificar sua implementação atual antes de alterar:

| Situação | Regra acordada |
|---|---|
| Comida paga por Pix antes da aceitação | Cancelar sem custo |
| Comida Pix após aceitação | Solicitação ao estabelecimento; resposta em até 5 min; silêncio vai ao suporte, sem aprovação automática |
| Preparo atrasado mais de 10 min / entrega em rota mais de 15 min | Cancelamento automático com reembolso integral para Pix, sujeito à política configurável e situação reconciliada |
| Comida paga na entrega | Sem cancelamento direto após confirmação; suporte conforme estágio |
| Farmácia/outros bens antes da retirada | Permitir conforme estado e política configurada |
| Farmácia/outros bens após retirada | Suporte; não declarar cancelado enquanto não houver resolução operacional |
| Reclamação após entrega | Até 48h, com análise humana; não emitir reembolso automático |
| Corrida | Aplicar política versionada por estágio, geofence, movimento/no-show, taxa e disputa; manter os casos pendentes sem cobrar duas vezes |
| Agendamento/serviço | Política por negócio e estado, com reabertura atômica do horário e trilha de reembolso/sinal; prazos exatos ficam como decisão bloqueante da fase de agenda |

Todas as janelas de 5/10/15/48 horas ou minutos precisam estar em configuração versionada apropriada, ser exibidas ao cliente antes de confirmar e ter testes de fronteira. Não confiar no relógio do aparelho.

---

## 7. Chat contextual, privacidade e auditoria

### 7.1 Contexto obrigatório

Cada canal possui um único `contextType` + `contextId` e lista calculada de participantes. Exemplos: `RIDE/serviceRequestId`, `STORE_ORDER/orderId + STORE|COURIER`, `APPOINTMENT/appointmentId`, `SERVICE_REQUEST/requestId`, `PHARMACY_PRESCRIPTION/requestId`. O cliente não escolhe os participantes nem altera o contexto por payload.

Rotas de chat sociais de motoristas (`/provider/network/chat/:id` e `group-chat/:id`) devem ser avaliadas contra essa regra. Não migrar ou excluir mensagens sem exportação/retenção; impedir novas conversas fora de contexto depois de definir estratégia de migração e comunicar a mudança.

### 7.2 Regras de conversa

- Autorizar leitura e escrita no servidor por membership e estado do recurso.
- Não permitir conversa entre cliente e toda a loja quando o pedido pertence a outra pessoa; separar canais de loja e entregador quando necessário.
- Enviar documentos/fotos apenas quando permitidos no contexto; URLs privadas, limites, validação real do arquivo, varredura e expiração.
- Bloquear envio no terminal e durante estados suspensos; histórico somente leitura até 30 dias após conclusão/cancelamento; depois excluir/anomizar conforme obrigações legais e política de backup.
- Notificações não expõem texto, receita, endereço ou coordenadas em lock screen sem consentimento/configuração.
- Registrar denúncia, bloqueio, moderação, leitura relevante e ações de suporte, sem logar token ou conteúdo de saúde.

### 7.3 Observação operacional

O chat de corrida já verifica participantes e estados ativos (`backend/src/rideChatWorker.ts`). O chat de pedido usa canal de loja/entregador (`app_flutter/lib/widgets/store_order_chat_screen.dart`). Revisar polling, lifecycle, anexos, presença e encerramento. Evitar duplicar infraestrutura: extrair contrato compartilhado apenas depois de provar compatibilidade dos fluxos.

---

## 8. Fases executáveis

Cada fase entrega comportamento completo e testável; a etapa seguinte depende dos critérios de saída. Alterações serão pequenas, preservando o worktree existente. A sequência não autoriza publicar código não validado.

### Fase 0 — Auditoria funcional e mapa do código

**Objetivo:** fechar o inventário antes de tocar nos fluxos, incluindo rotas Flutter, endpoints Worker, migrations, permissões e testes.

- [ ] Confirmar quais diretórios e configurações realmente fazem deploy de produção e quais são legados (Flutter, Worker, frontend, Express/Prisma, backend-go, scrapers).
- [ ] Catalogar cada rota em `app_flutter/lib/main.dart` e `screen_route_registry.dart`: screen → service/API → handler → tabela/migration → notificação → testes.
- [ ] Enumerar papéis reais no `/auth/me`, registro/login, `currentUser`, `AuthProvider`, StoreAdmin/StoreStaff e perfis de entregador/provedor.
- [ ] Catalogar rotas e estados nos handlers: `worker.ts`, `storefrontWorker.ts`, `storeManagementWorker.ts`, `storeAppointmentsWorker.ts`, `storeDiningWorker.ts`, `storeServiceRequestWorker.ts`, `serviceMarketplaceWorker.ts`, `rideChatWorker.ts`, pagamentos e despacho.
- [ ] Identificar rotas/telas sem backend, backend sem UI, telas que usam mock/local demo data, jobs/workers sem produção e endpoints duplicados.
- [ ] Criar matriz de permissões e máquina de estados atual × desejada, incluindo erros, retries e idempotência.
- [ ] Levantar base de testes focados e falhas preexistentes sem corrigir problemas não relacionados.

**Saída verificável:** mapa do código dentro deste arquivo atualizado com nomes de rota/handler/migration exatos; lista de divergências confirmada por teste ou chamada local; nenhum dado/ambiente de produção alterado.

### Fase 1 — Identidade, papéis, autorização e trilha de auditoria

**Arquivos principais a avaliar:** `backend/src/worker.ts`, handlers de onboarding/loja/courier/farmácia/admin, `backend/cloudflare_migrations/`, `app_flutter/lib/providers/auth_provider.dart`, `auth_service.dart`, `user_model.dart`, `main.dart`.

- [ ] Definir fonte de verdade e hierarquia de papéis; separar papel global de memberships e capacidades por estabelecimento.
- [ ] Implementar autorização backend compartilhada para `storeId`, `orderId`, corrida, appointment e revisão de receita; não usar apenas allowlist de rota Flutter.
- [ ] Adicionar membership/convite/remoção com expiração, uso único, revogação imediata e papel mínimo.
- [ ] Criar papel farmacêutico/revisor verificável e distinto de owner/gerente genérico; exigir vínculo aprovado.
- [ ] Registrar eventos críticos (aprovação, recusa, cancelamento, reembolso, convite, retirada, acesso a documento) com ator, contexto, timestamp e motivo.
- [ ] Compatibilizar claims JWT e perfis existentes sem bloquear usuários legítimos; migração com backfill e rollback documentados.

**Testes:** matriz autorizados/negados por endpoint; IDs cross-tenant; convite expirado/revogado; papel removido com token ativo; revisão por usuário sem autorização; repetição de ação; sessão expirada.

### Fase 2 — Estados canônicos e eventos do ciclo de vida

**Arquivos principais:** Worker handlers por domínio, `backend/src/lib/` para políticas/ledgers, `app_flutter/lib/models/`, `services/`, `screens/`, `widgets/`.

- [ ] Desenhar estados e transições legais para corrida, pedido, pagamento, entrega, agenda, serviço/orçamento e receita.
- [ ] Separar estados comerciais, de pagamento e de cumprimento; impedir que `status=DELIVERED` implique pagamento quando ainda não confirmado.
- [ ] Aplicar idempotência, concorrência/atomicidade (slot, estoque, retirada), eventos duráveis e reconciliação de webhooks.
- [ ] Criar eventos notificados de forma idempotente para todos os participantes, com payload mínimo.
- [ ] Normalizar encerramento, disputa, cancelamento e recuperação de estados inconclusivos.

**Testes:** transição válida, transição proibida, corrida entre duas requisições, replay, callback duplicado/fora de ordem, falha após persistência parcial e reconciliação segura.

### Fase 3 — Chat contextual e ciclo de vida de 30 dias

**Arquivos principais:** `backend/src/rideChatWorker.ts`, `storefrontWorker.ts`, `serviceMarketplaceWorker.ts`, migrations de mensagens, `app_flutter/lib/modules/conversation/`, `conversation_screen.dart`, `store_order_chat_screen.dart`, telas de corrida, pedidos, agenda e serviços.

- [ ] Definir tabela/contrato comum ou adaptar as tabelas atuais sem duplicar histórico; cada mensagem deve carregar contexto imutável.
- [ ] Integrar chat de appointment/serviço/solicitação/farmácia sem abrir canal global.
- [ ] Fechar escrita no estado terminal; leitura apenas pelo período acordado de 30 dias.
- [ ] Definir migração das conversas sociais atuais de motoristas para o requisito contextual; preservar feed/comentários que não sejam chat transacional.
- [ ] Implementar limpeza de conteúdo expirado com auditoria mínima e sem apagar evidência ainda sob disputa/legal hold.
- [ ] Ajustar polling/push e lifecycle sem perder mensagens ou recibos de leitura.

**Testes:** participante válido/inválido; acesso cruzado; contexto imutável; bloqueio após terminal; histórico até 30 dias e recusa após expiração; retenção legal/hold; mídia sem vazamento; notificação sem dado sensível.

### Fase 4 — Cadastro do comerciante e painéis por capacidade

**Arquivos principais:** `backend/src/storeOnboardingWorker.ts`, `storeManagementWorker.ts`, `storeMerchantInsightsWorker.ts`, `app_flutter/lib/widgets/merchant_onboarding_sheet.dart`, `screens/provider/provider_store_dashboard_screen.dart`, `provider_store_dining_screen.dart`, `models/store.dart`.

- [ ] Fechar taxonomy/capability registry e mapeamentos por tipo de negócio; fallback genérico explícito.
- [ ] Revisar onboarding de local/claim, aprovação administrativa e configuração legal/comercial.
- [ ] Dividir painéis por capability e permission: owner, gerente, garçom, profissional, revisor de farmácia.
- [ ] Implementar dados reais do painel (pedido, estoque, agenda, receita, comissão, entrega, integrações); remover mocks do caminho de produção.
- [ ] Mostrar estados de verificação, integração desconectada, falha de webhook e estoque sem inventar sucesso.

**Testes:** cadastro por categoria; capability negada; claim já existente; mudança de categoria com pedidos ativos; owner/gerente em lojas diferentes; painel com dados reais de API.

### Fase 5 — Catálogo tipado, estoque e checkout por setor

**Arquivos principais:** `backend/src/universalCatalogWorker.ts`, `storefrontWorker.ts`, `storeManagementWorker.ts`, migrations 1019, 1025, 1078 e 1097–1107, `app_flutter/lib/models/store.dart`, `store_service.dart`, `store_cart.dart`, telas de loja.

- [ ] Unificar caminho de catálogo universal e catálogo de loja; definir se um é fonte de verdade e como migram itens existentes.
- [ ] Validar variantes/atributos por categoria no servidor, estoque por variante, preço e disponibilidade.
- [ ] Restaurante: ingredientes/alergênicos, grupos de adicionais, obrigatoriedade, quantidade, preparo, indisponibilidade e recibo consistente.
- [ ] Moda: cor/tamanho/modelo/SKU e saldo por variante.
- [ ] Eletrônicos/materiais: modelo/voltagem/especificação/compatibilidade e garantia conforme categoria.
- [ ] Checkout one-store, validação server-side de preço/desconto/taxa/entrega, endereço confirmado e idempotência.
- [ ] Preservar catálogo/feed social de comida e checkout QR existentes, corrigindo apenas gaps comprovados.

**Testes:** opção obrigatória ausente, combinação inválida, estoque concorrente, preço adulterado, duas lojas no carrinho, capacidade incompatível, cupom expirado e QR sem sessão ativa.

### Fase 6 — Farmácia: receita, revisão autorizada e entrega

**Arquivos principais:** `backend/src/serviceMarketplaceWorker.ts`, `storefrontWorker.ts`, `storeManagementWorker.ts`, migration `1113_pharmacy_prescription_intake.sql`, `app_flutter/lib/services/pharmacy_service.dart`, `screens/client/pharmacy_screen.dart`, `widgets/pharmacy_prescription_page.dart`, `pharmacy_prescription_review_page.dart`.

- [ ] Distinguir `PENDING`, `APPROVED`, `REJECTED`, `NEEDS_INFO`, `EXPIRED` e eventual revogação; armazenar revisor autorizado, motivo, timestamps e versão da regra.
- [ ] Revalidar assinatura e conteúdo dos uploads; acesso privado; limitar download a revisores vinculados; impedir URL pública/cache.
- [ ] Integrar receita a item/pedido de farmácia e aplicar guarda backend antes de aceitar/preparar/dispensar.
- [ ] Implementar reenvio de receita/solicitação de informação e notificação segura.
- [ ] Definir prazo de retenção e exclusão compatível com exigência legal, preservando trilha sem conteúdo desnecessário.
- [ ] Conectar chat ao pedido/solicitação correspondente, nunca ao número de telefone pessoal.

**Testes:** formato/tamanho adulterado; loja divergente; usuário gerente sem papel farmacêutico; acesso após remoção de vínculo; preparo pendente/rejeitado; corrida entre revisão e pedido; falha de exclusão; webhook/pagamento antes da aprovação.

### Fase 7 — Restaurantes, salão, garçom e pedido QR

**Arquivos principais:** `storeDiningWorker.ts`, `storefrontWorker.ts`, `storeMercadoPagoWorker.ts`, `1114_store_dining_and_staff.sql`, `1115_guest_dining_checkout.sql`, `screens/client/client_dining_qr_scanner_screen.dart`, `client_waiter_tables_screen.dart`, `provider_store_dining_screen.dart`, `storefront_pages.dart`.

- [ ] Confirmar ciclo abrir/expirar/fechar sessão e fechamento de conta/mesa.
- [ ] Testar papel waiter, convite, revogação e criação por mesa sem acesso ao painel administrativo.
- [ ] Garantir cálculo de itens/adicionais, inclusão de observação, preparo, status de cada pedido e pagamento presencial/Pix.
- [ ] Manter checkout de visitante restrito ao QR e sessão; token só para pedido específico, expiração e política de recuperação segura.
- [ ] Proteger contra replay, duplicação de pedido, sessão encerrada e mesa/loja adulterada.

**Critério de pronto:** compra sem login só funciona pelo QR válido; cliente logado, garçom e gerente têm ações separadas; pagamento só fecha após confirmação correta.

### Fase 8 — Agenda, profissionais e remarcação

**Arquivos principais:** `storeAppointmentsWorker.ts`, migrations `1036_store_appointments_and_branding.sql`, telas `client/beauty_booking.dart`, `beauty_service_detail.dart`, `beauty_screen.dart`, serviços/modelos de store.

- [ ] Definir política de cancelamento/remarcação, sinal, faltas, atraso e reembolso, por negócio com limites globais.
- [ ] Reservar slots sem double booking e liberar atomicamente em cancelamento ou recusa.
- [ ] Implementar alteração de horário com confirmação de ambas as partes e atualização de disponibilidade.
- [ ] Notificações/lembretes; painel de agenda e profissional; ausência e conclusão registradas.
- [ ] Associar pagamentos e chat ao `appointmentId`; bloquear novo chat no terminal.

**Testes:** duas reservas concorrentes, timezone/DST, horário passado, conflito de profissional/recurso, remarcação, slot reaberto, cancelamento fora da janela e reembolso pendente.

### Fase 9 — Despacho e entrega ponta a ponta

**Arquivos principais:** `backend/src/storeManagementWorker.ts` (inclui `handleDeliveryDriverRoute`), `storefrontWorker.ts` (pedido, tracking e quote de entrega), migrations `1025_store_inventory_and_delivery.sql`, `1028_store_delivery_pricing.sql`, `1030_store_owned_delivery.sql`, `1032_delivery_courier_profile_verification.sql`, `app_flutter/lib/services/store_service.dart`, `screens/delivery_driver/delivery_driver_home_screen.dart`, `delivery_driver_profile_screen.dart` e `widgets/storefront_pages.dart`. `backend/src/driverDispatchWorker.ts` é o despacho de corridas; não é o handler principal da entrega de pedidos de loja.

- [ ] Vincular entregador à loja por convite/owner e validar documentos/veículo antes de aparecer disponível.
- [ ] Oferecer pedido somente a courier elegível, com aceite/recusa/expiração e liberação pré-retirada.
- [ ] Antes de coleta, permitir reoferta e cancelamento conforme estado; depois de coleta, encaminhar incidente ao suporte, sem fingir que o pacote voltou.
- [ ] Validar PIN de retirada e entrega server-side, hash, limite de tentativas, idempotência e estado.
- [ ] Calcular rota/taxa no backend; atualizar localização só durante entrega ativa; expor última localização fresca e indicador stale.
- [ ] Confirmar Point/Pix/dinheiro conforme capacidade, reconciliação, entrega e destinatário; separar remuneração do courier.
- [ ] Chat cliente-loja e cliente-courier com canais restritos ao mesmo pedido.

**Testes:** courier não convidado, outro storeId, documento pendente, PIN incorreto/força bruta, reoferta concorrente, localização velha, taxa adulterada, entrega duplicada e terminal/pagamento pendente.

### Fase 10 — Corrida, SOS e compartilhamento de localização

**Arquivos principais:** `backend/src/worker.ts` (rotas `/services/:id/share-link`, `/services/:id/sos`, `/public/track/:token`), `rideChatWorker.ts`, `lib/liveLocation.ts`, `lib/ride_safety.ts`, migrations `1001_trusted_contacts.sql`, `1004_ride_share_access.sql`, `1016_ride_location_samples.sql`, `app_flutter/lib/services/ride_safety_service.dart`, `widgets/ride_safety_actions.dart`, `screens/client/trusted_contacts_screen.dart`, telas de corrida e passageiro.

- [ ] Verificar elegibilidade de SOS/link por estado e papel; limitar repetição, registrar resultado real de cada SMS sem expor telefone completo.
- [ ] Definir validade do link no servidor até encerramento da corrida, revogação e expiração de segurança; não depender só do texto do app.
- [ ] Garantir que endpoint público exiba apenas informações necessárias e pare de fornecer localização após terminal/expiração.
- [ ] Confirmar fallback quando provedor SMS falha, sem mostrar sucesso falso; manter aviso de que SOS não aciona emergência.
- [ ] Revisar atualização de posição, freshness, consentimento e compartilhamento com trusted contacts.

**Testes:** corrida de outro cliente, status fora da janela, token expirado/revogado, uso após corrida, ausência de contato, SMS recusado, repetição do SOS e remoção do contato confiável.

### Fase 11 — Pagamentos e reconciliação operacional

**Arquivos principais:** `backend/src/lib/paymentProcessor.ts`, `pointPaymentLedger.ts`, `storeMercadoPagoWorker.ts`, `storeMercadoPagoPointWorker.ts`, `paymentIntegrationWorker.ts`, `paymentWalletWorker.ts`, migrations 1029, 1042–1047, 1061–1062; Flutter payment services/screens.

- [ ] Documentar source of truth de status para cada provider e vertical.
- [ ] Garantir webhooks autenticados, idempotentes, com reconciliação e fila de falhas observável.
- [ ] Cobrir reembolso total/parcial, cancelamento antes/depois de captura e disputa.
- [ ] Garantir que usuário só veja e use as próprias integrações, cartões e recibos.
- [ ] Verificar OAuth, rotação/revogação, terminal associado ao recebedor, taxas e settlement separado.
- [ ] Criar runbook para charge pendente/incerta; não permitir fallback para cash durante charge incerta.

**Testes:** assinatura inválida, credencial ausente, idempotência, webhook duplicado/atrasado, timeout com status incerto, reembolso rejeitado e multi-conta.

### Fase 12 — Operação, privacidade e preparo para apresentação

- [ ] Testar fluxos em dispositivo Android real, rede instável, permissão negada e recuperação após encerramento do app.
- [ ] Validar LGPD: base legal/consentimento, minimização, exportação/exclusão, retenção de chats, documentos e localização; revisar dados sensíveis de saúde.
- [ ] Ativar logs/métricas sem tokens, mensagens, receita, CVV ou coordenadas desnecessárias; alertas para falha de pagamentos, despacho, SMS e migrations.
- [ ] Confirmar backup D1, restore ensaiado e procedimento de rollback antes de mudança produtiva.
- [ ] Executar testes Flutter focados e regressão, backend test/lint/typecheck e build Worker production dry-run; corrigir regressões introduzidas.
- [ ] Publicar somente Worker testado quando backend fizer parte da fatia; confirmar `/health`, logs e jornadas críticas; não publicar Pages.
- [ ] Fazer revisão de segurança das regras de autorização, uploads R2, tokens públicos, CORS, webhooks, rate-limit e dados pessoais.
- [ ] Gerar APK Android final somente após aprovação das validações; registrar versão/hash e testar instalação/fluxos críticos.
- [ ] Preparar roteiro de apresentação usando dados reais autorizados, contas comerciais e transações reais explícitas. Nunca exibir informações pessoais/sensíveis sem consentimento.

---

## 9. Mapa inicial de arquivos por domínio

### Flutter

- Navegação/autorização de UI: `app_flutter/lib/main.dart`, `widgets/screen_route_registry.dart`, `utils/auth_route_policy.dart`.
- Sessão/contas: `providers/auth_provider.dart`, `services/auth_service.dart`, `services/auth_token_store.dart`, `models/user_model.dart`.
- Corrida: `screens/client/client_home.dart`, `screens/client/ride_status.dart`, `screens/provider/provider_home.dart`, `services/ride_safety_service.dart`, `widgets/ride_safety_actions.dart`.
- Cliente/comércio: `screens/client/client_store_ordering_screen.dart`, `client_food_ordering_screen.dart`, `client_food_social_feed_screen.dart`, `pharmacy_screen.dart`, `store_orders_screen.dart`, `widgets/storefront_pages.dart`, `services/store_service.dart`, `services/store_cart.dart`, `models/store.dart`.
- Agenda/serviços: `screens/client/beauty_booking.dart`, `beauty_service_detail.dart`, `beauty_screen.dart`, `client_service_professionals_screen.dart`, `widgets/store_service_request_page.dart`, `services/provider_api.dart`.
- Loja/garçom/farmácia: `screens/provider/provider_store_dashboard_screen.dart`, `provider_store_dining_screen.dart`, `screens/client/client_waiter_tables_screen.dart`, `widgets/pharmacy_prescription_page.dart`, `pharmacy_prescription_review_page.dart`.
- Entrega: `screens/delivery_driver/delivery_driver_home_screen.dart`, `delivery_driver_profile_screen.dart`.
- Conversa/notificação: `modules/conversation/conversation_data_source.dart`, `screens/shared/conversation_screen.dart`, `widgets/store_order_chat_screen.dart`, `services/push_notification_route.dart`, `services/ws_service.dart`.
- UI compartilhada: `theme/app_appearance.dart`, `widgets/app_ui/`.

### Cloudflare Worker

- Dispatcher e autenticação: `backend/src/worker.ts`.
- Loja/catálogo/pedido/cancelamento: `backend/src/storefrontWorker.ts`, `storeManagementWorker.ts`, `universalCatalogWorker.ts`.
- Agenda: `backend/src/storeAppointmentsWorker.ts`.
- Mesa/garçom: `backend/src/storeDiningWorker.ts`.
- Serviços/orçamentos: `backend/src/storeServiceRequestWorker.ts`, `serviceMarketplaceWorker.ts`.
- Receita: `serviceMarketplaceWorker.ts`, migration `1113_pharmacy_prescription_intake.sql`.
- Chat de corrida: `backend/src/rideChatWorker.ts`; chat de pedido em `backend/src/storeManagementWorker.ts` (delegado por `handleStoreManagementRequest`, invocado no fluxo storefront), com a UI em `app_flutter/lib/widgets/store_order_chat_screen.dart` e contrato em `app_flutter/lib/modules/conversation/conversation_data_source.dart`.
- Pagamentos: `backend/src/lib/paymentProcessor.ts`, `pointPaymentLedger.ts`, `storeMercadoPagoWorker.ts`, `storeMercadoPagoPointWorker.ts`, `paymentIntegrationWorker.ts`, `paymentWalletWorker.ts`.
- Despacho/segurança: `driverDispatchWorker.ts`, `lib/liveLocation.ts`, `lib/ride_safety.ts`.
- Esquemas: `backend/cloudflare_migrations/`; conferir junto com D1 real, não inferir apenas pelo Prisma.

### 9.1 Rastreabilidade do plano ao código observado

Os caminhos e contratos abaixo foram conferidos no código. “Gap” significa que a jornada-alvo ainda precisa ser comprovada ou implementada; não significa que todo o domínio esteja ausente.

| Plano | Flutter: tela/rota → serviço | Cloudflare: rota → handler | D1/R2 / migration | Testes encontrados / gap verificável |
|---|---|---|---|---|
| Identidade e papéis (Fase 1) | `app_flutter/lib/main.dart` (redirect por role); `providers/auth_provider.dart`; `services/auth_service.dart`; `models/user_model.dart` | `backend/src/worker.ts`: `currentUser()` verifica assinatura/sessão e lê `User.role`; `GET /auth/me`; handlers consultam memberships | `User`, `StoreAdmin` (`1017`), `StoreStaff` (`1114`), `StoreDeliveryCourier` (`1030`) | `backend/src/worker.test.ts` e testes de auth/roles. Prisma `UserRole` não basta como contrato do Worker; inventariar o role D1 real e autorização por membership |
| Loja, busca e catálogo (Fases 4–5) | `/client/explore`, `/client/food`, storefront `/:slug`; `services/store_service.dart` (`/stores/search`, `/stores/:slug/catalog`, `/stores/:slug/availability`); telas de descoberta e `models/store.dart` | `worker.ts` → `handleStorefrontRequest`; leitura pública do catálogo; `storeManagementWorker.ts` para gravações/gestão; `universalCatalogWorker.ts` para catálogo universal | `1019_store_catalog.sql`, `1025_store_inventory_and_delivery.sql`, `1078_store_product_options.sql`, `1097`–`1107` | `storefrontWorker.test.ts`, `storeManagementWorker.test.ts`, `store_service_test.dart`, `client_store_discovery_test.dart`. Gap: atributos e regras de estoque por categoria e fonte canônica entre os dois catálogos |
| Pedido, carrinho e QR de mesa (Fases 5/7) | `/client/dining-scan`, `/client/waiter/:storeId`, `/client/store-orders`; `services/store_service.dart` (`/client/dining-tables/:publicId`, `/stores/:slug/orders`, `/client/store-orders`); `widgets/storefront_pages.dart` | Rotas públicas limitadas em `worker.ts`; `storefrontWorker.ts` → `handleStoreDiningClientRequest` e `createOrder`; sessão/equipe em `storeDiningWorker.ts` | `StoreDiningTable`, `StoreDiningSession`, `StoreStaff` (`1114`); guest token/associação do pedido (`1115`); pedidos e itens | `storeDiningWorker.test.ts`, `storefrontWorker.test.ts`, `diningGuestOrderToken.test.ts`, `worker.test.ts`, `store_service_test.dart`, `storefront_pages_test.dart`. Gap: confirmar estado operacional e recuperação do token visitante sem afrouxar a regra QR/sessão |
| Chat de pedido (Fase 3) | Rota `/store-order-chat/:id/:channel`; `widgets/store_order_chat_screen.dart`; `modules/conversation/conversation_data_source.dart`; `StoreService` chama `/store-orders/:id/chat/{store|courier}/messages` | `storeManagementWorker.ts` → `handleStoreOrderChatRoute`; alcançado por `handleStoreManagementRequest`, delegado por `storefrontWorker.ts` | `StoreOrderChatMessage` (`1053_store_order_chat.sql`) | `storeManagementWorker.test.ts`, `store_order_chat_screen_test.dart`. Canais/participantes já são verificados e escrita bloqueada em `COMPLETED/CANCELLED`; falta retenção/exclusão automática por 30 dias |
| Receita/farmácia (Fase 6) | `screens/client/pharmacy_screen.dart`, `widgets/pharmacy_prescription_page.dart`, `widgets/pharmacy_prescription_review_page.dart`; métodos `submit/get/reviewPharmacyPrescription` em `services/store_service.dart` | `serviceMarketplaceWorker.ts`: `POST/GET /service-marketplace/pharmacy-prescriptions`, `/service-marketplace/provider/stores/:storeId/pharmacy-prescriptions/:id/{file|review}` | `PharmacyPrescriptionRequest` e objeto privado R2 (`1113_pharmacy_prescription_intake.sql`) | `serviceMarketplaceWorker.test.ts`, `pharmacy_service_test.dart`, `pharmacy_bloc_test.dart`. Atual: review grava `REVIEWED` e exclui o arquivo R2; em falha de exclusão retorna 503. Precisa virar decisão explícita com revisor autorizado e guarda comprovada em preparo/dispensação |
| Agendamento/beleza (Fase 8) | `/client/beauty`, `/client/beauty/booking`; métodos de agendamento em `services/store_service.dart` | `storefrontWorker.ts` delega para `storeAppointmentsWorker.ts`: `POST /stores/:slug/appointments`, `GET /client/store-appointments`, `PATCH /client/store-appointments/:id`, `/provider/stores/:storeId/appointments` | `StoreService`, `StoreProfessional`, `StoreAvailabilitySlot`, `StoreAppointment` (`1019`, `1036`) | `storeAppointmentsWorker.test.ts`; localizar/criar testes focados de booking Flutter. Atual: criar, confirmar/rejeitar, cancelar e gerir disponibilidade; handler verificado não tem rota explícita de remarcação |
| Orçamento/solicitação de serviço (Fases 2–3) | `screens/client/client_service_professionals_screen.dart`, `widgets/store_service_request_page.dart`; métodos em `services/store_service.dart` | `storefrontWorker.ts` delega para `storeServiceRequestWorker.ts` (`/client/store-service-requests`, offers/messages e provider requests); `serviceMarketplaceWorker.ts` serve solicitações gerais e profissionais | `StoreServiceRequest`, mensagens e mídias (`1069`, `1070`, `1089`); `ServiceRequest` e anexos (`1084`, `1088`) | `storeServiceRequestWorker.test.ts`, `serviceMarketplaceWorker.test.ts`, `store_service_request_page_test.dart`. Já há mensagens vinculadas à solicitação; alinhar encerramento/retention com regra comum |
| Entrega de pedidos (Fase 9) | `/delivery-driver/home`, `/delivery-driver/profile`; `services/store_service.dart` chama `/delivery-driver/invitations`, `/deliveries`, `/location`, `/provider/stores/:id/orders/:order/dispatch` e endpoints de PIN; telas de courier/loja | `storeManagementWorker.ts` → `handleDeliveryDriverRoute`; provider/owner endpoints no mesmo handler; tracking do cliente em `storefrontWorker.ts` | Courier, assignment e localização (`1030_store_owned_delivery.sql`); elegibilidade (`1032_delivery_courier_profile_verification.sql`) | `storeManagementWorker.test.ts`, `store_delivery_pricing.test.ts`, `delivery_driver_home_screen_test.dart`, `store_tracking_location_test.dart`. `driverDispatchWorker.ts` é para corridas e não substitui esse fluxo |
| Corridas, chat, SOS e link público (Fase 10) | `/client/trusted-contacts`, `/provider/trusted-contacts`; `widgets/ride_safety_actions.dart`; `services/ride_safety_service.dart`; `/ride-share/:token` | `worker.ts`: share-link/SOS e `/public/track/:token`; chat via `rideChatWorker.ts` em `/services/:id/chat/...`; localização via `lib/liveLocation.ts` | `TrustedContact` (`1001`), `RideShareAccess` (`1004`), amostras (`1016`), mensagens de corrida | `worker.test.ts`, `rideChatWorker.test.ts`, `ride_safety_service_test.dart`. Gap: prazo no registro é ano 9999; rota pública corta quando detecta corrida terminal; testar expiração, política por status e SMS parcial |
| Pagamentos (Fase 11) | `services/store_service.dart`, `mercado_pago_card_service.dart`, fluxos Pix/Point nas telas de loja, corrida e provedor | `worker.ts` despacha webhooks/handlers; `storeMercadoPagoWorker.ts`, `storeMercadoPagoPointWorker.ts`, `paymentIntegrationWorker.ts`, `paymentWalletWorker.ts`, `lib/paymentProcessor.ts`, `lib/pointPaymentLedger.ts` | Migrations `1029`, `1042`–`1047`, `1061`–`1062`, ledgers específicos | `storeMercadoPagoWorker.test.ts`, `storeMercadoPagoPointWorker.test.ts`, testes do payment integration quando aplicável, `store_service_test.dart`. Gap: provar reconciliação e políticas completas por vertical/tender |
| Onboarding e painel comercial (Fase 4) | `widgets/merchant_onboarding_sheet.dart`, `screens/provider/provider_store_dashboard_screen.dart`, telas de dining/serviços; `StoreService` | `storeOnboardingWorker.ts`, `storeManagementWorker.ts`, `storeMerchantInsightsWorker.ts`, `adminWorker.ts` | Taxonomia/capacidades e memberships distribuídas em migrations de onboarding/loja | `storeOnboardingWorker.test.ts`, `storeManagementWorker.test.ts`, `storeMerchantInsightsWorker.test.ts`, `provider_store_dashboard_screen_test.dart`. Gap: mapear autorização por capability sem confundir aprovação de claim com papel de staff |

#### Observações para corrigir o plano durante execução

1. **Entrega e despacho de corrida são subsistemas distintos.** Pedido da loja usa `StoreDeliveryAssignment` e `storeManagementWorker.ts`; `driverDispatchWorker.ts` trata despacho de corrida. A lista da Fase 9 foi corrigida.
2. **O chat de pedido é resolvido por `storeManagementWorker.ts`.** O storefront delega operações de gestão a esse handler; ali estão regex, participantes, canais e leitura/escrita.
3. **Revisão farmacêutica atual não equivale a aprovação.** `reviewPharmacyPrescription` não recebe decisão APPROVE/REJECT: grava `REVIEWED`, nota e data, depois tenta excluir o arquivo. É mudança de contrato/schema/backend/UI, não apenas de rótulo.
4. **Agenda tem integração existente Flutter → storefront → handler dedicado.** Cliente pode pedir e cancelar; gerente pode confirmar/rejeitar. Não foi encontrada operação explícita de remarcação no handler verificado.
5. **Retenção do chat por 30 dias é requisito, não comportamento atual comprovado.** `StoreOrderChatMessage` tem timestamp e índice de consulta; handler busca até 100 mensagens, sem rotina de expiração por idade observada.
6. **Rotas de UI não são a fronteira de segurança.** Redirect em `main.dart` e `AuthProvider` facilitam navegação; a autorização real também depende de `currentUser`, membership e verificações em cada Worker.

Este mapa não declara concluída a auditoria de todas as linhas nem de todas as rotas. A Fase 0 ainda deve catalogar métodos/endpoints restantes e confirmar cada teste existente.

---

## 10. Critérios globais de pronto

Uma funcionalidade só passa para produção quando:

1. Tem uma jornada completa para cada papel envolvido e estados vazios, carregando, sucesso, falha, retry e interrupção.
2. A API valida autorização, entrada, estado, propriedade, preço e idempotência; testes tentam explicitamente o caminho não autorizado.
3. O banco preserva integridade, histórico e concorrência; migration tem backup/rollback e não apaga dados irreversivelmente sem plano aprovado.
4. Pagamento, agenda, estoque e entrega refletem confirmação do servidor/provedor — não a intenção do app.
5. Chat, anexos, mapas, SOS e dados de saúde revelam somente o necessário e encerram no estado/prazo definidos.
6. Alertas/logs tornam falhas visíveis sem registrar credenciais, tokens, CVV, conteúdo de receita ou dados excessivos.
7. Testes focados passam; backend lint/typecheck/build e validações Flutter pertinentes passam. Falhas preexistentes são registradas separadamente.
8. Mudança backend passa pelo procedimento de produção em `AGENTS.md`; alterações mobile não geram Flutter Web nem Pages.
9. APK final é criado apenas depois das validações finais pedidas e testado em instalação Android.
10. A apresentação usa o produto real, dados obtidos com consentimento e transações autorizadas, sem modo demo e sem expor dados privados de usuários.

## 11. Decisões de produto que devem ser fechadas na fase correspondente

Não impedem este plano, mas bloqueiam as fases específicas até validação:

- Agenda: janela de cancelamento, remarcações permitidas, sinal, política de atraso/falta e reembolso.
- Farmácia: classificação regulatória por produto, quais usuários podem aprovar e exigências de retenção/exclusão da receita.
- Chat: exceções legais ao limite de 30 dias, bloqueio de mensagens, denúncias e retenção em disputa.
- Lançamento: cidades/lojas/profissionais/motoristas reais e critérios de aprovação operacional.
- Pagamento por vertical: recebedor legal, split, taxas, Point, cash habilitado e procedimento de chargeback/reembolso.
- Operação: suporte, horário, atendimento de urgência, escalonamento de pedidos e níveis de serviço.

Decisões serão registradas em revisão deste documento, com impacto, responsável e evidência; padrões legais/regulatórios exigem validação profissional antes de ativar produção.

