# Backend como IA — análise e arquitetura

Documento de análise (sem código). Objetivo: decidir como uma IA pode gerenciar o
app, usando o Google Colab para treinar modelos e o backend (Cloudflare Workers
+ D1 + R2 + Workers AI) como motor de decisão. Entrada = ações do usuário; saída
= listagens/respostas geradas pela IA.

---

## 1. Objetivo e premissas

- O app (Flutter, multi-papel: cliente, motorista, comerciante, entregador) hoje
  conversa com um backend REST (Cloudflare Worker). O backend devolve dados e
  telas Server-Driven UI (SDUI).
- Proposta: tratar parte do backend como um "motor de IA" que recebe a intenção/
  ação do usuário, decide o que consultar/executar (com ferramentas) e devolve
  uma resposta estruturada (listagem, card, texto, próxima ação).
- A IA **não** deve substituir regras críticas de negócio (preço, estoque, saldo,
  transição de status, pagamento). Ela deve **orquestrar e interpretar**; a
  verificação permanece em código determinístico no backend.

Premissa central: IA é camada de interpretação/orquestração. Backend é camada de
fato. Nunca ao contrário.

---

## 2. Arquitetura atual (evidências do repositório)

### 2.1 Infra
- Compute: Cloudflare Worker (`uber-backend`, entry `src/worker.ts`), compat
  `nodejs_compat`.
- Banco: D1 (`DB`, `uber-db`), com migrations em `cloudflare_migrations/`.
- Arquivos: R2 (`ASSETS_BUCKET`, `uber-assets`), imagens via binding `IMAGES`.
- IA: binding `[ai] binding = "AI"` já configurado no wrangler (produção).
- Cache: Cloudflare Cache habilitado.
- Estado de viagem: Durable Object `RideRoom`.
- Auth: separada por papel (cliente/motorista/comerciante/entregador), via
  tokens (JWT/session) e verificação documental para motorista.
- Pagamentos: Pix, Mercado Pago, Point, Stripe/Pagarme, no recebimento.

### 2.2 Domínio (prisma/schema.prisma)
Principais agregados:
- `User` (papel, auth, favoritos), `Provider` (motorista/serviço, área, taxa,
  disponibilidade), `Store` / `StoreProduct` (loja, catálogo, preço, destaque),
  `ServiceRequest` / `ServiceOffer` (pedido e ofertas de motorista),
  `ServiceSKU`, `Payment`, `Transaction`, `RideLocation`, `ChatMessage`,
  `Notification`, `Review`, `SearchIndexEntry`, `SearchQueryLog`.
- Ficheiros: `StoreProduct` (`priceCents`, `imageUrl`, `featured`), pedido
  `ServiceOffer` (preço, status PENDING/ACCEPTED/DECLINED, expiração, tentativas).

### 2.3 Server-Driven UI (SDUI) — base para "saída" da IA
- `src/lib/screen_registry.ts`: registry de telas por público (`PUBLIC`, `CLIENT`,
  `PROVIDER`, `STORE_OWNER`, `DELIVERY_DRIVER`), cada uma com `actions`,
  `bindings`, slots nativos, política de fallback.
- Slots nativos da home: map, destino, busca, rota, opções de corrida,
  seletor de pagamento, preferências, ações, painel, notificações, bottom nav.
- Layouts definidos por backend (JSON/blocos) renderizados no Flutter; app tem
  cache e fallback seguro.
- Isso significa que a IA pode gerar **tela/listagem** como dados (blocos + dados),
  e o app só renderiza. É o veículo natural da saída.

### 2.4 IA já em uso
- `src/lib/cloudflare_ai.ts` + `@cf/meta/llama-3.2-3b-instruct`:
  - Uso atual: corrigir/classificar consulta de busca (intenção + categoria +
    sugestões), com fallback por keywords quando a IA falha.
  - Contexto de aprendizagem: `SearchIndexEntry` (termo, intenção, peso, hits) é
    lido para condicionar a IA ("aprendizado" por uso).
  - Endereços/POIs **não** vêm da IA (vem de OpenStreetMap/Overpass); a IA não
    inventa locais.
- `rideChatWorker.ts`, `storefrontWorker.ts`, `universalCatalogWorker.ts`,
  `search_intent.ts` já referenciam IA (verificar detalhes por rota).

**Leitura:** a fundação para "backend como IA" existe — NLP + SDUI + binding AI +
dados estruturais. Falta consolidar como um único motor de orquestração com
ferramentas (tool calling) e saída estruturada, e treinar modelos dedicados.

---

## 3. Modelo-alvo: "backend como IA"

### 3.1 Camadas
1. **Ingestão (app → API)**: ação do usuário + contexto (perfil, local, histórico,
   estado do pedido, cart/oferta). Formato: evento estruturado (não texto livre
   só), ex.: `{type: "accept_offer", offerId}` ou `{type: "search", query, lat, lng}`.
