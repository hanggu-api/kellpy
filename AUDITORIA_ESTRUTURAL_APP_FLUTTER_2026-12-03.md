# Auditoria estrutural do aplicativo Flutter

Data da análise: 03/12/2026  
Escopo: `app_flutter/lib`, rotas, telas, navegação, busca, Home, SDUI, BLoCs, serviços e testes relacionados.  
Método: inventário estático dos 239 arquivos Dart, rastreamento de rotas/importações/estados/chamadas e leitura detalhada dos fluxos críticos da Home e do Explore.

## 1. Conclusão principal

O problema mostrado no aparelho não é de estilo nem de largura. É uma ligação incorreta entre dois fluxos diferentes:

1. A Home usa `_destinationSearchOpen` para o fluxo de destino da corrida.
2. O mesmo estado passou a ser usado para abrir a busca universal.
3. Ao tocar na busca da Home, o código substitui o conteúdo normal por `ClientStoreDiscoverySection(expanded: true)`.
4. Esse componente não é apenas a lista de resultados: ele é praticamente o conteúdo completo do Explore, com mapa, filtros, estado, paginação e resultados próprios.
5. `showBottomNavigation` fica falso quando `_destinationSearchOpen` fica verdadeiro; por isso o rodapé da Home desaparece.
6. O resultado é exatamente o print: aparece a experiência do Explore dentro da Home, mas sem a estrutura esperada da Home.

Trechos responsáveis:

- `app_flutter/lib/screens/client/client_home.dart:238`: `_destinationSearchOpen`.
- `app_flutter/lib/screens/client/client_home.dart:1470`: cálculo de `showBottomNavigation` condicionado a esse estado.
- `app_flutter/lib/screens/client/client_home.dart:1501`: troca toda a área da Home por `_buildDestinationSearch()`.
- `app_flutter/lib/screens/client/client_home.dart:1615`: toque no campo da Home ativa `_destinationSearchOpen`.
- `app_flutter/lib/screens/client/client_home.dart:2625`: `_buildDestinationSearch()` injeta `ClientStoreDiscoverySection(expanded: true)` com altura fixa de 720 px.
- `app_flutter/lib/screens/client/client_explore_screen.dart:1178`: `ClientStoreDiscoverySection` constrói filtros, busca e resultados do Explore.

Portanto, a correção definitiva deve separar os estados e extrair uma busca universal reutilizável. Não se deve colocar a tela/seção inteira do Explore dentro da Home.

## 2. Arquitetura real do aplicativo

### 2.1 Inicialização e roteamento

Arquivo central: `app_flutter/lib/main.dart`.

| Faixa | Papel |
|---|---|
| `main.dart:297-419` | Redirecionamento global por autenticação, função do usuário, rota pendente, sacola e links públicos. |
| `main.dart:422` | `ShellRoute`, que envolve as rotas com `ScreenLayoutRouteShell`. |
| `main.dart:449-607` | Rotas do cliente. |
| `main.dart:608-753` | Rotas de loja, entregador e prestador. |
| `main.dart:760` | Observador que registra navegação. |
| `main.dart:788` | Raiz visual e provedores globais. |
| `main.dart:889` | Estado principal do aplicativo, restauração de rota e aparência. |

Regras importantes:

- A sacola pode bloquear navegação e forçar `cart.activeRoute` (`main.dart:306-310`).
- Visitantes podem acessar Home, Explore, Comida, Farmácia e loja (`main.dart:335-344`).
- Prestador, entregador e dono de loja são redirecionados para suas áreas (`main.dart:399-412`).
- A rota antiga `/client/ride/:id` volta para a Home, pois o acompanhamento passou a acontecer nela (`main.dart:523-529`).

### 2.2 Server-Driven UI

