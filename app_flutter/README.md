# Killpy

Aplicativo Flutter de mobilidade local para passageiros e prestadores.

## Configuração do mapa

Para compilações Android, informe o token público do Mapbox (`pk.*`) por
`-P MAPBOX_PUBLIC_TOKEN=...`, pela variável de ambiente `MAPBOX_PUBLIC_TOKEN`
ou pelo arquivo local `.env`. O Gradle usa o `.env` somente como fallback local
e nunca inclui o token secreto no repositório.

## Cloudflare e layouts remotos

O app usa os layouts publicados no Cloudflare Worker com dados do D1. Sem URLs
informadas explicitamente, builds debug e release usam produção. Para executar
em staging:

```sh
flutter run \
  --dart-define=API_BASE_URL=https://uber-backend-staging.carrobomebarato.workers.dev/api/v1 \
  --dart-define=WS_BASE_URL=wss://uber-backend-staging.carrobomebarato.workers.dev/ws \
  --dart-define=EDGE_API_BASE_URL=https://uber-backend-staging.carrobomebarato.workers.dev/api/v1
```

`bash tools/build_flutter_web.sh staging` cria um build separado em
`build/web-staging`. O build de produção usa `build/web` e verifica a presença
dos manifests Flutter e do asset do splash antes de considerar a saída válida.

O Flutter valida o schema do layout e mantém o último documento compatível em
cache. A árvore JSON só posiciona componentes registrados; conteúdo e operações
sensíveis continuam nativos no app.

## Localização ao vivo

Corridas e entregas usam o contrato compartilhado `LiveLocationSession` no app
e `liveLocation.ts` no Worker. Cada amostra contém coordenadas, precisão,
horário de captura, identificador do fluxo e sequência. No Android, o
`FastLocationSyncService` coleta e publica a localização do motorista
diretamente em `POST /providers/location`, sem um publicador duplicado no
Flutter. O Worker identifica o motorista pela autenticação, associa uma corrida
ativa e encaminha a posição ao `RideRoom`; a cadência nativa é de 10 segundos
sem corrida e 1 segundo durante a corrida, ajustada pela resposta do servidor.
Após `ARRIVED`, o Worker preserva a posição congelada e recomenda 30 segundos.
O serviço para quando o motorista fica offline. O ACK do endpoint confirma se
a posição foi aceita e persistida. No iOS e nos demais fluxos ao vivo, o app
usa WebSocket autenticado. O `RideRoom` valida e ordena as amostras, distribui
`location:update`, envia `location:snapshot` ao conectar e mantém apenas a
posição mais recente por participante. O histórico das corridas é persistido
separadamente no D1 com amostragem mínima de cinco segundos. Na reconexão, o app
mantém somente a amostra mais recente ainda válida. A disponibilidade do
motorista e do entregador fora do rastreamento ativo continua usando HTTP. Em
pedidos de entrega, somente o entregador transmite GPS; o cliente compartilha
apenas o endereço fixo de destino. Consultas REST de estado da corrida
continuam independentes do canal de localização.

Na tela de mapa do motorista Android, o painel de sincronização permanece
visível e mostra o JSON enviado pelo GPS, a resposta HTTP recebida do Worker e
se a localização foi aceita e persistida. A resposta inclui `receivedLocation`
com coordenadas e horários de captura e recebimento. As coordenadas exibidas
são dados precisos de localização e ficam visíveis enquanto essa tela estiver
aberta.

Antes de confirmar a chegada, o motorista espera a confirmação de persistência
da posição atual — pelo serviço nativo/HTTP no Android ou pelo WebSocket nos
demais fluxos —; sem essa confirmação, a chegada não avança. O backend mantém o
congelamento da posição após `ARRIVED`. O passageiro usa o snapshot salvo e
recebe novas posições por WebSocket, sem buscar coordenadas por polling HTTP.

## Resposta por voz às ofertas do motorista

Ao abrir uma notificação de nova corrida ou entrega, o app abre a oferta e lê
em português do Brasil o valor, as distâncias disponíveis e o endereço de
embarque/retirada. Após a leitura, o reconhecimento de fala ouve por até 10
segundos os comandos **“aceitar”** e **“recusar”**; os botões existentes
continuam disponíveis como alternativa. O reconhecimento só fica ativo com a
oferta aberta. No Android, o app tenta usar o motor Google TTS quando instalado
e seleciona uma voz feminina pt-BR quando disponível; no iOS, usa as vozes do
sistema. Se essa voz não estiver instalada, usa a voz padrão do aparelho. A
disponibilidade do reconhecimento e das vozes varia por aparelho e pelas
permissões de microfone e fala.

## Imagens remotas no Cloudflare R2

Os arquivos de `assets/` são publicados no bucket privado `uber-assets` e
indexados pela tabela D1 `AppAsset`. A função Pages
`functions/app-assets/[[path]].ts` serve somente formatos de imagem registrados
no D1. Não torne o bucket público.

