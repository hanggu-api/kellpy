# Relatório detalhado de consumo de recursos do projeto — onde gasta, como melhorar e taxa estimada de melhoria

**Data da auditoria:** 12/12/2026 (original) — **nova análise e atualização: 14/12/2026** (ver seção 0)
**Escopo:** `app_flutter/` (mobile), `backend/` (Cloudflare Worker + legado Node/Prisma), `frontend/` (admin web), `cloudflare/`, `backend-go/`, `places_scraper/` + scrapers Python da raiz, repositório/build/CI.
**Método:** auditoria estática com contagens no código (`Timer.periodic`, `setState`, `SELECT`, timers, imagens), `du` de disco, `wrangler deploy --dry-run` (staging) para tamanho real do Worker, inspeção de `frontend/dist` e de `pubspec.yaml`/`package.json`. A revisão de 14/12 repetiu **as mesmas medições**, nas mesmas pastas, para permitir comparação direta (deltas na seção 0).

> **Limitação importante:** este relatório **não** teve acesso a métricas de produção (Cloudflare Analytics, uso de D1/R2/Workers Logs, Android Battery Historian/DevTools em dispositivo, Firebase Performance não configurado no app — não há Sentry/Analytics no `pubspec.yaml`). Portanto, todas as "**taxas de melhoria**" são **estimativas fundamentadas** (faixas), calculadas em cima dos intervalos/repetições encontrados no código. Cada item traz como medir antes/depois. Não trate a estimativa como ganho garantido.

---

## 0. Revisão de 14/12/2026 — o que mudou em dois dias (delta)

Re-medição completa em 14/12/2026, com os mesmos comandos/pastas da auditoria original. **Resumo honesto: quase nada do relatório foi implementado; a única mudança estrutural relevante é a centralização parcial do GPS.** Backend e frontend estão essencialmente intactos; o app Flutter cresceu um pouco.

| Métrica (mesma contagem) | 12/12 | 14/12 | Delta | Leitura |
|---|---|---|---|---|
| `Timer.periodic` no Flutter (quantidade e intervalos) | 32 | **32** | 0 | Polling **não** foi trocado por push (F1/F5 pendentes); ride_status continua 5 s, pagamentos 4 s |
| Chamadas nativas a `Geolocator.getPositionStream` | ≥4 pontos (provider, radar, embarque, prestador) | **1** (`lib/services/gps_tracking_service.dart:161`) | **−75% de assinaturas nativas** | ✅ **F6 parcialmente feito**: novo `GpsTrackingService` (302 linhas, ainda não comitado) com `watch()` consumido por `location_provider.dart:762`, `provider_home.dart:3163`, `ride_radar_screen.dart:752` e `passenger_pickup_guidance_map.dart:169`; `getCurrentPosition` também deduplicado em voo por assinatura de settings (`gps_tracking_service.dart:64-90`) |
| `distanceFilter: 0` / `LocationAccuracy.high` / `bestForNavigation` | 0 em vários pontos / alto / 2 m no radar | **5 ocorrências de filtro 0**, 8 de `high`, 2 de `bestForNavigation` | ≈ igual | ⚠️ A centralização **não** reduziu a taxa de eventos: `_combinedSettings()` (`gps_tracking_service.dart:185-197`) combina os pedidos tomando a **menor** `distanceFilter` e a **maior** precisão de todos os consumidores — enquanto o `location_provider` pedir filtro 0/alta precisão (linhas 783-815), a stream nativa única continua no pior caso para todo mundo. F7/F8 seguem pendentes |
| `app_flutter/lib` (arquivos / LOC) | 265 / 129.151 | 266 / **130.422** | +1 arquivo, **+1.271 linhas (+1,0%)** | `client_home.dart` 4.961→**5.372** (+411), `provider_home.dart` 6.570→**6.719** (+149), `provider_store_dashboard_screen.dart` 10.015→10.017. Arquivos gigantes seguem crescendo (F11 pendente) |
| `setState(` / `Column(` / `StreamSubscription` | 1.243 / 559 / 15 | **1.249 / 565 / 17** | +6 / +6 / +2 | Rebuilds não diminuíram; +2 subscriptions (serviço de GPS novo) |
| `Image.network(` direto / `NetworkImage(` | 31 / 6 | **31 / 6** | 0 | F14 pendente. `remote_asset_image.dart` ganhou teste (`test/remote_asset_image_test.dart`, 168 linhas) — direção certa, sem mudar os contadores |
| Sensores: giroscópio, `userAccelerometer`, barômetro, `ambient_light`, pacote `flutter_compass` | 0 uso | **0 uso** (busca em `lib/` e `pubspec.yaml`) | 0 | Nenhuma lib nova de sensor entrou. Continuam as **duas** abordagens de bússola: cálculo manual no `client_home.dart:2483,2552-2561` (`magnetometer`+acelerômetro) e `flutter_device_compass` no radar. `sensors_plus` segue só com acelerômetro (2 usos) + magnetômetro (1 uso) |
| Worker (dry-run staging) | 2.081,14 KiB / gzip 413,07 KiB | **2.081,14 KiB / gzip 413,07 KiB** | **idêntico** | `backend/src` 122.398→122.307 LOC (−91). B1/B2/B8 pendentes; cron continua `* * * * *` nos dois ambientes |
| Backend: `SELECT` / `SELECT *` / `console.*` / `LIMIT` | 1.069 / 63 / 191 / 351 | **1.069 / 63 / 191 / 351** | 0 | Nada mudou no backend em 2 dias, para o bem e para o mal |
| `frontend/dist` | 708 KB (JS 409 KB, build de 11/12) | **708 KB (mesmo build de 11/12, não reconstruído)** | 0 | W1–W5 pendentes; `setInterval` 5 no painel |
| `app_flutter/build` / `.dart_tool` | 4,9 GB / 881 MB | **3,8 GB** / 881 MB | **−1,1 GB (−22%)** no build | Alívio de disco local (build intermediário novo em 13/12), mas sem limpeza sistemática |
| APK debug local | 383 MB (12/12) | **344 MB (13/12)** | −39 MB (−10%) | É build **debug universal** — não é ganho de release (F17 pendente); não atribuir a otimização |
| `.git` (objetos soltos) | 346 MB (127,20 MiB soltos) | **352 MB (132,90 MiB soltos)** | +6 MB / +5,7 MiB | Piorou levemente; `git gc` continua pendente |
| Assets declarados | `icone2/` 139 arquivos ~2,9 MB; `map_markers/` 6 arquivos 1,7 MB | `icone2/` **141 arquivos, 2,82 MB**; `map_markers/` 6, 1,64 MB | +2 arquivos | F15/F16 pendentes — pasta inteira continua declarada no `pubspec.yaml` |
| Código morto em `lib/` | `main.dart.bak` + `main_orig.dart` (2.177 linhas), `lib_kite_backup/` | **Tudo ainda lá** (backups de 06/12; kite backups 4,6 MB + 1,4 MB) | 0 | F12 pendente |
| Medição/instrumentação | Sem telemetria de perf no app | `PerfMonitor.countEvent('timer.provider.*')` em `provider_home.dart:767,2968` | melhora pontual | ✅ Começou a instrumentação de timers (pré-requisito da seção 9) — mas ainda sem baseline consolidado publicado no repo |

**Veredito da revisão, item a item:**

- **Feito/parcial:** F6 (stream única de GPS — falta elevar os filtros dos consumidores para colher o ganho); instrumentação inicial com `PerfMonitor` no `provider_home`.
- **Não feito (confirmado por contagem):** F1, F2 (o `conversation_screen.dart:494-504` trata lifecycle para digitação/gravação/presença, mas **não** cancela os timers de refresh/presença — seguem de 25 s e no intervalo configurado), F3 (timer de 1 min **por card** segue em `store_directory_card.dart:70`), F5, F7, F8, F10–F17, B1–B15, W1–W5, S1–S4.
- **Piorou:** crescimento dos arquivos gigantes (+411 linhas no `client_home.dart`), `setState`/`Column`, objetos soltos do Git, +2 arquivos em `icone2/`.

> As seções 1–11 abaixo permanecem válidas como análise — os números nelas citados foram atualizados onde as contagens mudaram; onde não mudaram, a recomendação e a taxa estimada continuam as mesmas. A única seção cuja redação muda de fundo é a **3.2 (GPS)**: o remendo F6 existe, mas o ganho de bateria/eventos só aparece quando F7/F8 forem aplicados aos pedidos individuais.

---

## 1. Resumo executivo

O projeto tem três problemas de consumo muito diferentes entre si — e confundi-los leva a otimizar a coisa errada:

1. **Disco da máquina de desenvolvimento/CI está inchado por artefatos, não por código.** Medido: `app_flutter/build` = **3,8 GB** em 14/12 (eram 4,9 GB em 12/12), `app_flutter/.dart_tool` = **881 MB**, `node_modules` da raiz = **789 MB**, três ambientes Python (`.venv` 230 MB + `venv` 156 MB + `places_scraper/venv` 122 MB), `.git` = **352 MB** (pack 213 MB + objetos soltos 132,9 MiB). Somando só build/caches/venvs/node_modules locais, são **mais de 6 GB** que podem ser limpos hoje (com custo de rebuild). Isso **não** afeta o usuário final, mas afeta tempo de backup, clone, indexação de IDE/agentes de IA e CI.
2. **O app mobile gasta rede, bateria e CPU principalmente por polling e GPS contínuo.** Encontrados **32 `Timer.periodic`** (vários rodando ao mesmo tempo em telas diferentes: 4 s, 5 s, 10 s, 15 s, 20 s, 25 s, 1 min) e, no GPS, um **avanço parcial** em 13/12: o novo `GpsTrackingService` unificou as assinaturas nativas (de ≥4 pontos para **1** `getPositionStream`), mas os pedidos continuam com `LocationAccuracy.high` + **`distanceFilter: 0`** (5 ocorrências) e a combinação de settings toma o pior caso de todos — a **taxa de eventos não caiu**. É o maior desperdício de runtime/bateria do produto.
3. **O backend é um monolito Cloudflare único muito grande.** Medido no dry-run: **2.081 KiB de upload / 413 KiB gzip** num único `worker.ts` de 17.585 linhas que importa **todos** os handlers (admin, pagamentos, loja, social, AWS liveness…). Isso eleva cold start e memória por invocação, e dificulta cache granular. Somam-se um cron `* * * * *` (a cada minuto, 1.440 execuções/dia por ambiente) e 1.069 `SELECT`s com cache quase sempre `no-store`, inclusive para dados públicos repetidos.

**Ganhos estimados se as correções P0 forem aplicadas (faixas, a validar):**

| Frente | Ganho estimado |
|---|---|
| Trocar polling por push (WebSocket já existe) + backoff + pausar em background | **−70% a −95%** de requisições periódicas nas telas afetadas |
| GPS com filtro de distância, precisão adaptativa e stream única | **−50% a −85%** de eventos de localização; bateria do GPS **−30% a −60%** parado/lento |
| Dividir o Worker em entrypoints por domínio / lazy-load de SDKs pesados | **−25% a −45%** no script gzip de cada rota; cold start **−20% a −40%** |
| Cache de borda (edge) para catálogo/layout público + projeção de colunas | **−30% a −70%** de leituras D1 nesses endpoints; latência −40% a −80% em cache hit |
| Cron de manutenção 1 min → 5 min (ou orientado a evento) | **−80%** de invocações agendadas (1.440 → 288/dia) |
| Limpeza de build/caches/backups no `lib/` e no repo | **−5 a −6 GB** de disco local; −133 MiB de objetos soltos no Git após `gc` |
| Scraper HTTP-first (navegador só como fallback) | **−50% a −80%** de CPU/RAM e tempo nas páginas que não exigem JS |

Pontos que **já estão bons** e não devem ser contados duas vezes como "melhoria nova": `OptimizedNetworkImage` com `cacheWidth` em dezenas de telas, variantes de imagem WebP com cache de borda no backend (`backend/src/lib/imageVariants.ts`), 351 `LIMIT`s e 174 `CREATE INDEX` no SQL, 96 `Promise.all`, 124 `dispose()` no Flutter, chunk lazy do mapa no frontend (152 KB separados).

---

## 2. Inventário medido (base do relatório)

| Área | Código | Tamanho em disco (sem build) | Observação |
|---|---|---|---|
| `app_flutter/lib` | 266 arquivos Dart, **130.422 LOC** (14/12; eram 265 / 129.151 em 12/12) | 373 MB em `app_flutter` (com assets, sem build) | Arquivos gigantes: `provider_store_dashboard_screen.dart` 10.017 linhas, `provider_home.dart` **6.719**, `client_home.dart` **5.372**, `storefront_pages.dart` 4.586 |
| `backend/src` | 230 arquivos TS, **122.307 LOC** (14/12) | 201 MB em `backend` (com dados/imagens) | `worker.ts` sozinho: 17.585 linhas / 657 KB. Testes representam ~1/3 disso (`worker.test.ts` 9.679 linhas) |
| `frontend/src` | 129 arquivos, **17.886 LOC** | 1,4 MB fonte; `dist` 708 KB | `index.css` 2.721 linhas num arquivo só. JS principal 409 KB (gzip 119 KB) |
| `places_scraper` | ~20 scripts próprios | 17,3 MB + venv 122 MB | Selenium/Chrome real em `scrape_tripadvisor.py` |
| `backend-go` | 4 arquivos Go, 296 LOC | ~0 | Esqueleto paralelo não usado em produção |
| Raiz | 32 `.md` de plano + scrapers avulsos | `swiftly` 73 MB + tarball 29 MB, `backend_start.log` 13 MB | Custo é de contexto/manutenção, não de runtime |
| Git | 3.030 arquivos rastreados | `.git` 352 MB (14/12) | Pack 213 MB + soltos **132,9 MiB** (lixo detectado pelo Git) |
| Build local | — | `app_flutter/build` **3,8 GB** (14/12; eram 4,9 GB), `.dart_tool` 881 MB, `node_modules` 789 MB (raiz) + 115 MB (frontend) | APK debug universal (todas as ABIs) = **344 MB** no build de 13/12 (eram 383 MB) — continua **não** sendo release |

Contagens de padrões (grep no código-fonte, excluindo build/venv):

- **Flutter (14/12):** 32 `Timer.periodic` (inalterado), 1.249 `setState(`, 565 `Column(`, apenas 20 `ListView.builder`, 31 `Image.network(` diretos, 6 `NetworkImage(`, 1 uso direto de `CachedNetworkImage` (o wrapper `OptimizedNetworkImage` é o caminho principal), 26 `AnimationController`, 17 `StreamSubscription`, **1** uso de `compute`/`Isolate`, 44 dependências no `pubspec.yaml`. GPS: **1** chamada nativa a `getPositionStream` (centralizada), mas 5 `distanceFilter: 0`, 8 `LocationAccuracy.high`, 2 `bestForNavigation`; sensores: 0 giroscópio/`userAccelerometer`/`ambient_light`/`flutter_compass`.
- **Backend TS:** 1.069 `SELECT`, 1.221 `.prepare(`, 63 `SELECT *`, 456 `fetch(`, 191 `console.*` (97 só no `worker.ts`), 351 `LIMIT`, 41 `.all()` do D1, 96 `Promise.all`, 7 `setInterval` (stack legado Node).
- **Frontend:** 5 `setInterval`, 69 `useEffect`, CSS de 92 KB (gzip 16,6 KB).
- **SQL:** 209 arquivos de migration somando `cloudflare_migrations/` + `migrations/` + `prisma/migrations/`; 174 `CREATE INDEX`.

---

## 3. App Flutter (passageiro, prestador, entregador, loja)

### 3.1 [CRÍTICO] Polling excessivo e timers simultâneos — rede, bateria, CPU e custo de backend

Timers encontrados (amostra, com intervalo e impacto):

| Onde | Intervalo | O que faz | Custo |
|---|---|---|---|
| `lib/screens/client/ride_status.dart:142` | **5 s** | `_refreshRide()` | 720 req/h por tela aberta |
| `lib/screens/client/mercado_pago_card_screens.dart:513` | **4 s** | status de pagamento Point | 900 req/h enquanto aguarda (tem teto por contagem, mas ainda é agressivo) |
| `lib/screens/provider/provider_point_charge.dart:310` e `provider_store_dashboard_screen.dart:1398` | **4 s** | polling de cobrança Point | idem |
| `lib/widgets/storefront_pages.dart:4312` | 10 s | status do pedido | 360 req/h |
| `lib/screens/client/client_home.dart:361` | 15 s | motoristas próximos | 240 req/h |
| `lib/screens/provider/provider_home.dart:755` | 15 s | refresh geral do prestador | 240 req/h |
| `lib/screens/delivery_driver/delivery_driver_home_screen.dart:104` | 15 s + localização 20 s | convites/entregas + GPS | ~420 req/h somados |
| `lib/widgets/client_section_navigation_bar.dart:136`, `client_home.dart:3631` | 20 s | tracking do pedido/viagem | 180 req/h |
| `lib/services/ws_service.dart:97` | 20 s | heartbeat `ping` do WebSocket | baixo por si, mas soma com os polls acima |
| `lib/screens/shared/conversation_screen.dart:441,450` | interval variável + presença 25 s | recarregar conversa + presença | duplica o que o WS de chat já poderia empurrar |
| `lib/widgets/store_directory_card.dart:70` | 1 min **por card** | `setState` para atualizar relógio de abertura | 1 timer por item da lista = N timers + N rebuilds/min |
| `main.dart:937` | 1 min | refresh de aparência | aceitável, mas não pausa em background |

Problemas estruturais:

1. **Polling onde já existe push.** O app já tem `ws_service.dart` com WebSocket, heartbeat e fila de localização. Cada tela que faz polling próprio ignora o canal push e gera requisição HTTP idêntica à que o servidor já poderia empurrar. É o desperdício mais simples de eliminar.
2. **Timers não pausam de forma consistente.** O `location_provider.dart` verifica `AppLifecycleState.resumed` para um timer, mas os timers de tela (status, tracking, conversa) em geral **não** verificam lifecycle nem visibilidade (`visibility_detector` está nas dependências, mas o uso é pontual). Tela em background continua acordando a CPU e a rede.
3. **Sem backoff.** Todos repetem no mesmo intervalo para sempre, inclusive com erro de rede (retry storm quando o servidor cai: todos os clientes passam a bater de 4 em 4 s).
4. **Timers por item.** `store_directory_card.dart` cria 1 timer/1 min **por card** exibido. Com 30 lojas na lista: 30 timers e 30 `setState`/min para desenhar o mesmo relógio. Um único ticker compartilhado resolveria.

**Modificações e taxa de melhoria:**

| # | Modificação | Esforço | Taxa estimada | Como validar |
|---|---|---|---|---|
| F1 | Status de viagem/pedido/pagamento via WebSocket (evento já publicado pelo backend) + fallback de segurança silencioso a cada 60 s, com backoff exponencial em erro (4s→8s→15s→30s→60s) | Médio | **−83% a −92%** de requisições de status (720/h → 60/h no fallback; ~0 no caminho push). Fórmula: `1 − 60/720 = 91,7%` | Contar hits por rota no Cloudflare Analytics antes/depois; log de intervalos no app |
| F2 | Pausar todos os `Timer.periodic` de tela em `AppLifecycleState.paused/inactive` e quando a rota não está visível; retomar com 1 refresh imediato | Baixo | proporcional ao tempo em background. Se 30% do uso for background: **−30%** das requisições/ciclos dessas telas. Estimativa conservadora: **−15% a −40%** | Instrumentar contador de execuções de timer por estado do app |
| F3 | `store_directory_card`: substituir timer por card por **1 ticker global** (ou `ValueNotifier` de minuto) ouvido pelos cards | Baixo | timers por lista: **N → 1** (−97% com 30 itens); rebuilds −97% nesse componente | Contar `Timer` ativos no DevTools |
| F4 | Coordenador único de refresh (1 scheduler que agenda 1 wakeup para o menor prazo entre todas as telas ativas) em vez de 32 timers independentes | Médio | −50% a −80% de acordes de CPU em uso real (telas compartilham o mesmo tick) | DevTools Timeline: eventos de timer |
| F5 | Pagamento Point: webhook como fonte primária (callback já existe no backend), polling só como rede de segurança com backoff a partir de 8 s | Baixo/Médio | **−60% a −75%** de polls de pagamento (4 s → média ~11 s com backoff); latência de confirmação percebida ≈ 0, pois o push chega pelo webhook | Medir tempo até confirmação em sandbox antes/depois |

**Risco:** baixo-médio. O risco é latência perceived se o push falhar; por isso o fallback com backoff é obrigatório, não opcional.

### 3.2 [CRÍTICO] GPS contínuo e precisão máxima — bateria (atualizado em 14/12: stream centralizada, filtros não)

**Atualização 14/12 — o que mudou:** existe um `lib/services/gps_tracking_service.dart` (302 linhas, ainda **não comitado**) com `GpsTrackingService.shared`: uma única assinatura nativa (`Geolocator.getPositionStream`, linha 161), `watch()` com fan-out para múltiplos ouvintes, reconfiguração automática ao mudar o conjunto de pedidos e deduplicação de `getCurrentPosition` em voo. Consumidores migrados: `location_provider.dart:762`, `provider_home.dart:3163`, `ride_radar_screen.dart:752`, `passenger_pickup_guidance_map.dart:169` (e pedidos pontuais via `getCurrentPosition` em conversa, entrega e social). O item F6 está, portanto, **parcialmente implementado** — assinaturas nativas caíram de ≥4 para 1.

**O que NÃO mudou (e por que o ganho de bateria ainda não veio):** `_combinedSettings()` (`gps_tracking_service.dart:185-197`) combina os pedidos tomando a **menor** `distanceFilter` e a **maior** precisão entre todos os consumidores. Como o `location_provider` continua pedindo `accuracy: high, distanceFilter: 0` (linhas 783-815) e o radar pede `bestForNavigation` com filtro de 2 m (`ride_radar_screen.dart:747-750`), a stream nativa única opera no pior caso para todo mundo. Centralizar sem elevar os filtros dos pedidos apenas troca “N desperdícios” por “1 desperdício compartilhado”. Faltam F7 (elevar `distanceFilter`/precisão adaptativa **nos pedidos de cada tela**) e F8 (throttle de upload).

Evidências (settings dos pedidos individuais, estado em 14/12):

- `lib/providers/location_provider.dart:433-436` e `:783-815`: `LocationSettings(accuracy: high, distanceFilter: 0)` em foreground e background — ou seja, **todo** ponto que o sensor entrega vira evento, sem filtro de distância, com precisão de navegação. São estes pedidos que “puxam” a combinação para o pior caso.
- `lib/screens/client/ride_radar_screen.dart:747-750`: `accuracy: bestForNavigation, distanceFilter: 2` — precisão máxima de GPS.
- `lib/screens/provider/provider_home.dart:3164-3167`: pedido próprio (`high`, filtro 3 m) — agora via `watch()` central, mas o **timer** de localização de 15–20 s em paralelo **continua** (`provider_home.dart:767-777`, com guarda que retorna cedo se a stream estiver ativa).
- `lib/widgets/passenger_pickup_guidance_map.dart:35-38`: pedido próprio (`high`, filtro 10 m), também via `watch()` central.
- `client_home.dart`: captura de localização do passageiro por timer de 15 s **em paralelo** ao stream (linhas ~3775-3789 na numeração de 14/12).
- `delivery_driver_home_screen.dart:106-160`: timers próprios de refresh (15 s) e localização (20 s) + stream de simulação.

Ou seja: em uma viagem ativa havia 2–3 assinaturas de GPS pedindo precisão alta, cada uma acordando o sensor e gerando upload; hoje há **1 assinatura nativa**, mas operando com os mesmos parâmetros extremos. GPS em `high/bestForNavigation` é um dos maiores consumidores de bateria em apps de mobilidade — geralmente 2 a 4× o consumo de `medium` com filtro.

**Modificações e taxa de melhoria:**

| # | Modificação | Esforço | Taxa estimada | Como validar |
|---|---|---|---|---|
| F6 | **Stream única** de localização — ✅ **parcialmente feito em 13/12**: `GpsTrackingService.watch()` com 1 assinatura nativa e 4 consumidores migrados. Falta elevar os filtros dos pedidos (F7) para o ganho aparecer | Médio | assinaturas nativas ≥4 → 1 já obtido; eventos/bateria só caem com F7+F8 (**−50% a −85%**) | `adb shell dumpsys batterystats`, contar listeners no provider |
| F7 | `distanceFilter: 0` → **10–25 m** em viagem ativa; **50–100 m** ou só timer em tela ociosa; `accuracy: high` só em viagem ativa, `medium` no idle/busca | Baixo (config) | eventos de posição **−50% a −85%** quando parado/lento (fórmula: parado, filtro 25 m corta quase todos os pontos; em movimento rápido cai menos). Bateria do GPS: **−30% a −60%** | Battery Historian / DevTools; contar pontos/min gravados |
| F8 | Upload de localização **throttled**: só envia se moveu ≥ 25 m **ou** ≥ 10–15 s se passaram (o que ocorrer por último), com batch quando volta a ter rede | Baixo/Médio | mensagens de localização **−60% a −90%** vs. stream cru | Contar mensagens `location` no backend/D1 |
| F9 | Parar GPS de alta precisão quando a tela de tracking não está visível (ex.: passageiro acompanhando só pelo resumo) | Baixo | proporcional ao tempo oculto; somado a F2: **−15% a −40%** adicionais | Idem F2 |

**Risco:** médio. Filtro/precisão menores degradam ETA e posicionamento do marcador. Mitigar com perfil adaptativo: `bestForNavigation` só nos últimos ~500 m / durante navegação do motorista; `high` em viagem; `medium` fora dela. Medir qualidade (erro de GPS) antes de generalizar.

### 3.3 [ALTO] Rebuilds e arquivos gigantes — CPU de UI, jank de scroll e tempo de compilação

- **1.249 `setState(`** em 266 arquivos (14/12; eram 1.243 em 12/12) e **565 `Column(`** contra apenas **20 `ListView.builder`** (busca por `ListView.builder`/`ListView`) — padrão clássico de listas montadas por inteiro na memória e de `setState` em widget pai que redesenha a tela inteira.
- Arquivos monolíticos: `provider_store_dashboard_screen.dart` (10.017 linhas, 355 KB, 31 classes), `provider_home.dart` (**6.719** em 14/12), `client_home.dart` (**5.372**), `storefront_pages.dart` (4.586, 14 classes). Arquivo grande = build incremental lento, rebuild amplo, dificuldade de `const` e de `RepaintBoundary`.
- `main.dart.bak` (1.171 linhas) e `main_orig.dart` (1.006 linhas) estão **dentro de `lib/`**: o analisador do Dart/IDE varre e analisa esses arquivos mortos a cada `flutter analyze`/build, gerando custo de ferramenta sem nenhum ganho. Idem pastas `lib_kite_backup/` e `test_kite_backup/` na cópia local.
- 26 `AnimationController` e 17 `StreamSubscription` (14/12) exigem auditoria de `dispose` (há 124 `dispose()` definidos — cobertura boa, mas não total; controller não descartado = memória retida e ticker rodando).