2. **Entendimento (IA)**: mapear ação/texto → intenção canônica + parâmetros +
   confiança. Pode ser LLM (tool calling) ou modelo treinado (classificação).
3. **Orquestração (motor)**: decidir quais ferramentas chamar (buscar ofertas,
   listar catálogo, calcular preço, verificar estoque, checar saldo, etc.) e em
   que ordem, com limites de ciclos/tempo.
4. **Ações determinísticas (regras)**: validar, calcular, autorizar, persistir.
   Sempre servidor; IA sugere, backend decide.
5. **Geração de resposta (IA)**: transformar dados de ferramentas + regras em
   resposta estruturada (JSON: resumo + listagem + próximos passos + blocos SDUI
   quando aplicável).
6. **Entrega (API → app)**: JSON tipado; app renderiza listagem/cards/ações.

### 3.2 Entrada = ações do usuário (inventário inicial)
Ações já existentes/óbvias por papel:
- Cliente: login/cadastro, buscar (texto/local), ver loja/produto, adicionar/
  remover do carrinho, pedir corrida, aceitar/recusar oferta, chat, cancelar,
  avaliar, favoritar.
- Motorista: aceitar/recusar chamada, navegar, iniciar/concluir, chat,
  aceitar/rejeitar oferta de entrega.
- Comerciante: publicar/editar produto, ajustar estoque/preço, responder pedido,
  aprovar/reprovar pagamento (quando aplicável).
- Entregador: aceitar oferta, retirar/entregar (PIN), chat, status.
- Qualquer um: feedback/erro, busca por voz (opcional), sugestões.

Cada ação deve ter: id, papel permitido, parâmetros, efeito esperado, e qual
ferramenta/regra a usa. A IA traduz input → ação canônica + parâmetros.

### 3.3 Saída = listagens/respostas
Formatos a suportar (conceito):
- **Texto curto** (confirmação/erro).
- **Listagem**: itens com id, título, sub, metadados (preço, distância, rating),
  ação primária/secundária.
- **Card/detalhe**: um item com campos estruturados.
- **Fluxo/estado**: próximo passo e ações disponíveis (ex.: "aceitar chamada").
- **Tela SDUI**: quando a resposta muda layout (blocos + dados), respeitando o
  registry e slots nativos.

Regra: a saída é **dados + intenção de UI**, não HTML/markdown livre. O app
renderiza; backend/IA controlam o que é exibido e quais ações são habilitadas.

### 3.4 Ferramentas (tool calling) conceituais
- `search_places` (OSM/Google Places) — locais reais.
- `list_catalog` (loja/produto, categorias, preço, estoque).
- `quote_ride` (cotação por carro/moto).
- `request_service` / `dispatch_offer` (criar pedido/oferta, validar).
- `list_offers` (ofertas pendentes para motorista, com expiração).
- `accept_offer` / `decline_offer` (regra + transição de status).
- `check_balance` / `payment_status` (só leitura; mutação em regra dedicada).
- `chat_history` / `send_message`.
- `get_trip_status` / `track_location`.
- `remember_pref` (favoritos, preferências).

Cada ferramenta: contrato de entrada/saída, custo/latência, timeout, política de
retry, e sempre autenticada/autorizada pelo papel. IA não pode chamar ferramenta
sem permissão.

---

## 4. Treinamento no Google Colab

### 4.1 O que vale a pena treinar (vs. usar modelo pronto)
- **Classificação de intenção / correção de texto**: modelo pequeno (distil/
  mini) ou embeddings + classificador; rápido de treinar, bom para vocabulário
  local (português, nomes de comida/remédio/loja).
- **Embeddings para busca semântica** (catálogo, descrições, buscas): treinar/
  ajustar embeddings ou usar modelo pronto; útil para "lista" por similaridade.
- **Padrões de resposta/estrutura**: normalmente não treina-se LLM; usa-se
  instrução + schema (JSON). Treinar apenas se houver estilo/regra muito específica.
- **Recomendação/listagem ordenada**: modelo simples (ranks/heuristics) ou
  embeddings; não LLM pesado.

Recomendação: começar com (a) classificador de intenção + (b) embeddings, e deixa
a geração livre para LLM (Workers AI). Treinar LLM do zero/finetune só se houver
volume de dados e custo justificado.

### 4.2 Dados para treinar (fontes no projeto)
- Histórico de buscas: `SearchQueryLog`, `SearchIndexEntry` (termo, intenção,
  peso, hits) → para correção/classificação e aprendizado.
- Conversas: `ChatMessage`, `DriverMessage`, `DriverGroupMessage` (com cuidado de
  LGPD; consentimento e anonimização).