Ao sincronizar `assets/`, PNG/JPEG/JPG são convertidos para WebP antes do envio;
WebP, SVG, GIF e AVIF mantêm o formato. O D1 indexa a chave local, o tipo servido
e o objeto no R2. `RemoteAssetImage` e `RemoteSvgImage` carregam pelo Worker e
mantêm o arquivo local como fallback. O splash e os ícones do launcher
permanecem locais para abrir sem rede e atender aos requisitos do sistema
operacional. Arquivos extraídos de páginas externas não são sincronizados.

Administradores podem substituir ou remover imagens na página **Imagens do app**
do painel. Imagens de lojas, produtos e categorias do comerciante continuam nos
fluxos próprios de mídia da loja, vinculados ao responsável.

Para conferir a coleção antes do envio, execute na raiz do repositório:

```bash
node tools/migrate_app_assets.mjs --env production --dry-run
```

O envio real sobrescreve os objetos correspondentes e atualiza os metadados no
D1. A função Pages aplica cache de cinco minutos, portanto substituições ficam
disponíveis sem publicar uma nova versão do app.

## Receitas para farmácias

Na vitrine de uma farmácia, a opção **Receita** permite que o cliente envie
uma foto JPG/PNG/WEBP ou um PDF de até 10 MB para análise manual. O Worker
valida o formato, grava o arquivo no R2 privado e registra a solicitação no D1.
Somente o cliente que enviou e administradores autenticados daquela farmácia
podem consultar a solicitação; o arquivo não recebe URL pública. A farmácia
acessa a fila em **Mais > Receitas para revisar**, adiciona uma observação
opcional e marca a solicitação como revisada. Após essa ação, o Worker exclui
o arquivo do R2; o D1 mantém os metadados da solicitação, o status e a
observação. OCR, tratamento e lembretes de medicamentos não fazem parte deste
fluxo.

## Aparência Flutter

`lib/theme/app_appearance.dart` é a fonte central dos tokens de cor, tipografia,
dimensões, espaçamentos, bordas, sombras, temas e builders de botões usados pelo
passageiro, motorista, entregador, comerciante e componentes compartilhados.
Ao criar ou alterar uma tela, reutilize os tokens e builders desse arquivo em vez
de declarar valores visuais locais. O teste `provider_theme_test.dart` verifica
que cores, sombras, tamanhos tipográficos, pesos, raios e estilos de botão não
voltem a ser definidos diretamente nas telas. Os estilos CSS dos formulários de
cartão Mercado Pago também são mantidos nesse arquivo.

### Componentes compartilhados

Os widgets de composição reutilizáveis ficam em `lib/widgets/app_ui/` e usam
os tokens e temas de `AppAppearance`: `AppButton` (incluindo ações destrutivas),
`AppDialog`/`showAppConfirmationDialog`, `AppBottomSheet`,
`AppTextField` e `AppSelectionTile`. Ao migrar uma tela, mantenha seu fluxo e
suas cores de contexto; altere apenas a composição visual para os componentes
compartilhados. A migração será feita por grupos, começando por pagamentos,
campos e confirmações de cancelamento.

Diálogos (`showDialog`, `AlertDialog` e `AppDialog`) ficam centralizados
verticalmente e usam a altura necessária ao conteúdo; quando o conteúdo excede
a área disponível, ele pode rolar. Bottom sheets mantêm o alinhamento inferior.

`AppQuantityStepper` padroniza os controles de quantidade da sacola com botões
neutros e áreas de toque de 48 px. Na tela de produto, os grupos de opções
continuam vindo do cardápio: grupos de comida chamados “Ingredientes”,
“Ingredientes para retirar/remover” ou “Sem ...” permitem marcar vários itens
para retirar; os selecionados chegam à sacola como “Sem [ingrediente]” sem
acréscimo de preço. Os demais grupos permanecem como complementos/opções.

Os tons neutros compartilhados usam `AppAppearance.neutralGray`,
`neutralSurface` e `neutralCanvas`. No checkout da sacola, escolhas concluídas
de entrega, endereço e tipo de residência aparecem em resumos editáveis. Clientes
logados escolhem Casa ou Apartamento; o último endereço, tipo, complemento e
coordenadas são salvos no Cloudflare D1 e restaurados no próximo checkout. A
confirmação usa o vermelho do botão da sacola quando habilitada e cinza quando
indisponível.

## Cartão de crédito Pagar.me

O cartão é tokenizado no app com a chave pública Pagar.me. PAN e CVV não são
enviados ao Worker nem armazenados no D1. O Worker salva apenas a referência
do cartão, pré-autoriza a corrida e captura o valor final com split no
recebedor do motorista e no recebedor da plataforma.

Antes de habilitar o fluxo, aplique a migration
`backend/cloudflare_migrations/1020_pagarme_payments.sql` no D1 de produção e
configure no Worker de produção `PAGARME_SECRET_KEY`, `PAGARME_PUBLIC_KEY` e
`PAGARME_PLATFORM_RECIPIENT_ID`. A conta Pagar.me precisa ter split de
marketplace/PSP habilitado. Sem essas configurações, o app não oferece cartão.
Para testes, configure as chaves `sk_test`/`pk_test` da mesma conta; o Worker
direciona chamadas autenticadas ao endpoint sandbox. O domínio usado para
tokenização também deve estar cadastrado no painel Pagar.me.
Motoristas cadastram seus dados na tela **Configurar recebimentos** do perfil.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