**Modificações e taxa de melhoria:**

| # | Modificação | Esforço | Taxa estimada |
|---|---|---|---|
| F10 | Converter listas longas para `ListView.builder`/`SliverList.builder` com `itemExtent`/cacheExtent controlado; paginação já existente no backend deve ser consumida em páginas (não carregar tudo) | Médio | memória de listas longas **−70% a −95%** (só itens visíveis + cache); jank de scroll cai junto. Validar com DevTools Memory |
| F11 | Quebrar os 5 arquivos gigantes em widgets por seção (`part` ou novos arquivos) com `const` onde couber; `setState` localizado no widget folha em vez da página | Alto | rebuilds por interação típica **−30% a −70%** nas telas de loja/prestador; tempo de build incremental **−20% a −40%**. Validar com DevTools Performance (contar builds) |
| F12 | Mover/remover `main.dart.bak`, `main_orig.dart`, `lib_kite_backup/`, `test_kite_backup/` de dentro de `lib/`/`test/` (arquivar fora do pacote) | Trivial | `flutter analyze` e indexação de IDE **−10% a −25%** de tempo; zero risco de runtime (não são compilados no app) |
| F13 | `RepaintBoundary` em volta de mapas e cards animados; evitar `Opacity`/`ClipRRect`+shadow empilhados em itens de lista (48 ocorrências de `Opacity/ClipRRect/BackdropFilter`) | Baixo/Médio | quadros perdidos em scroll com mapa **−30% a −60%** nas telas medidas. Validar com Timeline/Performance overlay |

### 3.4 [MÉDIO] Imagens — já bem tratadas, com resíduos

**Já bom (não regredir):** wrapper `OptimizedNetworkImage` usando `CachedNetworkImageProvider`, `cacheWidth` proporcional ao tamanho de exibição × DPR em dezenas de pontos, variantes WebP sob demanda com cache de borda no backend. Isso já corta a maior parte do desperdício clássico (baixar imagem de 2.000 px para um thumb de 80 px).

Resíduos:

- **31 `Image.network(` diretos** e 6 `NetworkImage(` fora do wrapper: contornam cache de disco/memória padronizado, sem `cacheWidth` garantido. Cada uso recorrente volta a baixar/decodificar.
- Assets embarcados declarados no `pubspec.yaml` somam ~5 MB, dos quais **`assets/icon/icone2/` inteiro (139 arquivos, ~2,9 MB)** é declarado como diretório — tudo que está na pasta vai para o APK, inclusive ícones não referenciados e variantes em PNG/WebP duplicadas. `assets/map_markers/` (6 arquivos, 1,7 MB) inclui `car.png` (986 KB) **e** `car.webp`, `motorcycle.png` (708 KB) **e** `motorcycle.webp` — duplicação PNG+WebP do mesmo desenho.
- As capas em `assets/capa/*.webp` declaradas são pequenas (5–48 KB cada) — bom. Os `.jpg` originais de 1,6–4,5 MB na mesma pasta **não** estão declarados, então não entram no APK; só ocupam disco/confundem a manutenção. Manter originais fora do repo ou em pasta separada.

| # | Modificação | Esforço | Taxa estimada |
|---|---|---|---|
| F14 | Migrar os 31 `Image.network(` para `OptimizedNetworkImage` com `cacheWidth` | Baixo | downloads repetidos dessas imagens **−70% a −100%** em revisitas (cache de disco); decodificação em miniatura −50% a −80%. Validar contando requisições de imagem |
| F15 | Declarar em `icone2/` e `map_markers/` **somente os arquivos referenciados**; remover PNG onde já existe WebP equivalente | Baixo | −2,5 a −4 MB no payload de assets (**−50% a −80%** dessa pasta). Impacto no APK total: pequeno em % (~1–3%), mas é ganho certo e de graça |
| F16 | Não declarar pasta inteira; listar arquivo a arquivo no `pubspec.yaml` | Trivial | impede regressão silenciosa de tamanho a cada arquivo novo na pasta |

### 3.5 [MÉDIO] APK/tamanho da distribuição e dependências

- 44 dependências diretas, incluindo **três** bibliotecas de mapa (`mapbox_maps_flutter`, `flutter_map` + `latlong2` para fallback web), `font_awesome_flutter` (fonte completa de ícones quando poucos são usados), `flutter_svg`, `skeletonizer`, `visibility_detector`, sensores (`sensors_plus`, `proximity_sensor`, `flutter_device_compass`), `camera` + `image` + `image_picker` + `file_picker`, áudio (`just_audio`, `record`, `video_player`), `webview_flutter` + `_android`, `flutter_stripe` + `_web`, Firebase (core+messaging) + `flutter_local_notifications`.
- O APK debug local (344 MB no build de 13/12; 383 MB em 12/12 — universal, todas as ABIs, sem ofuscação) **não** representa release; a queda entre builds não é ganho de otimização. Release com split por ABI + `--split-debug-info` + `--obfuscate` deve ser medido com `flutter build apk --analyze-size`.
- `compute`/`Isolate` aparece **1 vez** num app que processa imagens (compressão/recorte de foto de loja/produto, `image_editor` de stories). Processamento de imagem na isolate principal trava UI e consome CPU em rajadas.

| # | Modificação | Esforço | Taxa estimada |
|---|---|---|---|
| F17 | Release: split por ABI (`--split-per-abi` ou AAB), `minify/obfuscate`, `tree-shake-icons` (já há ícone custom), remover ABIs não usadas; avaliar AAB como formato de distribuição | Baixo | por-ABI vs universal: **−55% a −70%** no download típico (1 ABI de 3). Ofuscação/minify no código Dart: −5% a −15%. Validar com `--analyze-size` |
| F18 | Auditar dependências não usadas ou substituíveis por ícones SVG próprios (FontAwesome completo → subset), e deixar `flutter_map` só no alvo web (import condicional já é usado para Mapbox) | Médio | −1 a −5 MB no APK dependendo do corte; tempo de build −5% a −15%. Medir por dependência com analyze-size |
| F19 | Mover compressão/redimensionamento de imagem e qualquer JSON grande para `compute()`/Isolate | Baixo/Médio | jank durante processamento **−70% a −100%** (sai da UI isolate); tempo total igual, percepção muito melhor. Validar com Timeline |

### 3.6 [BAIXO] Pontos positivos e cuidados

- `dispose()` em 124 pontos, `precacheImage` pontual, `Future.wait` em 20 pontos (paralelismo correto onde há).
- SharedPreferences com 42 usos: aceitável para flags/sessão; não usar para listas grandes (serialização frequente). Se houver cache de catálogo local, migrar para arquivo/SQLite com limite.
- Sem telemetria de performance (nada de Sentry/Performance): **toda** otimização acima fica sem prova em produção. Adicionar medição mínima (tempo de abertura de tela, tamanho de payload, contagem de polls) é pré-requisito barato para validar as taxas deste relatório.

---

## 4. Backend Cloudflare Worker (produção)

### 4.1 [CRÍTICO] Monolito único de 413 KiB gzip — cold start, memória e cache

Medido (`wrangler deploy --dry-run`, staging): **Total Upload 2.081,14 KiB / gzip 413,07 KiB**, entrypoint único `src/worker.ts` (17.585 linhas) importando estaticamente todos os subsistemas: rotas de loja, pagamentos (Mercado Pago, Pagar.me, Point, Stripe via `lib/stripe*`), chat, dispatch, admin, social, **AWS SDK** (`awsLivenessWorker.ts` importa `@aws-sdk/client-rekognition` e `client-cognito-identity`), Firebase FCM (`lib/fcm.ts` importa `firebase-admin`), etc.

Consequências:

- **Cold start alto:** cada isolate fria faz parse/execução do grafo inteiro, mesmo para um `GET` público de catálogo que não toca em pagamento nem em liveness.
- **Memória por invocação** maior (limite do Workers: 128 MB pago / 10 MB? — plano atual; quanto maior o bundle e os objetos em memória, mais perto do teto em endpoints agregadores).
- **Impossível cachear por domínio:** qualquer mudança invalida o script inteiro.