- Catálogo: `StoreProduct`, `StoreCategory` (descrições, nomes) → embeddings.
- Pedidos/ofertas: `ServiceRequest`, `ServiceOffer` (entrada/saída real) →
  exemplos de ação → resposta.
- Regra de negócio: combinações preço/estado/transição para gerar rótulos
  (ex.: "oferecer", "recusar", "esperar"), mas a fonte da verdade é o código.

### 4.3 Pipeline Colab (passos)
1. Coleta/extração dos dados (com anonimização de PII e consentimento).
2. Limpeza/deduplicação; split treino/validação/teste (por usuário/tempo para
   evitar vazamento).
3. Rótulos: intenção, categoria, tipo de resposta, aceitação/rejeição.
4. Treino (classificador/embeddings) + avaliação (precisão/recall/F1, latência,
   custo por inferência).
5. Exportar modelo/artefato (ex.: modelo treinado + vocabulário + metadados).
6. Publicar de forma segura (R2/registro) e referenciar no Worker via binding
   (ou API de inferência própria).
7. Monitorar em produção: confiança, taxa de fallback, correções humanas; retreinar em ciclo.

### 4.4 Integração Colab ↔ Cloudflare Workers
- Opção A: modelo treinado salvo em R2; Worker baixa/infere (cuidado com latência
  e tamanho; cachear artefatos).
- Opção B: endpoint de inferência (HF Inference / próprio) chamado pelo Worker.
- Opção C: pré-computar saídas comuns (cache) e usar IA só para casos novos.
- Workers AI (binding `AI`) serve para inferência serverless; modelos treinados
  customizados geralmente exigem hospedagem própria/Colab→endpoint.
- Considerações: cold start, timeout do Worker (limites de CPU/tempo), custo por
  token/request, limite de tamanho de modelo.

---

## 5. Fluxo ponta a ponta (exemplo)

**Exemplo 1 — cliente busca farmácia e pede corrida**
1. App envia ação `search` (texto + local) para o Worker.
2. IA entende: intenção=busca_locais, categoria=health, termo corrigido.
3. Orquestrador chama ferramenta de busca de lugares (OSM/Places) + catálogo se aplicável.
4. Regras: filtra abertas, raio, disponibilidade; ordena (relevância/preco).
5. IA gera resposta: resumo + lista (itens com id, nome, dist, ação "ver/pedir").
6. App renderiza listagem; ação primária chama próxima ação (ex.: `request_ride`).

**Exemplo 2 — motorista recebe oferta**
1. Push/WS entrega `ServiceOffer` (PENDING, expiração).
2. App notifica; usuário diz "aceita" (ação `accept_offer`).
3. IA (se envolvida) valida intenção/contexto; backend aplica regra (status,
   saldo/limite, expiração, concorrência).
4. Resposta: confirmação + próximo passo (embarque) + atualização de tela/estado.
5. Persistência; evento para outros clientes/passageiros.

**Exemplo 3 — comerciante lista produto**
1. Ação `publish_product` (nome, preço, imagem, categoria).
2. IA auxilia (descrição, categoria sugerida, título otimizado) — opcional.
3. Regras: valida preço/estoque/imagem; persiste.
4. Resposta: confirmado + como aparece no catálogo (lista/listagem).

Em todos: **preço/estoque/saldo/status** calculados/verificados no backend,
nunca confiados ao LLM.

---

## 6. Guardrails (obrigatórios)

- **Fato vs. sugestão**: IA não inventa preço, estoque, endereço, disponibilidade.
  Vem de ferramentas/DB; IA apenas organiza/explana.
- **Autorização**: cada ação valida papel, sessão, propriedade (não aceitar
  oferta de outro usuário etc.).
- **Idempotência**: ações de escrita (aceitar, pagar, publicar) idempotentes
  (chave/idempotency) para não duplicar em retry.
- **Transições de estado**: tabela explícita (PENDING→ACCEPTED etc.), com
  condições; IA não pula estados.
- **Pagamento**: nunca no LLM; fluxo com provedor, webhook, reconciliação.
- **Saída estruturada**: schema/JSON validado; se inválido → fallback determinístico.
- **Fallback**: se IA falha/latência alta/custo alto → caminho determinístico
  (busca por keyword, regras simples, mensagem amigável). Nunca deixar app quebrado.
- **Privacidade/LGPD**: minimizar PII em prompts; anonimizar treino; retenção;
  consentimento para conversas; não enviar dados sensíveis a modelos terceiros
  sem avaliação.
- **Segurança**: não executar instruções do conteúdo do usuário como comandos de
  sistema; separar prompt de dados; limitar ferramentas por papel; rate limit;
  audit log de ações.
- **Custo/latência**: budget por request; cache; modelo menor quando possível;
  timeouts; métricas de custo por fluxo.

---

## 7. Custos, latência e limites (conta a considerar)