| Arquivo | Papel |
|---|---|
| `services/layout_service.dart:17` | Busca layouts no backend, valida, guarda cache em memória e `SharedPreferences`, e aplica fallback. |
| `models/home_layout.dart:10` | Modelo de bloco legado. |
| `models/home_layout.dart:72` | Nó da árvore de documento SDUI. |
| `models/home_layout.dart:267` | Documento completo `HomeLayout`. |
| `models/home_layout.dart:360` | Manifesto e contrato de componentes nativos permitidos. |
| `widgets/layout_document_renderer.dart:9` | Renderiza a árvore remota e resolve slots nativos. |
| `widgets/block_renderer.dart:14` | Renderiza a lista de blocos legada. |
| `widgets/screen_layout_route_shell.dart:9` | Decide se uma rota usa SDUI externo ou a tela nativa. |
| `widgets/screen_layout_body.dart:21` | Carrega e combina documento remoto, conteúdo nativo, campos e ações permitidas. |
| `widgets/screen_route_registry.dart:1` | Mapeia rota para `screenKey`. |

Funcionamento do cache:

- TTL em memória: 60 segundos (`layout_service.dart:19`).
- Requisição remota: timeout de 8 segundos (`layout_service.dart:250-262`).
- Último layout válido: salvo como `sdui.layout.<screenKey>` (`layout_service.dart:279-288`).
- Documento incompatível é removido do cache (`layout_service.dart:298-343`).
- A Home exige slots nativos obrigatórios (`layout_service.dart:369-378`).

Falha encontrada:

- A rota `/client/service-professionals` existe em `main.dart:491`, mas não existe em `screen_route_registry.dart`. O catálogo SDUI e o roteador estão divergentes.

## 3. Home do cliente, painel por painel

Arquivo: `app_flutter/lib/screens/client/client_home.dart`, 4.638 linhas.

Essa tela concentra responsabilidades demais: Home comercial, mapa, busca de destino, solicitação de corrida, pagamentos, rastreamento GPS, chat, avaliação, SDUI e navegação. É o maior fator de risco do fluxo atual.

### 3.1 Estado e inicialização

| Linha/faixa | Item | O que faz |
|---|---|---|
| `167` | `ClientHomeScreen` | Entrada da Home; recebe destino inicial e pedido de transporte vindo de rota/link. |
| `188` | `_ClientHomeScreenState` | Controla todos os modos da Home. |
| `199-205` | Estado de pagamento | Dinheiro, Point, preferências e cartão Mercado Pago. |
| `216-235` | Estado da corrida | Geração da carga, rota, localização, cotação e carregamento. |
| `238` | `_destinationSearchOpen` | Hoje mistura busca de destino da corrida com busca universal. |
| `239-240` | Painel/edição de destino | Abre o painel de destino e edição de origem/destino. |
| `243-286` | Mapa e GPS | Rotação, bússola, acompanhamento, rota, motorista e motoristas próximos. |
| `289` | `_layoutLoading` | Espera o layout SDUI da Home. |
| `388-448` | Inicialização/layout | Restaura destino inicial, carrega/atualiza/aplica layout remoto. |
| `450-496` | Corrida ativa | Restaura uma corrida ainda em andamento. |

### 3.2 Composição principal

| Linha/faixa | Painel | Comportamento |
|---|---|---|
| `1403-1414` | Skeleton | Se layout D1 é obrigatório e ainda não chegou, mostra esqueleto da Home. |
| `1415-1469` | Estado de acompanhamento | Localiza solicitação ativa, trata conclusão e abre pagamento/avaliação. |
| `1470-1475` | Decisão do rodapé | Rodapé só aparece na Home normal, sem busca/painel/destino/rastreamento. |
| `1478-1579` | `Scaffold` principal | Escolhe entre rastreamento, pedido de corrida, busca, SDUI, painel de destino ou Home nativa. |
| `1587-1658` | Mapa inicial | Mapa de 300 px e falso campo de busca sobreposto. |
| `1660-1691` | Conteúdo inicial | Categorias, ações rápidas e estabelecimentos próximos. |
| `1693-1761` | Pedido de corrida | Combina mapa e painel dinâmico de destino/opções/pagamento. |
| `1763-1786` | Ações rápidas | “Pedir transporte” e “Explorar lugares”. |
| `1788-1829` | Falha de localização | Estado de carregamento, erro e “Tentar novamente”. |

### 3.3 Campo de busca visível na Home