| # | Modificação | Esforço | Taxa estimada | Como validar |
|---|---|---|---|---|
| B1 | Separar entrypoints por domínio: `worker-public` (catálogo/storefront/layout), `worker-rides` (dispatch/chat/DO), `worker-payments`, `worker-admin`. Compartilhar só `lib/` leve (tipos, geo, validações) | Alto | gzip por rota: **−25% a −45%** (ex.: público sem SDKs de pagamento/AWS/Firebase). Atenção: isto **não** soma os percentuais de cada rota no total do repo — o ganho real é por invocação (cold start/memória daquela rota) | `wrangler deploy --dry-run` por entrypoint; Cloudflare Analytics de cold start p95 |
| B2 | Isolar SDKs pesados atrás de import dinâmico/fronteira de Worker: liveness AWS e Stripe vivem no Worker de pagamentos/verificação, nunca no caminho público | Médio | −100 a −250 KiB gzip removíveis do caminho público (estimativa a confirmar medindo o grafo) | Idem B1 |
| B3 | Remover do grafo do Worker qualquer import de `@prisma/client`, `express`, `ws`, `winston`, `bcrypt` nativo (stack legada Node) e garantir que `lib/*` importado pelo Worker não arraste esses pacotes indiretamente | Médio | elimina MBs de código morto do bundle dev/prod legado; no Worker, −5% a −20% conforme o que hoje vaza | `npx wrangler deploy --dry-run` + analisar `worker.js` gerado procurando strings dos pacotes |

### 4.2 [ALTO] Duas stacks de backend convivendo (risco de custo duplicado e bundle errado)

No mesmo `backend/package.json` coexistem: **Express + Prisma + bcrypt + ws + winston + morgan** (stack Node antiga, `src/app.ts`, `src/routes/*` com Prisma, `src/server.ts` removido no working tree) e **Cloudflare Workers + D1/R2/DO** (stack atual, `src/worker.ts` + `*Worker.ts`). Também há **209 arquivos SQL** em três sistemas de migration (`cloudflare_migrations/`, `migrations/`, `prisma/migrations/`).

Custo: `npm install`/build/teste pagam as duas stacks; tipos e helpers duplicados (`lib/prisma.ts` vs `lib/d1.ts`); risco de corrigir no lugar errado. O `worker.ts` é o entrypoint de produção (wrangler), logo o legado **não** consome CPU em produção — consome tempo de CI, disco e manutenção.

| # | Modificação | Esforço | Taxa estimada |
|---|---|---|---|
| B4 | Congelar e arquivar (fora de `backend/src`) a stack Express/Prisma após confirmar por log que nenhum ambiente a executa; manter **um** sistema de migrations (o do D1) com baseline único | Médio | tempo de `install`+`test`+`typecheck` **−30% a −50%**; `node_modules` do backend cai proporcionalmente. Validar medindo os três comandos |
| B5 | `backend-go/` (296 LOC, esqueleto): arquivar ou adotar oficialmente; não manter terceira stack sem dono | Trivial | elimina custo futuro de contexto (baixo hoje) |

### 4.3 [ALTO] Cron a cada minuto e manutenção global

`backend/wrangler.production.toml`: `crons = ["* * * * *"]` (staging idêntico). O handler `scheduled` chama `processDriverDispatchMaintenance` **global** a cada minuto — varredura completa das filas de dispatch/notificação, mesmo sem nada pendente. 1.440 invocações/dia/ambiente só de cron, cada uma com leituras D1.

No legado Node havia ainda `setInterval` de 10 s (renovar ofertas), 15 s (outbox) e 30 s (reconciliar cobranças Point) — esse padrão **só** é custo se o Node voltar a rodar; no Worker vira cron/DO.

| # | Modificação | Esforço | Taxa estimada |
|---|---|---|---|
| B6 | Cron 1 min → **5 min** para manutenção em lote + **alarme/evento imediato** para expiração crítica (oferta de corrida) via Durable Object `RideRoom`/fila | Baixo/Médio | invocações agendadas **1.440 → 288/dia (−80%)**. Risco: latência de expiração de oferta sobe até ~4 min se não houver alarme — por isso o par evento+cron. Validar com Analytics (invocações `scheduled`) e tempo de expiração observado |
| B7 | Na manutenção, consultar só janelas com trabalho pendente (`WHERE processedAt IS NULL` já existe no padrão de outbox) e usar `LIMIT` em lote (já há `take: 20` no legado) — garantir o mesmo no caminho D1 | Baixo | leituras D1 do cron fora de pico: **−50% a −90%** conforme ociosidade. Medir `rows_read` por invocação do cron |

### 4.4 [ALTO] D1: muitas leituras repetidas, `SELECT *` e ausência de cache para dado público

- 1.069 `SELECT` / 1.221 `prepare(`; respostas quase universalmente `Cache-Control: private, no-store` — correto para dados de usuário/pagamento, **mas também aplicado a catálogo público, layout de telas (`screen_registry`), categorias, preços regionais e storefront**, que são idênticos para milhares de usuários.
- 63 `SELECT *` (ex.: `ImportedPlace`, `RideChatMessage`, `ServiceRequest`): traz colunas largas (JSON de metadados) só para devolver subconjunto — custo de rede interna D1→Worker e de serialização.
- 351 `LIMIT` encontrados: paginação existe em boa parte, mas endpoints agregadores de home/explore tendem a montar payload grande por requisição.
- Lado bom: **174 `CREATE INDEX`** — a base de índices é razoável; o problema é mais de *quantidade de consultas* e *payload*, não de falta de índice. Mesmo assim, toda rota quente merece `EXPLAIN QUERY PLAN`.
- `ctx.waitUntil/`filas: 78 ocorrências — padrão correto já em uso.

| # | Modificação | Esforço | Taxa estimada | Como validar |
|---|---|---|---|---|
| B8 | Cache de borda para leitura pública: `s-maxage` curto (30–300 s) + ETag/`If-None-Match` em catálogo, layout, categorias, preços e perfil público de loja; manter `no-store` em tudo que for do usuário | Médio | leituras D1 desses endpoints **−30% a −70%** (depende da taxa de hit); latência em hit −40% a −80% | Validar com `cf-cache-status` e rows read/D1 Analytics |
| B9 | Substituir `SELECT *` das rotas quentes por projeção de colunas usadas; revisar `ImportedPlace` (metadados JSON) | Baixo | bytes internos por resposta **−20% a −60%** nas rotas afetadas; rows/bytes no D1 sobem junto | Comparar tamanho de resposta e rows read por rota |
| B10 | Auditoria `EXPLAIN QUERY PLAN` nas 10 rotas mais chamadas; índice só onde o plano mostrar `SCAN` | Baixo | por rota corrigida: −30% a −90% de rows examinadas (varia muito; declarar por rota, não global) | Antes/depois do plano de cada query |
| B11 | Eliminar `await` sequencial dentro de loop nas listas (36 arquivos com padrão `for…await`): virar SQL único com `IN`/JOIN ou `Promise.all`/`env.DB.batch()` para leituras independentes | Médio/Alto | latência de endpoints de detalhe/lista: **−20% a −50%** quando hoje há N idas ao D1 sequenciais. Medir por endpoint com timing | `curl -w` + logs de duração por rota |
| B12 | Retenção de dados volumosos: pontos de localização, eventos de corrida, mensagens de chat e logs de auditoria crescem sem limite — política de TTL/arquivamento (ex.: pings de localização > 90 dias agregados/expurgados; particionar por mês) | Médio | crescimento do D1 **−30% a −70%** ao ano (estimativa depende do volume real — **medir o tamanho atual das tabelas antes**). Não aplicar sem plano de recuperação, conforme `AGENTS.md` | `SELECT` de contagem/tamanho por tabela; relatório de crescimento |

### 4.5 [MÉDIO] Chamadas externas, timeouts e logs

- 456 `fetch(` no backend (Mapbox, gateways de pagamento, FCM, AWS). Cada fetch sem `AbortSignal.timeout` pode segurar a invocação até o limite do Workers (CPU/wait). **B13:** timeout explícito curto por dependência (busca Mapbox ~2–3 s, gateway conforme SLA) + cache de geocoding/autocomplete (parcialmente já há `max-age` em `routes/geo.ts`). Estimativa: reduz cauda de latência (p95) **−20% a −50%** nas rotas com dependência externa; ganho de custo indireto (menos invocações longas). Validar com duração p95 por rota.
- Logs: 191 `console.*` no backend (97 no `worker.ts`). Em produção isso vira Workers Logs (custo por volume/retenção) e ruído. **B14:** log estruturado com nível por ambiente (só `error/warn` em prod; `debug` desligado), amostragem em rotas quentes. Estimativa: volume de logs **−50% a −80%**; efeito direto também em latência (I/O de log por invocação).
- **B15 (cadeia completa):** ao aplicar F1/F5 (push no lugar de polling), o backend também economiza: menos invocações = menos CPU, menos rows D1, menos log. Não somar B15 com F1 como ganhos independentes — é o mesmo ganho visto dos dois lados.

### 4.6 [MÉDIO] Imagens no backend — já correto, só fechar os resíduos

