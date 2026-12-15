# Auditoria do fluxo de serviços e publicação

## Objetivo

Documentar o estado real do projeto para uma IA continuar o trabalho sem inferir
funcionalidades que ainda não foram validadas. Este arquivo cobre corrida,
loja, entregador e publicação Android.

## O que já está implementado e considerado estável

- Autenticação separada por papel: cliente, motorista, comerciante e entregador.
- Corrida: origem/destino, cotação de carro/moto, pagamento, despacho, aceite,
  navegação, status, chat, cancelamento e avaliação.
- App de passageiro: localização, busca contextual, mapa, histórico, favoritos,
  carteira, perfil, verificação e notificações.
- App de motorista: disponibilidade, chamadas próximas, aceite, navegação,
  status da corrida, chat e perfil/veículo.
- Lojas: catálogo, produtos, categorias, promoções, sacola, checkout, pedidos,
  retirada, entrega, chat e acompanhamento.
- Entregador: perfil/verificação, convites, oferta, aceite concorrente,
  retirada/entrega por PIN, localização em primeiro plano e acerto.
- Pagamentos: estrutura Pix, Mercado Pago, Point, Stripe/Pagarme e pagamento no
  recebimento conforme modalidade.
- SDUI: o Worker/D1 registra telas, documentos, slots nativos e ações; o
  Flutter possui renderizador, cache e fallback seguro.
- Regras críticas permanecem no backend: saldo, estoque, permissões, transições,
  idempotência, preço calculado no servidor e validação de pagamentos.

## Correções recentes relevantes

- O card de estabelecimentos mostra a cotação de carro e moto até o local.
- Retirada aparece somente com `pickupEnabled`.
- Ofertas aparecem somente com `hasActiveOffer`.
- A cotação usa localização real quando disponível ou o centro de Imperatriz
  como referência.
- O backend SDUI passou a aceitar tela com documento JSON e zero blocos legados
  como layout carregado do banco, em vez de classificá-la como sem layout.

## O que ainda falta completar

### Operacional

- Aplicar e confirmar todas as migrations 1045–1055 no banco de produção correto.
- Validar preço/km e teto administrativo antes de liberar despacho e entrega.
- Vincular cada comerciante à loja existente.
- Confirmar OAuth real do Mercado Pago e os secrets do Worker.
- Concluir reembolso Pix, conciliação e tratamento de disputas.
- Validar cancelamento após aceite, redespacho e ausência de entregador.
- Validar notificações em Android real, inclusive primeiro plano/segundo plano.
- Validar rastreamento em segundo plano do entregador; o fluxo atual usa
  localização principalmente com a tela aberta.

### Produto e loja

- Substituir todos os fallbacks fixos do app por dados remotos onde o recurso
  tiver sido anunciado como configurável pelo backend.
- Completar editor administrativo de layouts, revisão, preview e rollback.
- Criar ficha pública da política de privacidade em HTTPS antes do envio à loja.
- Completar a ficha da loja Play: descrição, screenshots, ícone, categoria,
  público, conteúdo, segurança dos dados e acessibilidade.
- Revisar a declaração de localização em segundo plano: o manifest pede
  `ACCESS_BACKGROUND_LOCATION`, mas a política atual afirma que o app não
  rastreia em segundo plano. Remover o recurso não usado ou documentar
  corretamente o fluxo que o utiliza.

### Qualidade técnica

- Corrigir cinco análises informativas atuais do Flutter sobre imports diretos
  de `path`, `path_provider` e `crypto`.
- Executar a suíte Flutter completa depois que os builds não estiverem disputando
  o startup lock do Flutter.
- Executar testes ponta a ponta em Android real para corrida, loja e entregador.
- Auditar logs e remover dados sensíveis antes da publicação.

## Estado dos testes observado

- Backend principal: 89 arquivos passaram, 752 testes passaram.
- Backend: lint sem erros, typecheck passou e build passou.
- SDUI: existem testes de registry, renderer, cache e layouts documentados.
- Flutter: 13 testes focados do card de estabelecimentos passaram.
- `flutter analyze`: nenhuma falha grave; encontrou cinco avisos/informações de
  dependências não declaradas diretamente.
- `flutter test` completo foi iniciado, mas foi interrompido enquanto o build
  `appbundle` disputava o startup lock do Flutter.

## Estado para publicação Android

Pronto:

- Versão declarada em `pubspec.yaml`: `1.1.0+4`.
- Pacote Android: `com.flowai.app`.
- Label Android: `Killpy`.
- Keystore local configurado.
- `google-services.json` presente.
- Firebase configurado no Android.
- Permissões sensíveis declaradas no manifest.
- Políticas de privacidade existentes no repositório.

Ainda não pronto:

- Publicar migration 1048 em diante no ambiente correto.
- Validar o AAB release gerado em aparelho.
- Publicar URL pública da política de privacidade.
- Revisar a política de dados da Google Play com base no uso real.
- Resolver ou justificar os cinco avisos do `flutter analyze`.
- Concluir testes reais de pagamento, localização, notificação e PIN.
- Criar screenshots e texto da ficha da loja.
- Confirmar versão, ícone, nome e categoria comercial definitivos.

## Próxima sequência obrigatória

1. Finalizar migrations e configurações operacionais no ambiente de produção.
2. Executar migração segura com backup do banco.
3. Executar suíte Flutter completa sem comandos concorrentes.
4. Gerar o AAB release final e instalar em pelo menos dois aparelhos.
5. Testar cinco cenários: corrida carro, corrida moto, retirada, entrega/Pix,
   e cancelamento/redespacho.
6. Publicar a política de privacidade em HTTPS.
7. Preencher a ficha Google Play, incluindo segurança dos dados.
8. Enviar o AAB ao teste interno fechado.
9. Só promover para produção depois de aprovação interna e coleta de logs limpa.

## Critério de aprovação para publicação

O app pode ser enviado à loja apenas quando não existir para o usuário:

- corrida sem origem/destino válido;
- pedido sem preço e endereço validados;
- pagamento marcado como pago sem confirmação;
- retirada/oferta exibida quando o estabelecimento não oferece;
- ação do entregador sem perfil/permissão;
- PIN exibido ou registrado em texto puro;
- layout remoto incompatível quebrando tela nativa.