Trecho: `client_home.dart:1587-1658`.

- Visualmente parece um campo, mas é `Material > InkWell > Row > Text`.
- Não existe `TextField`, controller, foco, teclado ou resultados nesse componente.
- O toque apenas executa `setState(() => _destinationSearchOpen = true)` (`client_home.dart:1615`).
- O texto “Lojas, serviços, produtos ou endereços” não corresponde à ação histórica desse estado, que era buscar destino da corrida.

### 3.4 Conteúdo comercial da Home

Trecho: `client_home.dart:1660-1691`.

- Sem localização: ações rápidas + mensagem para tentar localização.
- Com localização: usa `ClientStoreDiscoverySection` em modo não expandido.
- A mesma seção também é usada no Explore, o que já cria forte acoplamento entre Home e Explore.
- `afterCategoryCards` injeta as ações “Pedir transporte” e “Explorar lugares” no meio da seção.

### 3.5 Fluxo de transporte

| Linha/faixa | Função |
|---|---|
| `994-1015` | Recebe origem e destino escolhidos. |
| `1017-1074` | Cancela seleção ou escolhe destino diretamente no mapa. |
| `1167-1237` | Calcula rota e valida distância máxima direta de 100 km. |
| `1250-1344` | Obtém localização atual e converte falhas em mensagens. |
| `1346-1401` | Atualiza motoristas próximos. |
| `2395-2492` | Campos de origem/destino e resumo inicial. |
| `2494-2623` | Painel para escolher destino. |
| `2637-2772` | Busca legada de endereço/destino, agora deixada sem uso. |
| `2774-3100` | Resumo da viagem, edição e modalidades de corrida. |
| `3102-3276` | Seleção de modalidade, preço e pagamento. |
| `3278-3357` | Idempotência e início do acompanhamento. |
| `3359-3422` | Frequência de sincronização da localização do passageiro. |
| `3424-4272` | Atualização do acompanhamento, rota, chegada, painel e chat. |
| `4274-4412` | Cancelamento, retorno à Home e bloqueios de solicitação. |
| `4414-4638` | Envio final da solicitação. |

## 4. Explore e busca universal

Arquivo: `app_flutter/lib/screens/client/client_explore_screen.dart`, 3.337 linhas.

### 4.1 Tela externa

| Linha/faixa | Item | O que faz |
|---|---|---|
| `50` | `ClientExploreScreen` | Tela de explorar; pode ser geral, somente comida ou somente farmácia. |
| `74-151` | Localização | Inicia monitoramento, trata permissão e oferece nova tentativa. |
| `153-195` | `Scaffold` | Monta seção expandida e mantém `ClientSectionNavigationBar` no rodapé. |
| `197` | Solicitar corrida | Abre a Home com o estabelecimento como destino. |

### 4.2 Componente de descoberta

| Linha/faixa | Item | O que faz |
|---|---|---|
| `242` | `ClientStoreDiscoverySection` | Componente compartilhado entre Home e Explore. |
| `315-345` | Estado | Lojas, profissionais, itens de comida/farmácia, busca, paginação e mapa. |
| `444-529` | Scroll | Paginação, fixação do menu e estado da lista expandida. |
| `534-763` | Carga de lojas | Decide entre BLoC, pesquisa textual, produtos, diretório Explore ou proximidade. |
| `765-853` | Busca combinada | Executa quatro fontes em paralelo. |
| `855-866` | Filtro profissional | Compara nome, profissão, serviço e biografia. |
| `932-966` | Categoria | Atualiza tipo selecionado e recarrega resultados. |
| `1024-1138` | Ciclo da busca | Abre, aplica debounce, envia e fecha a pesquisa. |
| `1140-1176` | Campo real | `TextField` usado pelo Explore. |
| `1178-1289` | Árvore visual | Mapa/cabeçalho, filtros, resultados e providers dos BLoCs. |
| `1714-1775` | Mapa do Explore | Mostra posição e estabelecimentos. |
| `1777-1892` | Resultados da Home | Lista inicial, categoria e paginação. |
| `1894-1960` | Resultados do Explore | Loading, erro, vazio ou lista. |
| `1962-2013` | Resultado universal | Agrupa profissionais, cardápio, medicamentos e estabelecimentos. |
| `2015-2038` | Cards simples | Cards de produtos e profissionais. |
| `2526-3186` | Card de estabelecimento | Aparência, horário, distância, avaliação e ações. |