- `imageVariants.ts`: exige `w`/`q` válidos (quality allowlist), gera WebP, cacheia no Cache API de borda (`caches.default`) com `waitUntil`. Desenho correto.
- Resíduo: garantir que **todo** payload de lista de loja/produto monte URL com variante (alguns caminhos usam URL original do R2). Estimativa: tráfego de imagens originais **−40% a −70%** nos caminhos hoje sem variante; egresso R2/origin cai junto. Validar por amostragem de URLs nos payloads.
- As cópias locais do catálogo (`backend/data/menu_images/` e `backend/data/menu_images_webp/`) foram removidas após a migração: D1 mantém os URLs das variantes e o Worker serve os bytes do R2. O endpoint legado de filesystem foi removido; os JSONs de mapeamento e scripts de importação foram preservados.

---

## 5. Frontend web admin (`frontend/`)

Estado medido: `dist` total **708 KB** — JS principal **409 KB** (gzip **119 KB**), CSS **93 KB** (gzip **16,6 KB**), `DeliveryMapPicker` **152 KB** em chunk separado (code-split já funcionando para o mapa). `index.html` carrega React (`/src/main.tsx`).

| # | Achado | Impacto | Modificação | Taxa estimada |
|---|---|---|---|---|
| W1 | JS principal único de 409 KB para todas as páginas (admin, lojas, solicitações…), incluindo Leaflet, Stripe e SDK Mercado Pago no grafo inicial | LCP/TTI do painel | Rotas React com `React.lazy`/split por página; Stripe/MP só na tela de pagamento (padrão que o mapa já usa) | JS inicial **−30% a −50%** (409 KB → ~200–280 KB); gzip 119 KB → ~60–85 KB. Validar com `vite build` + Lighthouse |
| W2 | Coexistem **React** (entry real) e um template **Vue** inteiro não usado (`src/views/*.vue`, `src/components/*.vue`, `App.vue`, `main.js`) | Disco, `npm install`, confusão de ferramenta — **não** entra no bundle se não é importado | Remover/arquivar o template Vue | `node_modules`/tempo de install **−5% a −15%**; zero efeito no JS servido |
| W3 | `index.css` monolítico de 2.721 linhas (93 KB) | Parse de CSS em toda página | CSS crítico inline pequeno + resto por rota; Tailwind v4 já gera utilitários — auditar classes não usadas | CSS inicial **−30% a −60%** se houver muito não usado; medir com cobertura do DevTools |
| W4 | 5 `setInterval` + 69 `useEffect` | Polling no painel (atualização de status) | Mesmo remédio do mobile: WebSocket de eventos + fallback com backoff; pausar com aba oculta (`document.visibilitychange`) | Requisições em aba oculta → ~0; polling ativo **−70% a −90%** |
| W5 | Sem evidência de cache longo de assets com hash no `vercel.json`/headers além do padrão da plataforma | Re-download a cada deploy/visita | `Cache-Control: immutable, max-age=31536000` para `/assets/*` com hash; HTML `no-cache` | Transferência repetida de JS/CSS **−50% a −90%** em visitas seguintes |

---

## 6. Scrapers e ferramentas Python

| Arquivo/área | Custo | Detalhe |
|---|---|---|
| `places_scraper/scrape_tripadvisor.py` | **Muito alto** | Selenium com **Chrome real** (headless ou visível p/ CAPTCHA), `time.sleep` aleatórios de 0,5–5 s por passo, backoff exponencial, rotação de UA — cada instância de Chrome consome tipicamente **300 MB–1 GB de RAM** e suga CPU de renderização |
| `places_scraper/enrich.py`, `main.py`, `scraper_headless.py` | Alto | Sleeps de 10–30 s em esperas, `GOOGLE_SLEEP` entre chamadas, grade de varredura da cidade inteira; progresso/ca­che locais já existem (`.scraper_progress.json`, `.rg_geocode_cache.json` — ignorados no Git, correto) |
| Raiz: `drogariaglobo_scraper.py` (987 linhas), `drogariaglobo_pendrive_scraper.py` (662), `universal_scraper.py` (743), `import_*.py` | Médio | Três gerações do mesmo scraper convivendo; cada uma com venv e dependências próprias |
| Ambientes | 508 MB somados | `.venv` 230 MB + `venv` 156 MB + `places_scraper/venv` 122 MB |

| # | Modificação | Taxa estimada |
|---|---|---|
| S1 | **HTTP-first**: tentar `requests`/HTTP com headers antes de abrir navegador; Selenium só para páginas que exigem JS/anti-bot (fração minoritária). Reusar **um** driver/browser para a sessão inteira (hoje o padrão instância-por-tarefa multiplica Chrome) | CPU/RAM **−50% a −80%**, tempo total **−30% a −60%** nas fontes onde HTTP basta. Manter sleeps apenas onde há limite real de taxa (o anti-ban é intencional — não remover sem medir bloqueios) |
| S2 | Concurrency cap = 1 navegador; backoff já existente mantido; checkpoint/resume já existente — só garantir que **toda** fonte salva progresso por item antes de dormir | Tempo perdido em queda **−80% a −100%** (retoma de onde parou em vez de recomeçar) |
| S3 | Unificar os scrapers da raiz em `places_scraper/` (uma venv, um cliente HTTP, um browser manager); arquivar as cópias | Disco **−150 a −250 MB**, manutenção de 1 lugar só |
| S4 | Não rodar scraper em máquina de dev com Chrome visível durante horário de pico de build — custo é da máquina compartilhada | Qualitativo |

---

## 7. Repositório, build e CI (maior ganho imediato, zero risco de produto)

| Item | Medido | Ação | Ganho |
|---|---|---|---|
| `app_flutter/build/` | **3,8 GB** (14/12; eram 4,9 GB) | `flutter clean` ao trocar de branch/ABI; não versionar (já está no `.gitignore` — é só limpeza local); CI com cache de Gradle só do necessário | **−3,8 GB** de disco local (volta no próximo build) |
| `app_flutter/.dart_tool/` | 881 MB | Idem (`flutter clean` remove) | **−881 MB** |
| `node_modules` raiz + frontend | 787 MB + 115 MB | Um workspace só, lockfile único; apagar duplicado que o workspace já hoista | **−100 a −400 MB** típicos (medir após `npm dedupe`/reinstall limpo) |
| Venvs Python | 508 MB (3 ambientes) | Uma venv por projeto com `requirements` enxuto; apagar `.venv` órfã da raiz se ninguém usa | **−150 a −300 MB** |
| `.git` | 352 MB (pack 213 + soltos 132,9 MiB) | `git gc --aggressive --prune=now` (com janela de manutenção; há 1 objeto temporário de lixo) | libera até ~133 MiB de soltos; pack pode cair **−10% a −30%** se houver blobs mortos — medir antes/depois. **Não** usar como rotina |
| Binários na raiz/`backend/` | `swiftly` 73 MB + tarball 29 MB; `backend/dbeaver-ce_*.deb` ~121 MB | Já estão no `.gitignore` (`/swiftly`, `**/*.deb`); só apagar da máquina | **−223 MB** de disco |
| Logs locais | `backend_start.log` 13 MB + `logs/combined.log` 2,5 MB + `backend/logs/*` ~7,8 MB | Rotacionar/limpar; `*.log` já ignorado | **−23 MB** e disco de CI limpo |
| Backups no `lib/` | `main.dart.bak` + `main_orig.dart` = 2.177 linhas analisadas à toa | Mover para fora de `lib/` (F12) | analyze/IDE **−10% a −25%** |
| Três sistemas de migration | 209 arquivos SQL | Baseline único (B4) | Deploys e revisão mais rápidos; risco de drift eliminados |

**CI (se existir pipeline):** cache de pub/Gradle/npm por lockfile, `flutter build appbundle` com `--split-debug-info` guardado como artefato (hoje `native-debug-symbols.zip` de 47 MB aparece no build local), testes com sharding. Estimativa típica de tempo de pipeline: **−20% a −40%** com cache quente; **medir o pipeline atual antes de afirmar**.

---

## 8. Tabela consolidada — modificação → taxa de melhoria estimada

Ordenada por retorno/custo. Percentuais são **na métrica daquela linha**, não no produto inteiro (evitar somá-los).

