# Mão de obra — especificação de produto e implementação

Status: especificação aprovada para a próxima entrega  
Data: 02/12/2026

## Decisões confirmadas

- O cadastro do profissional é imediato.
- O perfil fica visível com o selo **Pendente de verificação** até a análise.
- O cliente pode contratar diretamente ou publicar uma solicitação e receber
  propostas.
- Cliente e profissional podem enviar texto, fotos, vídeos e áudios durante a
  solicitação, proposta e execução.
- A distância deve ser calculada com a localização enviada ao servidor, nunca
  apenas ordenada pelo cliente.
- O fluxo usa o mesmo padrão visual de farmácia, comida e lojas, mantendo a
  identidade existente: azul primário, vermelho de ação, superfícies brancas,
  cantos consistentes, estados estáticos e navegação inferior fixa.

## Objetivo

Adicionar em **Explorar > Mão de obra** uma rede de profissionais locais. O
cliente descobre profissionais por distância, abre um perfil confiável, vê
serviços e portfólio, envia uma necessidade com anexos e escolhe entre aceitar
uma proposta ou contratar diretamente.

O profissional pode criar o perfil e começar a receber oportunidades, mas o
selo pendente deve aparecer em todas as superfícies públicas. Avaliações e
relações de cliente só podem ser geradas por trabalhos vinculados a uma
solicitação concluída.

## Fluxo do cliente

1. Em **Explorar**, tocar em **Mão de obra**.
2. Exibir busca por serviço/profissão, chips de categoria, localização e
   distância. A lista é ordenada por distância; depois por disponibilidade,
   avaliação e atividade.
3. Abrir o cartão do profissional para ver foto, nome, profissão, distância,
   selo (`Pendente`, `Verificado` ou `Revisão necessária`), serviços, preço
   inicial, disponibilidade, portfólio e avaliações elegíveis.
4. Escolher **Contratar diretamente** ou **Pedir propostas**.
5. Informar serviço, descrição, endereço, urgência/data, orçamento opcional e
   anexos. O botão **Adicionar mídia** permite foto, vídeo ou áudio com prévia,
   remoção e indicação de tamanho/duração.
6. Enviar. O destinatário vê a descrição e a mídia antes de aceitar, recusar
   ou responder com preço, prazo e observação.
7. O cliente compara propostas, abre seus anexos, aceita uma, recusa as demais
   e acompanha a execução no pedido.

## Fluxo do profissional

- Cadastro curto: identidade básica, profissão, área de atendimento, serviços,
  preço inicial, disponibilidade e portfólio.
- O perfil é publicado imediatamente, sempre com o selo pendente.
- Na caixa de oportunidades, o profissional pode aceitar a contratação direta,
  recusar com motivo ou enviar uma proposta com valor, materiais, prazo e mídia.
- Depois do aceite, o chat fica vinculado ao pedido. Fotos, vídeos e áudios de
  antes/durante/depois ficam na linha do tempo do serviço.
- A conclusão libera avaliação e cria a relação verificável entre cliente e
  profissional; não é permitido declarar uma relação apenas por seguir o
  perfil.

## Estados do pedido

`OPEN` → `QUOTED` → `PROVIDER_SELECTED` → `SCHEDULED` → `IN_PROGRESS` →
`COMPLETED`

Ramos possíveis: `CANCELLED`, `DISPUTED` e `WARRANTY`. Uma proposta pode estar
`PENDING`, `ACCEPTED`, `DECLINED`, `EXPIRED` ou `WITHDRAWN`. Aceite e recusa
devem ser idempotentes e protegidos contra dois aceites concorrentes.

## Mídia e segurança

- Aceitar somente `image/*`, `video/*` e `audio/*`, com limite de bytes,
  duração e quantidade por solicitação.
- Validar tipo real do arquivo no Worker; não confiar apenas na extensão ou no
  `Content-Type` enviado pelo app.
- Armazenar no R2 com chave privada e URLs assinadas de curta duração. Somente
  cliente, profissional selecionado e operações autorizadas podem visualizar.
- Gerar miniatura para imagens/vídeos e uma forma simples de reprodução para
  áudio. Falha de processamento não pode bloquear texto ou a solicitação.