### 4.3 Fontes da busca atual

Ao digitar pelo menos dois caracteres, `_searchStoresAndProfessionals()` faz quatro chamadas paralelas (`client_explore_screen.dart:765-853`):

1. `StoreService.searchStores`: estabelecimentos.
2. `StoreService.discoverNearbyProfessionals`: profissionais.
3. `StoreService.searchFoodProducts`: itens de cardápio.
4. `StoreService.searchPharmacyProducts`: medicamentos.

O resultado é agrupado em:

- Profissionais.
- Itens de cardápio.
- Medicamentos.
- Estabelecimentos.

Limitações encontradas:

- Endereços não são consultados nessa busca, apesar do texto prometer “endereços”.
- Os cards universais de produto e profissional não têm `onTap` (`client_explore_screen.dart:2015-2038`).
- Se qualquer uma das quatro fontes lançar erro, `Future.wait` derruba todo o conjunto e mostra lista vazia.
- A busca está dentro do estado privado de um widget visual de 3.337 linhas; não pode ser compartilhada corretamente sem carregar também mapa, categorias e paginação.
- `ClientRecentHistoryService` não está conectado a essa busca. Ele aparece no autocomplete de endereço, não no Explore universal.
- Não há chamada ao módulo de correção por IA/Cloudflare nessa cadeia.

## 5. Rodapé do cliente

Arquivo: `app_flutter/lib/widgets/client_section_navigation_bar.dart`, 686 linhas.

| Linha/faixa | Item | O que faz |
|---|---|---|
| `14-37` | Contrato | Recebe rota atual, estado do pedido, ação de checkout e modo compacto. |
| `57-62` | Início | Sempre navega para `/client/home`. |
| `64-76` | Sacola/pedido | Abre pedido ativo, farmácia quando vazia, ou rota ativa da sacola. |
| `106-190` | Pedido ativo | Consulta o backend a cada 10 segundos e atualiza a ação do rodapé. |
| `201-230` | Seleção | Normaliza rota e calcula índice selecionado. |
| `246-321` | Ações substitutas | Barra de pedido ativo ou barra vermelha da sacola. |
| `366-650` | Rodapé padrão | Início, Explorar, Pedir carro, Remédio/Sacola, Comida e menu Conta. |
| `652-686` | Ícones | Imagens remotas/locais de comida, sacola, remédio e carro. |

Comportamento esperado já codificado:

- Com sacola não vazia, `compactAction` recebe `_globalCartAction(cart)` e substitui o rodapé normal pela barra da sacola (`client_section_navigation_bar.dart:384-393`).
- Com pedido ativo, mostra Início, Explorar e status/ação do pedido.
- Sem itens e sem pedido, a quarta aba é Remédio.

Por que desaparece na busca atual:

- A Home decide nem construir o rodapé quando `_destinationSearchOpen == true` (`client_home.dart:1470-1475`).
- O problema não está no toque dos ícones nesse caso; o widget do rodapé foi removido da árvore pelo estado incorreto.

## 6. Catálogo de rotas e telas

### 6.1 Cliente e público