| ID | Modificação | Área | Métrica afetada | Taxa estimada | Esforço | Risco |
|---|---|---|---|---|---|---|
| F1 | Push (WS) no lugar de polling de status + fallback 60 s com backoff | Mobile+Backend | Requisições de status | **−83% a −92%** | Médio | Baixo |
| F6+F7+F8 | Stream única de GPS + `distanceFilter` 10–25 m + throttle de upload + precisão adaptativa | Mobile | Eventos de localização / bateria GPS | **−50% a −85%** eventos; **−30% a −60%** bateria GPS | Médio | Médio |
| B1+B2 | Worker por domínio + SDKs fora do caminho público | Backend | Bundle gzip por rota / cold start | **−25% a −45%** / **−20% a −40%** | Alto | Médio |
| B8 | Cache de borda + ETag p/ dado público (catálogo/layout/preço) | Backend | Leituras D1 dessas rotas | **−30% a −70%** | Médio | Baixo |
| B6 | Cron 1 min → 5 min + alarme p/ expiração crítica | Backend | Invocações agendadas | **−80%** (1440→288/dia) | Baixo/Médio | Médio* |
| F5 | Webhook como fonte primária de pagamento; polling só fallback c/ backoff | Mobile+Backend | Polls de pagamento | **−60% a −75%** | Baixo/Médio | Baixo |
| W1 | Code-split por rota no admin (lazy Stripe/MP/mapa) | Web | JS inicial | **−30% a −50%** | Médio | Baixo |
| B9 | Projeção de colunas no lugar de `SELECT *` (rotas quentes) | Backend | Bytes/rows internos | **−20% a −60%** por rota | Baixo | Baixo |
| F10 | Listas com builder + paginação consumida em páginas | Mobile | Memória de listas | **−70% a −95%** em listas longas | Médio | Baixo |
| B11 | Tirar N+1 (`await` em loop) via JOIN/`batch()` | Backend | Latência de lista/detalhe | **−20% a −50%** por endpoint | Médio/Alto | Médio |
| F14 | Trocar `Image.network` direto pelo wrapper com cache | Mobile | Downloads repetidos de imagem | **−70% a −100%** em revisita | Baixo | Baixo |
| F17 | Release split-per-ABI/AAB + ofuscação | Mobile | Tamanho de download do app | **−55% a −70%** vs universal | Baixo | Baixo |
| S1 | Scraper HTTP-first, 1 navegador | Python | CPU/RAM/tempo de coleta | **−50% a −80%** CPU/RAM | Médio | Baixo |
| B14 | Logs em prod só warn/error + amostragem | Backend | Volume de Workers Logs | **−50% a −80%** | Baixo | Baixo |
| F2 | Pausar timers em background/invisível | Mobile | Ciclos/requisições ociosas | **−15% a −40%** | Baixo | Baixo |
| F3 | 1 ticker de relógio para todos os cards (era 1/card) | Mobile | Timers/rebuilds por lista | **−97%** nesse componente | Baixo | Baixo |
| F12/B4/W2/S3 | Remover código morto: backups em `lib/`, stack Express/Prisma arquivada, template Vue, scrapers duplicados | Repo | Disco, install, analyze, CI | **−15% a −50%** tempo dessas etapas; **−0,5 a −1 GB** de disco | Baixo/Médio | Baixo |
| — | Limpeza local build/caches/venvs/binários/logs | Repo | Disco da máquina | **−6 a −7 GB** imediato | Trivial | Nenhum (custo de rebuild) |

\* Risco de B6 sem alarme: ofertas demoram até ~5 min para expirar no cron — **não** aplicar o cron de 5 min isolado em rotas com SLA de segundos.

**Efeito combinado realista (não somar os %):** aplicando F1+F2+F5+F6–F8 no mobile e B1+B6+B8 no backend, o sistema como um todo deve ficar com **~60–85% menos tráfego de fundo** (polls + pings de localização em estado estacionário), **~30–60% menos leituras D1** nas rotas públicas/quentes e **~25–45% menos** de bundle/cold-start nas rotas públicas. Em bateria, em tela de viagem ativa o ganho típico vem quase todo de F6–F8 (não há como prometer % de bateria total sem medir no dispositivo).

---

## 9. Roadmap sugerido

**Semana 1 — ganhos certos e baratos (baixo risco)**
1. F3 (ticker único de relógio), F2 (pausar em background), F14 (imagens via wrapper), F15/F16 (assets declarados), F12 (tirar `.bak` de `lib/`).
2. B14 (nível de log em prod), B9 (`SELECT *` nas rotas quentes), W5 (cache imutável de assets do admin).
3. Limpeza de disco local/CI (seção 7) — libera vários GB hoje.

**Semana 2 — os dois grandes**
4. F1+F5 (push de status/pagamento com fallback+backoff) medindo antes/depois no Analytics.
5. ~~F6~~ **feito parcialmente em 13/12** (`GpsTrackingService` com 1 stream nativa): falta F7+F8 — elevar `distanceFilter`/precisão adaptativa **nos pedidos de cada tela** e throttle de upload, com teste de qualidade de posição em viagem real. Sem isso, a stream única continua operando no pior caso (filtro 0 do `location_provider`).

**Semana 3+ — estrutural**
6. B8 (cache público), B6 (cron 5 min + alarme), B11 (N+1) por endpoint, medindo rows/latência.
7. B1/B2/B4 (dividir Worker; arquivar stack legada; migration única) — projeto próprio, com dry-run comparando bundles.
8. W1 (split do admin), F10/F11 (listas e arquivos gigantes), S1 (scraper HTTP-first), B12 (retenção de dados — com backup prévio, conforme `AGENTS.md`).

**Pré-requisito de medição (fazer junto da semana 1):** ligar contagem de polls por tela, pontos de GPS/min, duração p95 por rota do Worker e tamanho de bundle (dry-run) num painel simples. Sem baseline, as taxas acima viram opinião — com baseline, cada item vira uma linha de evidência antes/depois.

---

## 10. Como validar cada família de ganho (comandos/ferramentas)

| Família | Antes/depois |
|---|---|
| Polling/timers (F1–F5, W4) | Cloudflare Analytics: requisições por rota/usuário; contador de execuções de timer no app; DevTools Timeline |
| GPS/bateria (F6–F9) | `adb shell dumpsys batterystats --reset` + Battery Historian; pontos de localização/min no backend; erro médio de GPS em rota conhecida |
| Bundle Worker (B1–B3) | `npx wrangler deploy --dry-run --config backend/wrangler.production.toml` (comparar "Total Upload/gzip"); cold start p95 no Analytics |
| D1/queries (B8–B11) | D1 Analytics (rows read/written); `EXPLAIN QUERY PLAN`; `curl -w "@-"` com `time_total` por rota |
| Cron (B6–B7) | Contagem de invocações `scheduled`/dia; latência de expiração de ofertas |
| Web (W1–W5) | `npm run build` + tamanho dos chunks; Lighthouse; DevTools Coverage (CSS/JS não usado) |
| Mobile UI/APK (F10–F19) | DevTools Performance/Memory; `flutter build apk --analyze-size`; `flutter analyze` cronometrado |
| Scraper (S1–S3) | Tempo e pico de RAM de uma coleta completa antes/depois, mesma fonte e mesmo volume |
| Disco/Git (seção 7) | `du -sh` das pastas e `git count-objects -vH` antes/depois de cada limpeza |

---

## 11. Conclusão

O projeto **não** tem um único vilão: tem (a) um celular que acorda demais — polling de 4–20 s em várias telas ao mesmo tempo e GPS em precisão máxima sem filtro, com várias assinaturas simultâneas; (b) um backend monolítico de 413 KiB gzip com cron de 1 min e pouquíssimo cache de leitura pública; e (c) uma máquina de desenvolvimento afogada em ~7 GB de artefatos. As correções de maior retorno são conhecidas, em grande parte usam infraestrutura que **já existe** (WebSocket/push, variantes de imagem com cache, `batch()`/DO/filas, code-split do mapa) e rendem, em estimativa fundamentada:

- **−70% a −95%** de requisições periódicas de status (push + fallback com backoff);
- **−50% a −85%** de eventos de localização e **−30% a −60%** do consumo de bateria atribuível ao GPS (stream única, filtro e throttle);
- **−25% a −45%** de bundle por rota pública e **−80%** de invocações de cron (Worker dividido, cron sob demanda);
- **−30% a −70%** de leituras D1 nas rotas públicas com cache de borda;
- **−5 a −6 GB** de disco local liberados com limpeza de build/caches (remedição de 14/12) — ganho imediato, sem tocar em produto.

Recomendação final (confirmada na revisão de 14/12/2026, quando apenas F6 estava parcialmente feito): executar a Semana 1 (barata, baixo risco), instrumentar baseline, e só então aplicar os itens estruturais (F1, F7–F8, B1, B8) medindo cada um — é a diferença entre "taxa estimada" e "taxa comprovada" neste relatório.

## 12. Correções do fluxo de cancelamento — 18/12/2026

As três correções solicitadas para o cancelamento foram implementadas na ordem revisada:

1. **Taxa após a chegada:** o Worker agora calcula a taxa configurada em `arrivalFeePercent` quando o passageiro cancela uma corrida em `ARRIVED` e a viagem ainda não está marcada como paga. Quando devida, ela também é registrada como dívida pendente no ledger do motorista. Corridas pagas continuam sem cobrança adicional; a verificação de GPS para cancelamentos antes da chegada foi preservada.
2. **Prévia antes da chegada:** a Home informa que a prévia é condicional ao motorista percorrer o limite configurado, identifica se o cálculo é percentual ou uma taxa fixa e mostra o valor correspondente. Em `ARRIVED`, usa a taxa percentual específica dessa etapa.
3. **Aviso de ausência:** a confirmação de cancelamento na Home passou a usar os tempos configurados para motorista parado/em movimento e o percentual de ausência da política da corrida, em vez de afirmar um prazo fixo de cinco minutos e tarifa integral. Quando aplicável, informa o valor estimado e que a dívida será paga via Pix antes de solicitar outra corrida; corridas já pagas não exibem cobrança adicional.