- Registrar autor, pedido, tipo, tamanho, checksum, criação e exclusão. Não
  expor endereço, telefone ou metadados EXIF desnecessários.

## Reuso do backend existente

Já existem `ServiceProfession`, `ServiceOffering`, `ProviderService`,
`ServiceRequest`, `ServiceQuote`, `ProviderOnboarding`, `ChatMessage` e os
fluxos de propostas/garantia. A primeira implementação deve estender esse
marketplace, sem criar um segundo sistema de pedidos.

Rotas existentes a preservar:

- `GET /client/service-professions`
- `GET /client/service-offerings`
- `POST /api/v1/service-marketplace/requests`
- `GET /api/v1/service-marketplace/requests/:id/quotes`
- `POST /api/v1/service-marketplace/requests/:id/accept-quote`
- `GET|POST /api/v1/service-marketplace/requests/:id/chat`
- rotas de serviços, onboarding e propostas do profissional.

Extensões necessárias:

- descoberta de profissionais por profissão, latitude/longitude, raio,
  disponibilidade e paginação;
- perfil público com portfólio, selo, serviços e relações verificadas;
- anexo de mídia por solicitação/proposta/chat usando upload seguro e URL
  assinada;
- ação de contratação direta sem impedir o modo de propostas;
- publicação de portfólio e avaliações somente com autorização e vínculo
  comprovável.

## Modelo de dados mínimo

Reutilizar tabelas já existentes quando o campo cobrir o caso. Caso contrário,
adicionar migração D1 incremental para:

- `ProfessionalProfile`: bio, localização aproximada, raio, disponibilidade e
  `verificationStatus` (`PENDING`, `VERIFIED`, `REQUIRES_ACTION`);
- `ProfessionalPortfolioPost`: autor, título, descrição, mídia e status;
- `ServiceRequestMedia`: pedido, autor, tipo, chave R2, checksum e metadados;
- `ServiceQuoteMedia`: proposta, autor e mídia;
- `ProfessionalClientRelation`: pedido concluído, cliente, profissional,
  avaliação e datas.

Não salvar arquivos binários no D1. Não liberar selo verificado pela simples
criação de conta.

## Padrão de layout novo

Tela: `client_service_marketplace`.

Componentes permitidos no SDUI:

`screen_shell`, `search_field`, `category_chips`, `location_summary`,
`professional_list`, `professional_card`, `verification_badge`,
`portfolio_carousel`, `service_offer_card`, `media_picker`, `media_preview`,
`request_form`, `proposal_card`, `status_timeline`, `app_status_view` e
`primary_action`.

Ações permitidas:

`service.profession.search`, `service.professional.open`,
`service.request.create`, `service.request.attach`, `service.offer.accept`,
`service.offer.reject`, `service.portfolio.publish`, `service.chat.send` e
`navigation.back`.

Toda tela deve ter loading estático, vazio, erro com retry e estado offline.
O app mantém a última configuração compatível em cache e nunca executa um
componente ou ação fora da allowlist recebida do Worker.

## Entrega incremental

### P1 — descoberta e perfil

- Entrada em Explorar.
- Lista paginada ordenada por distância.
- Perfil público, selo pendente e portfólio.
- Cadastro imediato do profissional.

### P2 — contratação e propostas

- Formulário com contratação direta e pedido aberto.
- Fluxo de propostas, aceite, recusa e estados idempotentes.
- Notificações e atualização do pedido.

### P3 — mídia e confiança

- Upload seguro de foto, vídeo e áudio em pedido/proposta/chat.
- Relações verificadas, avaliações, moderação e garantia.
- Testes de autorização, limites de mídia, concorrência e offline.

## Critérios de aceite

- Um cliente encontra profissionais próximos e abre seus perfis sem quebrar a
  navegação existente.
- Um profissional novo aparece com selo pendente, sem ser apresentado como
  verificado.
- Os dois modos de contratação funcionam e convergem para o mesmo
  `ServiceRequest`.
- A mídia é pré-visualizada antes do envio e exibida ao destinatário antes da
  decisão.
- Usuário não participante não acessa mídia, chat ou endereço completo.
- Flutter Web staging, testes direcionados, `flutter analyze`, lint, typecheck
  e build do Worker passam antes de qualquer publicação.
