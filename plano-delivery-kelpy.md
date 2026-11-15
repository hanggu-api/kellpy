# Plano: delivery de lojas no Kelpy

## Objetivo

Concluir a compra pelo cliente e evoluir o mesmo app Kelpy para operação de
pedidos por lojas e entregadores, usando Cloudflare no backend e Mercado Pago
para pagamentos online de pedidos.

## Decisões confirmadas

- Um único app, com experiências e permissões diferentes para cliente,
  comerciante e entregador.
- Nesta etapa, a entrega é própria da operação da loja: sem integração com
  plataformas ou transportadoras externas.
- O app calcula o preço da entrega. A loja paga o entregador diretamente; o
  app registra e acompanha a entrega, mas não repassa o pagamento do frete.
- O entregador faz cadastro próprio e só recebe pedidos de estabelecimentos
  aos quais o dono enviou convite e que o entregador aceitou.
- O acerto do entregador é em dinheiro ou Pix diretamente pela loja, registrado
  fora do app do entregador pelo valor integral calculado pela rota; a loja
  cobre a parte que decidiu absorver da taxa cobrada do cliente. No app do
  entregador aparece somente o status informativo do acerto, sem valores,
  métodos ou ações de pagamento.
- O entregador pode liberar um pedido aceito antes da retirada; a loja pode
  cancelar ou solicitar nova oferta antes da retirada. Problemas depois da
  retirada são resolvidos manualmente pela loja. Aviso de proximidade em 500 m.
- A loja recebe o pedido, aceita e prepara. O entregador aceita a solicitação,
  retira o pedido e confirma a entrega. Se não houver entregador, a loja fica
  responsável por resolver a entrega e informar o cliente.
- A área do entregador reutiliza os mesmos componentes visuais e a navegação do
  app do motorista, preservando os fluxos próprios de entregas. Não inclui
  ganhos, cobrança nem ações de pagamento.
- Pagamento do pedido: Pix pelo Mercado Pago ou, para entrega própria da loja,
  pagamento no recebimento com dinheiro ou maquininha. Pedidos sem entrega
  própria ficam restritos ao Pix no app.
- Cliente e comerciante serão cadastros separados, com e-mails diferentes.
  Permissões devem ser verificadas por perfil no backend, nunca inferidas
  apenas pelo endereço de e-mail.
- Reaproveitar Cloudflare Workers/D1 e o fluxo Mercado Pago Marketplace já
  definido para liquidação do pedido com a loja. O pagamento do entregador é
  separado dessa liquidação.
- A loja define no painel se destaca uma taxa de entrega ou absorve a entrega
  até um limite de distância. O cliente paga somente os quilômetros excedentes,
  calculados pela rota viária, com preço/km e teto definidos pela plataforma.

## Etapas

1. [x] **Mapear a base existente** — inventariar catálogo, sacola, checkout,
   pedidos, pagamentos, autenticação e área da loja; separar o que já funciona
   do que está incompleto.
2. [x] **Definir o ciclo do pedido** — documentar estados de pedido, pagamento e
   entrega; persistir no D1 uma cópia imutável dos itens, quantidades, preços,
   endereço, taxas e modalidade selecionada no fechamento.
3. [x] **Finalizar a compra do cliente** — validar endereço e disponibilidade,
   calcular e apresentar entrega e total, oferecer apenas pagamentos
   compatíveis com a modalidade e mostrar confirmação/estado do pedido.
4. [~] **Finalizar a operação da loja** — perfil comerciante, painel, convites,
   despacho, cancelamento e acerto direto implementados; falta validar o ciclo
   integrado e concluir o acesso administrativo/operacional de ponta a ponta.
5. [~] **Adicionar o fluxo do entregador** — cadastro, convites, ofertas, aceite
   atômico, navegação externa, PINs, localização em primeiro plano e registro
   do acerto implementados; falta validar notificações, localização em segundo
   plano e acompanhamento completo no mapa.
6. [ ] **Validar ponta a ponta e publicar** — testar pagamentos, concorrência de
   estoque, cancelamentos, falhas de rede, notificações, PINs, ausência de
   entregador e atualização do pedido; validar, aplicar migrations D1 e
   publicar o Worker e os builds do app.

## Auditoria inicial

- O catálogo, a sacola e a criação de pedido no Cloudflare D1 existem. A API
  calcula o subtotal com preços do servidor e protege a criação por perfil de
  cliente e chave de idempotência.
- A política de taxa e orçamento de entrega agora está implementada no Worker:
  taxa fixa ou distância absorvida pela loja até o limite configurado, cobrando
  apenas a distância excedente e respeitando o teto administrativo. O orçamento
  é validado no servidor, vinculado a cliente/loja/endereço e usado uma única
  vez; distância, duração, modalidade e valor são copiados para o pedido.
- O checkout já mostra o valor calculado e não permite confirmar uma entrega
  sem orçamento. Pix só aparece para lojas com Mercado Pago conectado; as
  opções de dinheiro/cartão variam conforme entrega ou retirada.