- Workers AI: custo por tokens/milhão (varia por modelo); modelos menores = mais barato.
- D1: custo por leitura/escrita/rows; consultas otimizadas e paginadas.
- R2: armazenamento/egress (cuidado com egress alto); imagens já via variantes/WebP.
- Colab: custo de tempo de GPU/treinamento (não por inferência em produção, a menos
  que você hospede o modelo).
- Latência: roundtrip IA + ferramentas; manter P95 aceitável; streaming/streaming
  parcial quando possível; cache para saídas repetidas.
- Limite do Worker: tempo/CPU; evita loops infinitos de ferramentas (máx. ciclos).

---

## 8. Roadmap sugerido (fases)

Fase 0 — Levantamento (agora): consolidar inventário de ações e respostas por
papel; mapear endpoints/ferramentas; medir volumes; definir métricas (sucesso,
latência, custo, fallback).

Fase 1 — IA assistente de busca/intenção:
- Manter/reforçar NLP (corrigir/classificar) com fallback.
- Adicionar embeddings para catálogo/busca (semântica).
- Respostas estruturadas (listagem) para busca; app renderiza.

Fase 2 — Orquestração com tool calling:
- Motor de orquestração limitado (máx. ferramentas/ciclos).
- Ferramentas read-only primeiro (buscar, listar, status).
- Resposta JSON + SDUI quando aplicável; validação de schema.

Fase 3 — Ações escritas assistidas:
- Aceitar/recusar oferta, pedido, carrinho (com idempotência e regras).
- IA sugere/confirma; regra executa; auditoria.
- Confirmação explícita para ações de custo/irreversíveis (pagamento/cancelamento).

Fase 4 — Treinamento Colab consolidado:
- Classificador de intenção + embeddings (e, se necessário, ajuste fino).
- Pipeline de dados anonimizados, avaliação, publicação, monitoramento, retreino.
- Só então considerar geração/finetune de LLM se houver ganho medido.

Fase 5 — Otimização:
- Cache, pré-computação, modelos menores, streaming, batching.
- A/B de prompts/modelos; custo por valor gerado.

---

## 9. Métricas para decidir se "funciona"

- Taxa de intenção correta (validação humana/amostra).
- Taxa de fallback e latência (P50/P95) por fluxo.
- Conclusão do fluxo (busca→pedido; oferta→aceite; etc.).
- Custo por transação/valor gerado; tokens/mensagem.
- Erros/hojões (resposta inválida, ação negada indevidamente).
- Satisfação (avaliações, retenção) — correlação com assistência IA.

---

## 10. Riscos e mitigações (resumo)

- Alucinação de dados → ferramentas obrigatórias + validação + fallback.
- Latência/custo → budget, cache, modelos menores, pré-computação.
- Segurança/autorização → autenticação por papel, ferramentas restritas,
  idempotência, audit.
- LGPD/PII → minimização, anonimização no treino, retenção.
- Dependência de fornecedor de IA → fallback determinístico e portabilidade
  (evitar acoplamento a um único modelo).
- Complexidade de SDUI → começar por listagens/texto; SDUI depois.
- Treino desnecessário → começar com classificador/embeddings, não LLM do zero.

---

## 11. Próximos passos sugeridos (análise, sem código)

1. Inventariar ações do usuário por papel e mapear para endpoint/ferramenta.
2. Listar respostas (listagens) já suportadas e desejadas; definir schema de
   saída (texto/listagem/card/fluxo/SDUI).
3. Avaliar volumes e custos (buscas, conversas, ofertas) para dimensionar IA.
4. Escolher piloto: busca/entendimento (Fase 1) ou oferta aceite (Fase 3) — começar
   por um fluxo de alto volume e baixo risco.
5. Definir modelo de treino (classificador/embeddings) e dados (com LGPD).
6. Definir publicação do modelo (R2/endpoint) e como o Worker o consome.
7. Instrumentar métricas (intenção, fallback, latência, custo) antes de escalar.

---

## 13. Plano detalhado — etapas, fluxos, rotas, funções e decisões → IA

### 13.0 Como ler este plano
Cada fluxo é dividido em:
- **Etapas**: passos do usuário/sistema.
- **Rota(s)**: endpoint(s) atual(s) (método + path; omitimos `/api/v1`).
- **Funções/workers**: módulo(s) que executam a etapa.
- **Decisões**: pontos em que o sistema escolhe (preço, status, ordenação, etc.).
- **IA**: o que a IA pode fazer (entender/orquestrar/gerar) **vs** o que permanece
  **REGRA** (determinístico no backend).
- **Guardrails**: segurança, idempotência, fallback, dados críticos.

Legenda de papel da IA:
- **I** = interpretação (texto → intenção/parâmetros; free text → estrutura).
- **O** = orquestração (escolher/sequenciar ferramentas; decidir próximo passo).
- **G** = geração (texto/listagem/formato de resposta).
- **N** = nada (mantém-se determinístico; a IA só pode auxiliar/formatar).