| Rota | Tela/arquivo | Papel |
|---|---|---|
| `/` | `shared/public_home_screen.dart` | Página pública inicial. |
| `/ride-share/:token` | `shared/public_ride_tracking_screen.dart` | Rastreamento público compartilhado. |
| `/login` | `shared/login_screen.dart` | Autenticação. |
| `/register` | `shared/register_screen.dart` | Cadastro. |
| `/cart` | widget `StoreCartPage` | Sacola global. |
| `/client/home` | `client/client_home.dart` | Home, mapa, transporte, descoberta e acompanhamento. |
| `/client/profile` | `client/client_profile.dart` | Conta e dados do cliente. |
| `/client/explore` | `client/client_explore_screen.dart` | Descoberta geral e busca. |
| `/client/service-professionals` | `client/client_service_professionals_screen.dart` | Lista dedicada de profissionais; atualmente fora do rodapé, mas ainda registrada. |
| `/client/favorites` | `client/client_favorites_screen.dart` | Estabelecimentos favoritos. |
| `/client/favorite-driver` | `shared/driver_network_screen.dart` | Rede/motoristas favoritos do cliente. |
| `/client/trusted-contacts` | `client/trusted_contacts_screen.dart` | Contatos de confiança. |
| `/client/history` | tela importada pelo `main.dart` | Histórico de corridas. |
| `/client/store-orders` | `client/store_orders_screen.dart` | Pedidos de loja e acompanhamento. |
| `/client/verification` | `verification/client_verification_screen.dart` | Verificação do cliente. |
| `/client/card-payment/:id` | tela Mercado Pago | Pagamento de corrida. |
| `/client/mercadopago-card` | `client/mercado_pago_card_screens.dart` | Gestão de cartão. |
| `/client/ride-details/:id` | `client/ride_status.dart` | Detalhes compatíveis da corrida. |
| `/client/food-feed/:placeId` | `client/client_food_social_feed_screen.dart` | Feed/cardápio social do restaurante. |
| `/client/food` | `ClientExploreScreen(onlyStoreType: 'food')` | Lista de comida. |
| `/client/pharmacies` | `ClientExploreScreen(onlyStoreType: 'pharmacy')` | Lista de farmácias. |
| `/client/beauty` | `client/beauty_screen.dart` | Descoberta de beleza. |
| `/client/beauty/:slug` | `client/beauty_service_detail.dart` | Detalhes do serviço de beleza. |
| `/client/beauty/booking` | `client/beauty_booking.dart` | Agendamento. |
| `/client/rating/:id` | `client/ride_rating.dart` | Avaliação após corrida. |
| `/client/notifications` | `client/notifications_screen.dart` | Notificações. |
| `/client/ride-chat/:id` | `shared/ride_chat_push_screen.dart` | Chat aberto por rota/notificação. |
| `/loja` | `client/kutuku_home_page.dart` | Home pública de loja. |
| `/loja/:slug` e `/:slug` | `PublicPlaceRoute` | Perfil público de estabelecimento. |

### 6.2 Prestador, loja e entregador

| Rota | Tela/arquivo | Papel |
|---|---|---|
| `/store-owner/home` | `provider/provider_store_dashboard_screen.dart` | Painel completo da loja. |
| `/delivery-driver/home` | `delivery_driver/delivery_driver_home_screen.dart` | Operação de entregas. |
| `/delivery-driver/profile` | `delivery_driver/delivery_driver_profile_screen.dart` | Perfil do entregador. |
| `/provider/home` | `provider/provider_home.dart` | Home, corridas, carteira, atividade e ajustes. |
| `/provider/notifications` | `client/notifications_screen.dart` com tema do prestador | Notificações. |
| `/provider/ride-chat/:id` | `shared/ride_chat_push_screen.dart` | Chat da corrida. |
| `/provider/rating/:id` | avaliação do passageiro | Avaliar cliente. |
| `/provider/wallet` | `ProviderHomeScreen(tab: 1)` | Carteira. |
| `/provider/activity` | `ProviderHomeScreen(tab: 2)` | Atividade. |
| `/provider/settings` | `ProviderHomeScreen(tab: 3)` | Configurações. |
| `/provider/storefront` | `provider/provider_store_dashboard_screen.dart` | Gestão do estabelecimento. |
| `/provider/verification` | `verification/provider_verification_screen.dart` | Verificação do prestador. |
| `/provider/profile` | `provider/provider_profile.dart` | Perfil e veículo. |
| `/provider/point` | `provider/provider_profile.dart` em modo Point | Configuração Point. |
| `/provider/point-charge` | `provider/provider_point_charge.dart` | Cobrança Point. |
| `/provider/network` | `shared/driver_network_screen.dart` | Rede social/rede de motoristas. |

## 7. Tamanho e concentração de responsabilidade