- O pedido preserva itens/preços, modalidade, endereço e cotação de entrega.
  Estados operacionais: `PENDING`, `ACCEPTED`, `PREPARING`,
  `READY_FOR_PICKUP`, `OUT_FOR_DELIVERY`, `COMPLETED` e `CANCELLED`.
  Estados financeiros: `UNPAID`, `PENDING`, `PAID`, `FAILED`, `REFUNDED` e
  `DISPUTED`.
- A operação da loja lista pedidos, restringe transições e notifica o cliente.
  Convites e entregas próprias agora têm estados no D1 e endpoints protegidos
  por perfil; o aceite concorrente permite somente um entregador.
- A API administrativa de preço/km e teto já existe, mas ainda não há interface
  administrativa para configurá-los. A migration 1028 foi validada localmente,
  mas não aplicada em produção.

## Progresso desta execução

- Corrigida a leitura do orçamento no pedido: a consulta D1 não chamava `.first()`,
  o que permitia seguir sem um orçamento válido. Os testes agora cobrem orçamento
  válido e ausente/expirado.
- Migration 1029 adiciona estados financeiros, vínculo OAuth Mercado Pago por
  loja e registros de pagamentos Pix. Os tokens do lojista são armazenados
  criptografados no D1.
- A loja recebe notificação ao chegar pedido e o cliente recebe notificações
  quando o estado operacional muda; o painel confirma dinheiro/cartão somente
  após concluir o pedido, e a confirmação do cliente consulta os estados do
  pedido e do pagamento.
- Validação local: testes focados do storefront/Pix, typecheck/build/lint do
  backend, testes Flutter focados e execução da migration 1029 em SQLite
  passaram. O lint mantém 17 avisos preexistentes e nenhum erro.
- Nenhuma migration foi aplicada ao D1 de produção nem Worker/app publicados.
  O Worker ainda não tem os secrets OAuth do Mercado Pago necessários para
  conectar contas reais; o reembolso Pix também permanece pendente.

## Progresso da fase de entrega própria

- Migration 1030 persiste perfis de entregador, convites aceitos, ofertas,
  atribuição, localização, PINs derivados por HMAC, coordenadas do destino e
  acerto em dinheiro/Pix.
- Cadastro separado de comerciante e entregador; ambos usam papéis distintos
  no Worker e no app. O comerciante abre o painel da loja; o entregador controla
  disponibilidade, recebe ofertas apenas de lojas vinculadas e navega pelo app
  de mapas instalado.
- A loja pode convidar por e-mail, despachar pedidos prontos, cancelar antes da
  retirada e redespachar. O entregador aceita/libera antes da retirada e
  confirma retirada/entrega com PIN. O cliente consulta seu PIN após a saída
  para entrega; o servidor não guarda PIN em texto puro.
- O entregador registra localização enquanto mantém a tela de entrega aberta;
  o Worker notifica o cliente uma vez ao entrar no raio de 500 m. A loja
  confirma no painel o acerto direto do frete após a entrega.
- Há dois PINs por entrega: a loja fornece o primeiro para confirmar a retirada
  pelo entregador; o cliente fornece o segundo ao entregador para confirmar a
  entrega. Ambos são derivados por HMAC com chave do Worker, armazenados apenas
  como hashes e limitados a cinco tentativas válidas por etapa/entrega.
- A navegação flutuante, o cabeçalho com avatar e os cartões de superfície agora
  usam componentes compartilhados com a área do motorista. A home do entregador
  mantém abas próprias para Radar, Lojas e Entregas; o perfil, as ofertas e os
  PINs seguem os endpoints e as regras do papel de entregador, sem telas de
  cobrança.
- A migration 1030 foi aplicada em SQLite temporário junto às migrations 1028
  e 1029. Os testes backend passaram (596 da suíte principal e 109 do Worker),
  assim como typecheck, build e lint (zero erros; 17 avisos preexistentes).
- A suíte Flutter passou (391 testes) e o APK debug compilou. A análise estática
  não encontrou erros de código; reportou um aviso preexistente de API
  depreciada e avisos do servidor por limite de arquivos abertos do ambiente.
- Dependências operacionais ainda necessárias: atribuir cada comerciante à
  loja existente via administração da plataforma e configurar preço/km e teto
  no endpoint administrativo. Não há painel de cadastro de lojas nem rastreio
  em segundo plano; sem configuração de preço/km o despacho é bloqueado.

## Critérios de conclusão

- O cliente vê preço e modalidade de entrega antes de confirmar e recebe
  estados reais do pedido.
- O pedido só é marcado como pago após confirmação verificável do Mercado
  Pago no backend; pagamentos no recebimento têm estado separado e confirmação
  operacional.
- A loja consegue processar o pedido e acompanhar a entrega sem sair do app.
- O entregador só acessa ações autorizadas ao seu perfil e a coleta/entrega
  fica registrada sem armazenar os PINs em texto puro ou nos logs.
- Frete, pedido e pagamento da compra são valores/estados separados, sem
  repasse automático do frete ao entregador pelo Mercado Pago.

## Definir antes da etapa de entregadores

- Interface administrativa para configurar preço/km e teto; sem valores
  definidos ainda, essa modalidade deve permanecer indisponível até configuração.
- Como notificar a loja quando nenhum entregador vinculado aceitar a oferta.
- Regras para aceite simultâneo, cancelamento após aceite, devolução e
  indisponibilidade de entregador.