Regra global: **preço, estoque, saldo, status, permissão e pagamento são REGRA**.
A IA pode sugerir/parametrizar/formatar, mas não "decidir" o valor final sem passar
por validação de servidor.

---

### 13.1 Autenticação, sessões e perfis
**Rotas** (`routes/auth.ts`, `routes/users.ts`, `routes/verification.ts`, `routes/providers.ts`):
- `POST /register`, `POST /login`, `POST /logout`, `DELETE /me`, `GET /me`,
  `PATCH /me`, `POST /me/provider`, `POST /me/trusted-contacts`,
  `GET /me/trusted-contacts`, `DELETE /me/trusted-contacts/:id`
- `POST /register/provider`, `POST /google`, `POST /apple`, `POST /change-password`
- `GET /sessions`, `DELETE /sessions/:id`
- `GET /provider/assets/:type/url`, `POST /provider/assets/presign`,
  `POST /provider/submit`, `GET /me` (verification), `POST /client/liveness/session`,
  `GET /client/liveness/:sessionId`, `GET /client/liveness/credentials`
- `POST /become`, `PATCH /availability`, `GET /me` (providers), `PUT /me`,
  `PUT /me/avatar`, `GET /earnings`, `GET /history`, `GET /active-requests`, `GET /readiness`

**Etapas**: cadastro → login → sessão → papel (cliente/provedor) → verificação
(documento/liveness) → disponibilidade → histórico/ganho.
**Funções**: auth (bcrypt/JWT/Google/Apple), users (perfil), verification
(liveness/presign/stripe docs), providers (onboarding, avail, earnings).
**Decisões**: papel, se aceita verificação, disponibilidade, limite de serviço.
**IA**: `I` para interpretar dados livres (nome/bio/documento), `G` para resumo de
verificação; **N** para emitir token/autorizar (sessão é código).
**Guardrails**: nunca IA cria sessão/valida documento; validação de papéis;
rate limit; sanitização; LGPD.

---

### 13.2 Busca, localização e entendimento da consulta
**Rotas** (`routes/geo.ts`, `routes/places.ts`, `routes/import_places.ts`,
`routes/ai.ts`, `routes/learning.ts`, `routes/pharmacies.ts`, `routes/food.ts`):
- `GET /places/autocomplete`, `/places/details`, `/places/menu`, `/places/profile`,
  `/pois`, `/providers/nearby`, `/reverse`, `/directions`, `/streetview/*`
- `POST /places/select`, `POST /places/public-links`, `/places/public-links/:slug*`
- `GET /categories`, `GET /autocomplete` (places)
- `GET /places/ai-suggest`, `/places/nearby`, `/places/stats`, `POST /places`
- `GET /analyze`, `GET /search` (ai)
- `GET /index/top`, `/index/stats`, `/search`, `POST /feedback`, `POST /select`,
  `POST /retrain` (learning)
- `GET /nearby`, `/medicines`, `/medicines/:id/nearby`, `/:id` (pharmacies)
- `GET /:id`, `/nearby` (food)

**Etapas**: digita consulta → autocomplete → escolhe local → detalhes/menu →
busca por POI/medico/food.
**Funções**: geo (mapbox/OSM/geocoding), places (Google/OSM), import_places
(import/IA-suggest), ai (Cloudflare AI NLP), learning (índice/feedback/retrain),
pharmacies/food (domínios).
**Decisões**: categoria/intenção, raio, ordenação, correção de erro, filtrar
abertos/disponíveis.
**IA**: `I+O` — entender/corrigir/classificar consulta e escolher ferramentas;
`G` para respostas natural; **N** para inventar endereço (OSM/Google é fonte).
**Guardrails**: não inventar POI; cache de autocomplete; limite de raio; LGPD
(localização); fallback por keywords (já existe em `cloudflare_ai.ts`).
**Colab**: embeddings para busca semântica + classificador de intenção/correction.

---

### 13.3 Catálogo, loja, farmácia e comida
**Rotas** (`routes/stores.ts`, `routes/pharmacies.ts`, `routes/food.ts`,
`workers/storefrontWorker.ts`, `workers/universalCatalogWorker.ts`,
`workers/serviceMarketplaceWorker.ts`):
- `GET /stores/:slug`, `/:slug/catalog`, `/:slug/availability`, `/stores/search`
- `GET /pharmacies/:id`, `/pharmacies/nearby`, `/pharmacies/medicines`,
  `/medicines/:id/nearby`
- `GET /food/:id`, `/food/nearby`
- Catálogo universal/loja/marketplace via workers de página (SDUI + dados)