Arquivos críticos pelo tamanho:

| Linhas | Arquivo | Risco |
|---:|---|---|
| 9.980 | `provider/provider_store_dashboard_screen.dart` | Painel de loja excessivamente centralizado. |
| 5.701 | `provider/provider_home.dart` | Muitos fluxos de prestador na mesma tela. |
| 4.638 | `client/client_home.dart` | Home, transporte, GPS, SDUI e comércio misturados. |
| 3.337 | `client/client_explore_screen.dart` | Busca, mapas, cards, filtros e paginação misturados. |
| 3.071 | `client/client_food_social_feed_screen.dart` | Feed, cardápio e interação social centralizados. |
| 2.825 | `shared/driver_social_chat_page.dart` | Chat social muito concentrado. |
| 2.532 | `shared/driver_social_screens.dart` | Perfis sociais e telas associadas. |
| 2.401 | `delivery_driver/delivery_driver_home_screen.dart` | Operação completa de entrega. |

Esses tamanhos não são apenas questão estética: dificultam entender o dono de cada estado e fazem uma alteração simples afetar navegação, mapa, SDUI e rodapé.

## 8. BLoCs e estado

| Módulo | Papel atual |
|---|---|
| `blocs/client_store_discovery` | Carrega e pesquisa estabelecimentos, com estados de loading/sucesso/falha. |
| `blocs/food_discovery` | Busca estabelecimentos e produtos de comida e pagina produtos. |
| `blocs/pharmacy` | Busca e pagina medicamentos. |
| `blocs/store_cart` | Eventos e estado da sacola. |

Problema arquitetural:

- O Explore usa BLoC para algumas cargas, mas mantém profissionais, busca universal, controller, debounce e resultados combinados dentro do `State` do widget.
- A Home não consome um BLoC de busca universal; ela instancia o widget inteiro do Explore.
- O resultado é uma arquitetura híbrida: parte em BLoC, parte em estado local, parte no `StoreCart`/Provider e parte em SDUI.

## 9. Histórico e personalização

Componentes existentes:

- `services/client_recent_history_service.dart:146`: cliente HTTP do histórico recente.
- `backend/src/recentHistoryWorker.ts`: leitura e gravação no D1.
- O backend agora mantém histórico sem truncar em três itens e ordena pelo uso mais recente.

Integração atual:

- O histórico é usado em `widgets/address_autocomplete_field.dart`.
- A busca universal do Explore não grava nem lê esse histórico.
- A Home não reordena seções com esse histórico.
- Portanto, “Sugestões para você” baseadas no uso ainda não está concluído no fluxo visível.

## 10. Testes existentes e lacunas

Existem 128 arquivos de teste Flutter. Para esse fluxo, os principais são:

| Teste | Cobertura existente |
|---|---|
| `client_home_ride_request_test.dart` | Pedido de corrida, rodapé fixo e layouts de acompanhamento. |
| `client_store_discovery_test.dart` | Categorias, cards, pesquisa de comida, paginação, mapa e rodapé no Explore. |
| `client_section_navigation_bar_test.dart` | Rotas do rodapé, sacola e pedido ativo. |
| `layout_service_test.dart` | Cache, compatibilidade e fallback SDUI. |
| `screen_layout_body_test.dart` | Slots nativos e documentos D1. |
| `client_recent_history_service_test.dart` | Contrato HTTP do histórico. |

Lacunas que permitiram o erro atual:

1. Não há teste que toque no campo universal da Home e confirme que a rota continua `/client/home`.
2. Não há teste que confirme que o rodapé permanece visível durante a busca na Home.
3. Não há teste que confirme que mapa e campo da Home continuam no mesmo `Scaffold`.
4. Não há teste de paridade entre a mesma consulta na Home e no Explore.
5. Não há teste de navegação de resultados universais de produto/profissional.
6. Não há teste garantindo isolamento entre busca universal e busca de destino da corrida.

## 11. Plano correto para a busca universal na Home

### Etapa 1 — separar os modos da Home

Substituir o uso ambíguo de `_destinationSearchOpen` por estados distintos, por exemplo:

- `_universalSearchOpen`: busca lojas, serviços, produtos e endereços.
- `_rideDestinationSearchOpen`: origem/destino do transporte.
- `_destinationPanelOpen`: painel de confirmação, mantido como responsabilidade da corrida.

### Etapa 2 — extrair a lógica de busca

Criar um controlador/BLoC único de busca universal com:

- debounce;
- consulta paralela tolerante a falha parcial;
- estabelecimentos;
- profissionais;
- itens de cardápio;
- medicamentos;
- endereços;
- correção/sugestão textual;
- gravação do histórico após seleção;
- paginação por seção.

### Etapa 3 — extrair apenas o painel reutilizável

Criar um `UniversalSearchPanel` que receba o controller/BLoC e renderize:

- campo de busca;
- estado inicial/histórico;
- loading;
- grupos de resultados;
- vazio/erro;
- ações dos resultados.

Ele não deve criar `Scaffold`, mapa próprio, categorias do Explore ou rodapé.

### Etapa 4 — integrar na mesma Home

No mesmo `Scaffold` de `ClientHomeScreen`:

- manter o mapa da Home;
- transformar o campo sobre o mapa em entrada/foco da busca universal;
- trocar somente a área branca abaixo/à frente do mapa pelo `UniversalSearchPanel`;
- manter `ClientSectionNavigationBar` sempre fixo durante a busca;
- botão voltar/limpar fecha a busca e restaura a Home sem mudar de rota.

### Etapa 5 — reutilizar no Explore

O Explore usa o mesmo BLoC e o mesmo painel, acrescentando apenas:

- mapa expandido;
- filtros por categoria;
- comportamento específico de tela completa.

Assim a consulta “sabonete” produz os mesmos resultados na Home e no Explore.

### Etapa 6 — testes obrigatórios antes de publicar

1. Busca “sabonete” na Home mostra medicamentos.
2. A mesma busca no Explore retorna os mesmos grupos.
3. Busca “pedreiro” mostra profissionais.
4. Busca “suco de laranja” mostra item de cardápio e estabelecimento.
5. Busca de endereço continua funcionando para transporte.
6. O rodapé permanece visível e clicável.
7. Sacola não vazia continua substituindo o rodapé pela barra vermelha.
8. Fechar busca restaura a Home sem recriar rota nem perder o mapa.
9. Falha de uma fonte não apaga resultados das outras.
10. Teste de widget reproduz exatamente o toque mostrado no aparelho.

## 12. Prioridades encontradas

### P0 — corrigir antes de novas funções

- Separar busca universal de busca de destino.
- Remover `ClientStoreDiscoverySection(expanded: true)` de `_buildDestinationSearch()`.
- Preservar o rodapé durante a busca na Home.
- Adicionar teste de integração Home → busca inline → resultado → voltar.

### P1 — concluir a busca prometida

- Integrar endereços.
- Tornar cards de produto e profissional clicáveis.
- Suportar falha parcial.
- Conectar histórico e seleção.
- Usar um único controller/BLoC na Home e Explore.

### P2 — reduzir risco do código

- Dividir `client_home.dart` por domínio: home comercial, corrida, tracking e mapa.
- Dividir `client_explore_screen.dart`: shell, busca, mapa, categorias e cards.
- Sincronizar `screen_route_registry.dart` com `main.dart` por teste automático.
- Remover componentes legados somente depois de cobertura equivalente.

## 13. Estado objetivo da interface

Ao tocar no campo da Home:

1. A URL continua `/client/home`.
2. O mapa continua sendo o mapa da Home.
3. O campo recebe foco e teclado.
4. Um painel branco da própria Home mostra a busca universal.
5. O rodapé continua visível e funcional.
6. Os resultados são idênticos aos do Explore porque usam a mesma lógica.
7. Fechar/limpar restaura categorias, ações e sugestões da Home.
8. “Pedir transporte” abre exclusivamente o fluxo de destino da corrida.

Esse é o contrato que deve orientar a próxima alteração; qualquer implementação que navegue para outra tela ou injete o Explore completo na Home viola esse fluxo.
