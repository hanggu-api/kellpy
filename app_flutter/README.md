# Killpy

Aplicativo Flutter de mobilidade local para passageiros e prestadores.

## Cloudflare e layouts remotos

O app usa os layouts publicados no Cloudflare Worker com dados do D1. As URLs
de produção permanecem como padrão; para validar no Worker de staging, passe
as URLs em tempo de compilação:

```sh
flutter run \
  --dart-define=API_BASE_URL=https://uber-backend-staging.carrobomebarato.workers.dev/api/v1 \
  --dart-define=WS_BASE_URL=wss://uber-backend-staging.carrobomebarato.workers.dev/ws
```

O Flutter valida o schema do layout e mantém o último documento compatível em
cache. A árvore JSON só posiciona componentes registrados; conteúdo e operações
sensíveis continuam nativos no app.

## Imagens raster no Cloudflare R2

Imagens raster usadas durante a execução são convertidas para WebP por
`tool/optimize_assets.py` e servidas do prefixo privado
`uber-assets/app-assets/v1/` pela função Pages `functions/app-assets/[[path]].ts`.
O endpoint expõe somente objetos WebP desse prefixo; não torne o bucket público.
`RemoteAssetImage` usa o WebP empacotado como fallback quando a rede falha.
Ícones raster de `assets/icon` usam somente a URL remota; seus chamadores mantêm
um placeholder quando necessário, sem tentar carregar outra cópia local.
Para servir imagens remotas, publique a função Pages e mantenha os objetos
correspondentes no R2; uma resposta `200 text/html` indica que a rota da função
não está ativa.
Ícones do launcher, splash, AVIF e SVGs permanecem no pacote.

Para regenerar as imagens, execute `python3 tool/optimize_assets.py` a partir de
`app_flutter`. Ao publicar uma nova coleção, use uma nova versão do prefixo e
atualize `remoteAppAssetUrl` junto com `ASSET_PREFIX` para invalidar o cache
imutável com segurança. Para publicar um único ícone já otimizado:

```bash
wrangler r2 object put uber-assets/app-assets/v1/icon/carro.webp \
  --file assets/icon/carro.webp \
  --remote \
  --content-type image/webp \
  --cache-control "public, max-age=31536000, immutable"
```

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