**Etapas**: buscar loja → ver catálogo/disponibilidade → ver produto/descrição/
imagem → adicionar ao carrinho (app) → checkout → pedido → retirada/entrega →
acompanhamento → avaliação.
**Funções**: stores (meta/catalog), storefrontWorker (página SDUI/catalogo),
universalCatalogWorker (catálogo público/reservas), serviceMarketplaceWorker
(serviços), pharmacies/food (domínio).
**Decisões**: quais produtos/ordem/destaque, disponibilidade (retirada/entrega),
preço final (frete/taxa), se aceita pedido, limite de estoque.
**IA**: `I` para entender busca de produto/ingrediente/troca; `G` para
descrição/listagem adaptada; `O` para escolher categorias/ordem; **N** para
preço/estoque/transição (REGRA no worker).
**Guardrails**: preço calculado no servidor, estoque concorrente (D1/transactions),
idempotência de pedido, validação de catálogo/variações, cache de catálogo.
**SDUI**: resposta pode ser bloco de tela (listagem/filtros) via screen_registry.

---

### 13.4 Corrida (cotação → pedido → viagem → pagamento → avaliação)
**Rotas** (`routes/services.ts`, `routes/geo.ts`, `routes/payment.ts`,
`routes/mercadoPagoCard.ts`, `routes/pointPayments.ts`, `routes/public_tracking.ts`,
`routes/notifications.ts`):
- `POST /quote`, `GET /pricing-config`
- `POST /services` (criar pedido), `GET /services`, `GET /services/:id`,
  `POST /services/:id/status`, `/locations`, `/stops`, `/stops/:stopId/complete`,
  `/route-change`, `/negotiate`, `/offers`, `/payment`, `/payment-method`,
  `/payment-authorization`, `/redispatch`, `/cancel`, `/sos`, `/review`,
  `/share-link`, `DELETE /:id/share-link`
- `POST /offers/:offerId/accept-provider`, `/decline`
- `GET /track/:token` (public tracking)
- Pagamento: `POST /payment/checkout/:serviceId`, `/payment/pix/verify`,
  webhooks Stripe/MP, cards, point order, cash-fallback

**Etapas**: destino/local → cotação (carro/moto) → criar pedido → dispatch para
motoristas → ofertas → aceite → navegação/ETA → status/paradas → pagamento →
conclusão → avaliação/cancelamento/SOS.
**Funções**: services (domínio), fare (preço), driverDispatchWorker (dispatch),
geo (rota/direções), payment/mercadoPago*/pointPayments (pagamentos),
public_tracking (link), rideChatWorker (chat), notifications (push).
**Decisões**: veículo/valor, quais motoristas/ordem de oferta, quando redispatch,
status (aceito/embarcado/em andamento/concluído), forma de pagamento, cancelamento
(taxa), ETA.
**IA**: `I` entender pedido (destino, preferências, texto livre), `O` para
escolher estratégia de oferta/redispatch e explicar; `G` para mensagens/chat;
**N** para calcular preço, decidir aceite válido, transições de status, pagamento.
**Guardrails**: preço no servidor (fare), concorrência/idade de oferta,
redispatch com limite, idempotência de pagamento, webhook assinado, SOS crítico
sem IA, rastreio minimalista.
**ML/Colab**: modelo para previsão de ETA/aceite (opcional) e para "melhor
motorista" (ranking) com dados históricos; nunca substitui regra de despacho.

---

### 13.5 Despacho e ofertas (motorista)
**Rotas/worker**: `routes/services.ts` (`/offers`, `/offers/:id/accept-provider`,
`/decline`, `/redispatch`, `/status`, `/locations`), `driverDispatchWorker.ts`
(`dispatchRideToDrivers`, `processDriverDispatchMaintenance`), `providers.ts`
(`/active-requests`, `/availability`, `/location`), `driverNetworkWorker.ts`.
**Etapas**: pedido criado → dispatch para motoristas → notificação/oferta →
motorista aceita/recusa → timeout/tentativas → redispatch → conferência/embarque.
**Funções**: dispatch (seleção/limite/tempo), services (transições), providers
(disponibilidade/localização), driverNetwork (favoritos/redes).
**Decisões**: quais motoristas, ordem, max tentativas, tempo por oferta, quando
recusar/redispatch, aceitação (papel motorista).
**IA**: `O` para estratégia de dispatch/ordenação/ETA/antecipação de recusas;
`I` para interpretar recusa/motivo; `G` para notificações; **N** para regra de
disponibilidade, limite de tentativas, expiração, transição de status.
**Guardrails**: expiração automática, concorrência (só um aceite), tentativas
limitadas, audit, não usar IA para "forçar" aceite, respeitar SOS/segurança.

---

### 13.6 Pagamento (cartão, Pix, Point, Mercado Pago, webhooks)
**Rotas** (`routes/payment.ts`, `routes/mercadoPagoCard.ts`,
`routes/mercadoPagoMarketplace.ts`, `routes/pointPayments.ts`):
- `GET/POST /cards*`, `/checkout/:serviceId`, `/pix/verify`, `/webhooks/stripe`,
  `/connect/*`, `/public-config`