**Validação executada:**

- `npx vitest run src/worker.test.ts`: **281 testes aprovados**.
- `flutter test test/client_home_ride_request_test.dart`: **13 testes aprovados**.
- `flutter analyze lib/screens/client/client_home.dart test/client_home_ride_request_test.dart`: sem problemas.
- `npx tsc --noEmit -p tsconfig.worker.json`: concluído sem erros.
- ESLint nos dois arquivos do Worker: sem erros; restaram três avisos de variáveis não utilizadas em trechos preexistentes e não relacionados.
- `git diff --check`: sem erros.

Não houve publicação em produção nesta etapa.

## 13. Clareza dos avisos de cancelamento — 18/12/2026

1. **Taxa de ausência:** as confirmações em `ARRIVED` agora explicam que a taxa por ausência só pode ser confirmada se o passageiro mantiver a corrida ativa e não embarcar. Cancelar a corrida agora não é apresentado como gatilho para uma cobrança futura de ausência.
2. **GPS insuficiente:** permanece a decisão de bloquear o cancelamento até haver dados de GPS suficientes. A resposta informa que o cancelamento não foi concluído, a corrida segue ativa, nenhuma taxa foi lançada e o passageiro deve aguardar a atualização do GPS antes de tentar novamente.

**Validação executada:**

- `npx vitest run src/worker.test.ts`: **281 testes aprovados**.
- `npx eslint src/worker.test.ts`: sem erros; `src/worker.ts` foi ignorado pela configuração ESLint.
- `npx tsc --noEmit -p tsconfig.worker.json`: concluído sem erros.
- `npm run build`: dry-run de produção concluído sem erros; não publicou o Worker.
- Teste Flutter focado no texto de cancelamento: aprovado; `flutter analyze` nos dois ecrãs e no teste: sem problemas.
- O arquivo Flutter completo ainda apresenta falhas em três testes de widget não relacionados a esta alteração: encerramento da Home, seleção de destino e recuperação inicial.
- `git diff --check`: sem erros.

Não houve publicação em produção nesta etapa.

## 14. Corrigindo viewport sem altura no início da Home — 18/12/2026

O log mostrava primeiro `Vertical viewport was given unbounded height` no `CustomScrollView` de `ClientStoreDiscoverySection`. Na Home, esse viewport era colocado dentro de outro scroll vertical e ainda recebia o mesmo `ScrollController`, deixando o viewport interno sem limite de altura. Os erros de `RenderBox` e semântica eram consequências dessa falha inicial de layout.

No modo não expandido, o `CustomScrollView` agora calcula sua altura pelo conteúdo, não tenta rolar independentemente e não compartilha o controller do scroll externo. No modo expandido, usa o controller próprio. Isso mantém a rolagem da Home responsável pelo conteúdo da seção e evita viewports verticais aninhados sem constraints.

**Validação executada:**

- `flutter test --concurrency=1 test/client_home_ride_request_test.dart`: **13 testes aprovados**, incluindo os cenários de Home que antes geravam exceções de layout.
- `flutter analyze` nos arquivos alterados: sem erros; permanece um aviso informativo preexistente sobre `cacheExtent` depreciado em `client_explore_screen.dart`.
- `git diff --check`: sem erros.

Não houve publicação em produção nesta etapa.

## 15. Evitando acesso ambíguo ao ScrollController — 18/12/2026

O novo log identifica uma segunda falha: `ScrollController.position` foi acessado enquanto o controller estava conectado a mais de um scroll view. `hasClients` confirma que existe pelo menos um cliente, mas não garante que exista apenas um.

A descoberta agora verifica todas as posições anexadas para detectar quando a seção está perto do fim. A atualização do menu fixo também usa as posições disponíveis, e a restauração da âncora usa o caminho de visibilidade do Flutter quando há múltiplos clientes. Os atalhos da Home para rolar ao topo/fim animam cada posição individualmente.

Foi adicionado um teste de regressão que conecta dois scroll views ao mesmo controller e dispara uma rolagem, reproduzindo a falha reportada.

**Validação executada:**

- Teste de regressão `handles a Home scroll controller attached to multiple views`: aprovado.
- `flutter test --concurrency=1 test/client_home_ride_request_test.dart`: **13 testes aprovados**.
- `flutter analyze` nos arquivos alterados: sem erros; resta a informação de depreciação de `cacheExtent`.
- A execução completa de `client_store_discovery_test.dart` ainda falha em outras verificações de layout/paginação, além do teste de regressão que passou.
- `git diff --check`: sem erros.

Não houve publicação em produção nesta etapa.

## 16. Rolagem consistente e listas longas — 18/12/2026

Foi centralizada a política de rolagem da aplicação em `AppScrollBehavior`, herdando a física nativa do Flutter: Android mantém o movimento de limite do Material e iOS mantém o efeito de retorno. A configuração vale para as telas da aplicação, sem impor uma física uniforme à Web ou às plataformas móveis.

As listagens verticais de profissionais próximos e do histórico de pedidos da loja agora constroem os itens sob demanda. A revisão também confirmou que descoberta, farmácia, entregas, cardápios e listas reordenáveis já usam `ListView.builder`, `ListView.separated` ou slivers preguiçosos. Grades, carrosséis horizontais e a navegação inferior não foram alterados.

**Validação executada:**

- `flutter test --concurrency=1 test/app_scroll_behavior_test.dart test/client_service_professionals_screen_test.dart test/provider_store_dashboard_screen_test.dart`: **17 testes aprovados**.
- `flutter analyze` nos arquivos tocados, exceto `main.dart`: sem problemas. Ao incluir `main.dart`, permanece um aviso preexistente de import não utilizado (`native_client_location_sync_service.dart`).
- O build Web não foi executado, conforme solicitado.
- `git diff --check`: sem erros.

Não houve publicação em produção nesta etapa.

## 17. Aviso dinâmico da taxa por distância — 19/12/2026

O aviso da corrida agora acompanha a distância percorrida pelo motorista, calculada no Worker com a mesma sequência de pontos GPS usada para validar o cancelamento. A API entrega `driverDistanceM` ao passageiro responsável pela corrida; quando os dados ainda não permitem confirmar a distância, a interface não afirma que o cancelamento é grátis.

Antes do limite configurado (500 m na política padrão), o app mostra somente **“Cancelamento grátis”**. Ao atingir o limite, mostra **“Taxa de cancelamento”** e o valor da política da corrida — 50% da tarifa na configuração padrão. O diálogo de confirmação usa a mesma prévia. O estado `ARRIVED` continua seguindo sua política própria.

**Validação executada:**

- `npx vitest run src/worker.test.ts`: **282 testes aprovados**.
- `flutter test test/service_model_test.dart test/client_home_ride_request_test.dart`: **24 testes aprovados**.
- `flutter analyze` nos três arquivos Flutter alterados: sem problemas.
- `npm run typecheck`: concluído sem erros.
- `npm run lint`: sem erros; restaram avisos preexistentes em outros trechos.
- `npm run build`: dry-run de produção concluído sem erros.
- `git diff --check`: sem erros.

O Worker foi publicado posteriormente; detalhes na seção 18.

## 18. Opções de cancelamento e publicação do Worker — 19/12/2026

O modal compartilhado pelas telas da Home e de status mostra a taxa efetiva. Com taxa zero, exibe **“Taxa de cancelamento: R$ 0,00”** e oferece somente cancelar ou voltar. Com taxa positiva, apresenta três ações horizontais: pagar agora (verde), cancelar e pagar depois (azul) ou voltar sem cancelar (vermelho). Se a taxa não puder ser calculada com segurança, o modal não permite cancelar até a cotação estar disponível.

Ao escolher pagar agora, a corrida é cancelada e a tela Pix existente é aberta. A confirmação retorna automaticamente à Home; se o passageiro sair do Pix sem confirmar, a corrida continua cancelada e a taxa permanece pendente. O fluxo de desembarque antecipado durante `IN_PROGRESS` foi preservado.

**Publicação e validação:**

- Worker `uber-backend` publicado com `wrangler.production.toml`, versão `495beb13-8849-40c2-b1b8-690c9c0f9b03`.
- Backup D1 de produção exportado antes do deploy; a lista remota confirmou que não havia migrações pendentes, portanto nenhuma migração foi aplicada.
- `GET /health` retornou `status: ok`; consulta de verificação `SELECT 1` no D1 também passou.
- Wrangler tail conectou ao Worker durante o smoke test; não houve entradas de erro.
- `npx vitest run src`: **1.267 testes aprovados**; `npm run typecheck` sem erros; `npm run lint` sem erros (25 avisos existentes); `npm run build` dry-run de produção concluído.
- Testes Flutter do modal e Pix: **25 aprovados**; análise Flutter sem problemas.
- A interface Flutter não foi publicada como APK/loja; esta publicação abrangeu somente o Worker. Build Web não executado.