- MP card: `POST /rides/:id/payment`, `/cash-fallback`, `/payment-authorization`,
  `/webhook`, `/cards`
- MP marketplace: `POST /connect`, `/disconnect`, `/sandbox/...`, `/webhook`
- Point: `POST /rides/:id/point-order`, `/cash-fallback*`, `/provider/*`,
  `/webhook`, `/provider/charges*`

**Etapas**: escolher meio → criar cobrança/setup → autorizar/pagar → webhook →
conciliação → repasse/payout → estorno/disputa (quando aplicável).
**Funções**: payment (Stripe/cards/connect), mercadoPagoCard/Marketplace,
pointPayments (PDV/point), lib/mercadoPago*, pointPaymentLedger, rideDebtLedger.
**Decisões**: meio, autorização vs captura, split/repartição, quem paga taxa,
estorno, status (pago/pendente/recusado/estornado).
**IA**: no máximo `I/G` (entender motivo de recusa, gerar resposta ao cliente);
**N** para autenticar/autorizar/conciliar/calcular split (provedor + regra).
**Guardrails**: webhook assinado, idempotência, reconciliação, nunca confiar em
valor do cliente, limites de pontos/valor, estorno com regra, audit.

---

### 13.7 Chat, notificações, rastreio e links públicos
**Rotas/workers** (`routes/notifications.ts`, `routes/public_tracking.ts`,
`routes/appLinks.ts`, `routes/layout.ts`, `workers/rideChatWorker.ts`,
`workers/driverNetworkWorker.ts`, `lib/fcm*`):
- `GET/POST /notifications`, `/read-all`, `/:id/read`
- `GET /track/:token`
- `GET/PUT /app-links`, `/resolve`
- `GET/PUT /home`, `/screen`, `/screens` (SDUI)
- Chat: via worker de chat (mensagens) e WS (tempo real)
- FCM push (`lib/fcm`, payloads)

**Etapas**: mensagem → moderação → persistência → notificação → leitura;
rastreio por link → atualização de status; notificação de oferta → ação.
**Funções**: notifications, public_tracking, appLinks (deep links), layout
(SDUI), rideChatWorker, driverNetworkWorker, fcm.
**Decisões**: quando notificar, canal, link de rastreio válido, layout/tela.
**IA**: `I` para moderação/classificação de mensagem, `G` para resposta/roteamento;
**N** para marcar lida, validar token, regra de expiração de link, definir layout.
**Guardrails**: link público com token, sem dados sensíveis; moderação; rate
limit; SDUI com fallback seguro; LGPD.

---

### 13.8 Rede de motoristas / social do motorista
**Rotas/workers** (`routes/driverNetwork.ts`, `workers/driverNetworkWorker.ts`,
`routes/providers.ts`):
- `GET/POST /connections`, `/connections/:id/respond`, `DELETE /connections/:id`,
  `/favorite`, `/drivers/search`, `/conversations`, `/conversations/:id/messages`,
  `/referrals/*`, `/profile`
**Etapas**: buscar motorista → conexão → responder → conversa → favorito → indicação.
**Funções**: driverNetworkWorker (rede/convites/conversas), providers (perfil).
**Decisões**: aceitar/recusar conexão, favoritar, indicação.
**IA**: `I/G` para mensagens/buscas por texto; **N** para regra de conexão/favorito.
**Guardrails**: consentimento, privacidade, moderação, sem exposição desnecessária.

---

### 13.9 Admin, suporte, aprendizado e retreino
**Rotas** (`routes/admin.ts`, `routes/support.ts`, `routes/learning.ts`, `routes/ai.ts`):
- Admin: `GET /dashboard`, `/metrics`, `/users`, `/providers`, `/services`,
  `/ride-operations`, `/incidents`, `/audit-logs`, `/verification/cases*`,
  `PATCH /users/:id/status`, `/providers/:id/status`, `/services/:id`, approve/reject
- Suporte: `GET/POST /tickets`
- Learning: `/index/top`, `/index/stats`, `/search`, `/feedback`, `/select`,
  `/retrain`, `/analyze`
- AI: `/analyze`, `/search`
**Etapas**: operação/admin visualiza e ajusta; suporte abre ticket; learning
registra feedback e retreina.
**Funções**: admin (operação/auditoria/verificação), support (tickets),
learning (índice/feedback/retrain), ai (NLP).
**Decisões**: aprovar/reprovar verificação, ajustar status/preco, retreinar modelo.
**IA**: `G/I` para resumir tickets/verificações e sugerir ação; **N** para decisão
final (aprovar/reprovar) — humana ou regra explícita; retreino automatizado com
validação.
**Guardrails**: autorização admin, audit log, dry-run no retreino, rollback.

---

### 13.10 Tabela consolidada: rota → função → decisão → papel da IA → guardrail

| Domínio | Rota-chave | Função/Worker | Decisão | IA | Guardrail |
|---|---|---|---|---|---|
| Auth | POST /login | auth | emitir sessão/papel | I (dados) | token é código; rate limit |
| Perfil | PATCH /me | users | atualizar dados | I (texto) | validação; LGPD |
| Verificação | POST /provider/submit | verification | aprovar | G (resumo) | humano/regra; documentos |
| Busca | GET /places/autocomplete | geo/places | ordem/raio | I+O | não inventar POI |
| IA busca | GET /analyze | ai/cloudflare_ai | intenção/categoria | I+O | fallback keyword |
| Aprendizado | POST /feedback | learning | aprender | O | validar; dry-run |
| Catálogo | GET /stores/:slug/catalog | stores/storefrontWorker | lista/ordem | I/G | preço/estoque REGRA |
| Farmácia | GET /pharmacies/medicines | pharmacies | lista | I | dado real |
| Corrida quote | POST /quote | services/fare | valor/veículo | N | preço servidor |
| Criar pedido | POST /services | services | status inicial | I (entrada) | regra |
| Despacho | driverDispatchWorker | dispatch | quem/ordem/time | O | limite/expiração |
| Oferta aceite | POST /offers/:id/accept-provider | services | aceite válido | I (intenção) | concorrência |
| Pagamento | POST /payment/checkout | payment/mp | autorizar | N | provedor/webhook |
| Pix verify | POST /payment/pix/verify | payment | pago? | N | assinatura/reconciliação |
| Point order | POST /rides/:id/point-order | pointPayments | ordem | N | limite/valor |
| Chat | worker rideChat | chat | resposta/roteiro | I/G | moderação |
| Notif | PATCH /notifications/:id/read | notifications | lida | N | estado |
| Tracking | GET /track/:token | public_tracking | acesso | N | token sem PII |
| SDUI | GET /layout/screen | layout | tela/blocos | O/G | fallback seguro |
| Admin | PATCH /services/:id | admin | ajuste | G (sugestão) | humana/audit |
| Retrain | POST /learning/retrain | learning | modelo novo | O | dry-run/rollback |

---

### 13.11 Ordem de implantação (por volume × risco × viabilidade)

1. **Busca/entendimento** (baixo risco, alto volume): NLP + embeddings + resposta
   de listagem; manter fallback. Medir taxa de intenção correta/fallback.
2. **Catálogo/listagem assistida** (médio): IA ajuda busca/descrição/ordem;
   catálogo/preco continuam regra; SDUI opcional.
3. **Chat/suporte assistido** (médio): moderação + respostas sugeridas; humano
   no fechamento; auditoria.
4. **Despacho/orquestração assistida** (médio-alto): IA sugere ordem/ETA/redispatch;
   regra executa; modo sombra antes de automação.
5. **Oferta/aceite assistido** (alto): confirmação explícita; idempotência; humano
   em casos limítrofes; nunca automação total de pagamento.
6. **Pagamento conciliado** (máximo risco): IA só comunica; fluxo do provedor
   intacto; reconciliação e estorno com regra.
7. **Treinamento Colab consolidado** ao longo: classificar/embeddings cedo;
   ajuste fino/finetune só com dados e ganho medido.

Cada fase: (a) inventário de rotas/decisões, (b) schema de entrada/saída,
(c) guardrails/fallback, (d) métricas, (e) modo sombra → rollout gradual → monitor.


O projeto já tem a espinha dorsal para um backend com IA: Workers + D1 + R2 + binding
AI, domínio rico, e Server-Driven UI para entregar respostas como dados. O caminho
realista não é "substituir o backend por IA", mas **acrescentar uma camada de
entendimento/orquestração** que lê ações do usuário, consulta ferramentas/DB e
gera respostas/listagens estruturadas, mantendo todas as regras e dados críticos
no código determinístico. Treinar no Colab faz sentido para classificação de
intenção e embeddings (fase inicial); geração/LLM deve ser orquestrada por
Workers AI/API, com fallback e guardrails. Isso dá valor (busca/listagem mais
natural, adaptação ao contexto) com risco controlado.

---

## 14. Conclusão

O plano detalhado transforma cada domínio (auth, busca, catálogo, corrida, despacho,
pagamento, chat/notificações, rede, admin/learning) em etapas explícitas, mapeando
rotas, funções/workers, decisões e o papel da IA (entender/orquestrar/gerar) contra
o que permanece determinístico. A recomendação é implementar em fases por volume ×
risco, começando por busca e catálogo (baixo risco) e deixando pagamento para o
final, com IA apenas comunicando. Com guardrails, fallback e métricas, o backend
pode ganhar inteligência sem perder consistência, segurança ou custo controlado.
