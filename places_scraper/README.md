# Google Places Grid Scraper
## `scrape_bulk.py` — varredura em grade de lista de tipos

Varre a cidade em grade 2km procurando **170 tipos** de lugar (alimentação,
varejo, automotiva, beleza/estética, saúde, construção, serviços, lazer…),
definidos em `place_types.txt`.

```bash
./venv/bin/python scrape_bulk.py --city Imperatriz --state MA --dry-run
./venv/bin/python scrape_bulk.py --city Imperatriz --state MA \
    --cell-km 2.0 --max-per-cell 10 --delay 0.5 --yes
./venv/bin/python test_scrape_bulk.py    # 9 testes, sem rede
```

### Onde está a economia

O Google aceita **até 50 `includedTypes` por request**. Em vez de 170 buscas
(uma por tipo), o script agrupa em **4 lotes de 50** e repete por célula:

| Abordagem | Requests | Custo |
|---|---|---|
| 1 request por tipo | 36 × 170 = **6.120** | ~US$ 30,60 |
| Lotes de 50 tipos | 36 × 4 = **144** | **~US$ 0,72** |

Redução de **~97%**. O truque é manter os tipos no parâmetro `includedTypes`
(sku barato `nearby_essentials`) e **não** no texto da busca — textoLivre
dispararia Text Search (US$ 0,035, 7× mais caro).

Outras economias já herdadas do `scraper_headless.py`: bounds em cache (0
geocodes), paginação desligada, dedup por `googlePlaceId` e `seen_ids` entre
células.

### Proteções

- **Validação de tipos antes de gastar.** `validate_types()` aborta se algum
  tipo de `place_types.txt` não existir na tabela oficial — o Google ignoraria
  tipos inválidos em silêncio e você pagaria por eles sem perceber.
- **Agregadores fora.** `point_of_interest`, `establishment` e `food` estão
  excluídos: sem filtro, Nearby devolve qualquer coisa e polui o catálogo.
- **Pre-flight + `BudgetGuard`.** Mesma trava de orçamento do scraper original.
- **`--resume`.** Retoma de `.bulk_state.json` sem repetir célula já feita.
- **`--dry-run`.** Impressão de custo sem nenhuma chamada.
- **`--max-cells N`.** Limita para testar com poucas células antes do lote.

### Learning de tipos recusados

A tabela `includedTypes` do Google é menor do que a documentação sugere: tipos
como `grocery`, `mobile_phone_store`, `bag_shop`, `day_spa`, `landscaping_service`,
`general_contractor` e `credit_union` são respondidos com **HTTP 400
`Unsupported types`** — e o Google **cobra a request mesmo assim**, invalidando
o lote inteiro, não só o tipo culpado.

Para não repetir isso a cada célula, o scraper:

1. Lê `.unsupported_types.json` no início e **retira esses tipos antes de
   qualquer request** (o arquivo é criado no primeiro erro).
2. Faz *parse* do erro 400, memoriza os tipos recusados e reagrupa os lotes.
3. Salva a célula como pendente e pede `--resume`, então a próxima execução
   recomeça sem perder trabalho e **sem pagar de novo** pelo lote inválido.

Resultado atual: **170 tipos → 114 aceitos**, em 3 lotes.

```bash
./venv/bin/python scrape_bulk.py --city Imperatriz --state MA --resume --yes
```

Os tipos recusados permanecem em `place_types.txt` (documentam o que foi
tentado); o filtro acontece em tempo de execução.

### Cadastro em vez de telefone

`--detail-mode essentials` (padrão) grava `id`, nome, endereço, coordenada e
tipo — **sem telefone**. Para telefone/site, use `enrich.py google`, que
consulta cada `googlePlaceId` uma única vez e reaproveita por 30 dias.



Pipeline que preenche `phone`/`website`/`email`/`instagram`/`facebook`/`whatsapp`
em `ImportedPlace`, combinando fontes gratuitas com o Google Places (pago).

```bash
./venv/bin/python enrich.py all        # pipeline completo
./venv/bin/python enrich.py google     # só a etapa paga
./venv/bin/python enrich.py report     # cobertura por campo
./venv/bin/python test_enrich_google.py  # 17 testes, sem rede
```

Etapas: `schema` → `osm` → **`google`** → `search` → `crawl` → `deep` → `wa` → `report`.

### Controle de gasto do Google

O stage `google` só chama a API quando **falta dado** e **o cache caducou**:

| Situação | Consulta a API? |
|---|---|
| Já tem `phone` **e** `website` | não |
| Sem `phone`/`website`, mas consultado há < 30 dias | não |
| Sem `phone`/`website`, nunca consultado (`googleLookupStatus` vazio) | **sim** |
| Sem `phone`/`website`, última consulta > 30 dias | **sim** |

Regras que mantêm o custo baixo:

- `GOOGLE_REFRESH_DAYS` (30) — janela mínima entre re-consultas do mesmo lugar.
- `googleLookupStatus` = `ok` / `empty` / `not_found` — **resposta vazia também conta
  como consultada**, então um lugar sem telefone não gera loop de re-tentativa.
- `googlePlaceId` fica salvo em `ImportedPlace`; lugares já resolvidos pulam o
  `searchText` e vão direto ao `Place Details`.
- `GooglePlaceDetail` guarda a resposta crua (upsert por `placeId`).
- `X-Goog-FieldMask` lista mínima (`GOOGLE_DETAIL_FIELDS`) — cada campo pedido
  é uma unidade cobrada pela API.
- `searchText` usa `locationBias` circular de 100 m e só aceita o match se o
  lugar devolvido estiver a **< 60 m** do ponto do OSM (evita trocar pelo
  estabelecimento da esquina).

`stage_search`/`crawl` (raspagem via DuckDuckGo/Bing) continuam existindo como
fallback para o que o Google não tem, mas rodam **depois** do `google` e só
preenchem campo vazio — a função `upd()` nunca sobrescreve valor existente.



Aplicação Python com interface gráfica (CustomTkinter) para fazer scraping do Google Places API usando grade geográfica (grid 1km) e salvar no PostgreSQL para uso no autocomplete do app.

## Funcionalidades

- 🗺️ **Grade geográfica**: Divide a cidade em células de 1km (configurável)
- 🔍 **Busca por categoria**: Usa Google Places API (New) - NearbySearch
- 💾 **Salva no PostgreSQL**: Insere na tabela `ImportedPlace` (mesmo schema do backend)
- ⏱️ **Rate limiting**: Delay configurável entre requisições
- ⏸️ **Pausar/Retomar/Parar**: Controle total do processo
- 📊 **Progresso em tempo real**: Barra de progresso + estatísticas
- 📝 **Logs detalhados**: Arquivo `scraper.log` + interface

## Pré-requisitos

- Python 3.10+
- PostgreSQL rodando (mesmo banco do backend)
- Google Places API (New) habilitado no Google Cloud Console
- API Key com Places API (New) habilitada

## Instalação

```bash
cd places_scraper
python3 -m venv venv

## Sincronizar todos os datasets da pasta de downloads (qualquer data/horário)

`sync_datasets_to_d1.py` é o caminho oficial para "jogar tudo no D1":

```bash
./venv/bin/python sync_datasets_to_d1.py --dry-run   # mostra o plano (arquivos + colunas novas)
./venv/bin/python sync_datasets_to_d1.py             # aplica
./venv/bin/python sync_datasets_to_d1.py --pattern 'dataset_google-maps-extractor_*.json'
./venv/bin/python sync_datasets_to_d1.py --dir /outra/pasta
```

O que ele faz:

1. Varre a pasta (padrão `~/Downloads`, glob `dataset_*.json`) — qualquer data/horário,
   inclusive arquivos com sufixo `" (1)"` — e lê todos os registros de todos os arquivos;
2. **Cria colunas novas sozinho**: compara os campos dos arquivos com o esquema real da
   tabela (`PRAGMA table_info`) e executa `ALTER TABLE ... ADD COLUMN` para o que faltar.
   Campo novo vira coluna nova com o mesmo nome (listas/objetos viram JSON compacto);
3. **Atualiza o que já existe** e **insere o que é novo** — nada duplica:
   - chave `googlePlaceId` com `ON CONFLICT DO UPDATE`;
   - dedup geográfico (nome sem acento + coordenada, tolerância de 2 m) para quando o
     Google devolve o mesmo lugar com outro `googlePlaceId`;
   - só grava as colunas presentes naquele registro, então um campo ausente não apaga
     o que uma coleta anterior gravou;
4.Ao final, `dedupe_d1_places.py` remove sobras (mesmo nome + coordenada):

```bash
./venv/bin/python dedupe_d1_places.py           # relatório
./venv/bin/python dedupe_d1_places.py --apply   # remove
```

Colunas atuais de `ImportedPlace` (61): as 20 originais do backend + `totalScore`,
`reviewsCount`, `reviewsCountIsZero`, `imagesCount`, `description`, `street`,
`categoryName`, `categoryType`, `imageUrl`, `plusCode`, `plusCodeCompound`, `kgmid`,
`fid`, `cid`, `area`, `timeZone`, `countryName`, `countryCode`, `phoneUnformatted`,
`openingHoursStatus`, `additionalInfo`, `additionalOpeningHours`, `ownerName`,
`ownerId`, `scrapedAt`, `websiteVerifiedAbsent`, `confirmedNo*`, `temporarilyClosed`,
`claimThisBusiness`, `businessProfileId`, `price`, `menu`, entre outras.

## Importar um dataset avulso

`import_dataset_to_d1.py` grava um JSON do crawler do Google Places direto na tabela
`ImportedPlace` do Cloudflare D1, no mesmo contrato do backend
(`backend/migrations/0001_initial_schema.sql`), para alimentar o autocomplete/catálogo
(`/search/catalog`, `/food/nearby` do worker).

```bash
cd places_scraper
./venv/bin/python import_dataset_to_d1.py ~/Downloads/dataset_crawler-google-places_*.json --dry-run
./venv/bin/python import_dataset_to_d1.py ~/Downloads/dataset_crawler-google-places_*.json
```

- Reaproveita `cloudflare_d1.CloudflareD1Store` (mesmo token, lotes e retries).
- `ON CONFLICT("googlePlaceId") DO UPDATE`: rodar de novo atualiza, não duplica.
- Se o mesmo lugar voltar com outro `placeId` (o Google entrega ids diferentes por
  busca), a linha existente é atualizada por nome+coordenada em vez de duplicar.
- `dedupe_d1_places.py` remove sobras do mesmo estabelecimento (mesmo nome normalizado
  + coordenada), mantendo a linha mais completa:

```bash
./venv/bin/python dedupe_d1_places.py           # relatório
./venv/bin/python dedupe_d1_places.py --apply   # remove
```

- Lugares sem `placeId` ganham id derivado estável (`geo:<hash>` de nome+lat+lng).
- `categoryName` (pt-BR) é convertido para os slugs usados pelo backend
  (`bakery`, `restaurant`, `fast_food`, `pharmacy`, `auto_repair`, ...).
- `state` "Maranhão"/"MA" vira "MA"; `cityContext` é inferido do registro
  (`--city-context Imperatriz-MA` fixa o valor).


source venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
# Edite .env com sua API Key e DATABASE_URL
```

## Configuração (.env)

```env
# Google Places API (New) - Habilite "Places API (New)" no Google Cloud Console
# ATENÇÃO: Rotacione a chave se foi exposta!
GOOGLE_PLACES_API_KEY=AIzaSy...

# PostgreSQL - Use a mesma DATABASE_URL do backend
DATABASE_URL=postgresql://user:pass@host:5432/db
```

## Como usar

1. **Execute**: `source venv/bin/activate && python main.py`
2. **Preencha**: API Key, DATABASE_URL, Cidade, Estado
3. **Clique**: "🔍 Obter Limites da Cidade" - busca bounding box via Geocoding API
4. **Selecione**: Categoria (ex: `restaurant`, `pharmacy`, `gym`, `all` para todas)
5. **Ajuste**: Tamanho da célula (1km recomendado), delay (0.2s), max resultados por célula
6. **Clique**: "▶️ Iniciar Scraping"
7. **Acompanhe**: Progresso em tempo real, pausa/retoma se necessário

## Categorias principais (Google Place Types)

| Categoria | Descrição |
|-----------|-----------|
| `restaurant` | Restaurantes |
| `food` | Comida geral |
| `cafe` | Cafeterias |
| `bakery` | Padarias |
| `bar` | Bares |
| `pharmacy` | Farmácias |
| `hospital` | Hospitais |
| `doctor` | Médicos |
| `dentist` | Dentistas |
| `gym` | Academias |
| `beauty_salon` | Salões de beleza |
| `shopping_mall` | Shoppings |
| `store` | Lojas gerais |
| `supermarket` | Supermercados |
| `gas_station` | Postos de gasolina |
| `atm` | Caixas eletrônicos |
| `bank` | Bancos |
| `park` | Parques |
| `museum` | Museus |
| `lodging` | Hotéis/pousadas |
| `all` | Todas as categorias |

## Estrutura do banco (ImportedPlace)

```sql
name, address, neighborhood, city, state, postcode,
lat, lng, category, phone, website, openingHours,
source, cityContext, active, createdAt, updatedAt
```

## Integração com o app (Autocomplete)

Os dados salvos ficam disponíveis na tabela `ImportedPlace`. Para usar no autocomplete do Flutter:

```dart
// Backend: criar rota /places/autocomplete?q=...&city=...
// Busca por nome/category na tabela ImportedPlace
// Retorna: id, name, address, lat, lng, category, distanceKm
```

## Rate Limits e Custos (modo economico)

- **Nearby Essentials** (mask `id,displayName,formattedAddress,location,types`): SKU mais barato.
- **Nearby Full** (com `nationalPhoneNumber,websiteUri,regularOpeningHours,rating`): SKU Enterprise/Pro, multiplas vezes mais caro — usar so com `--detail-mode full --yes`.
- **Text Search**: Enterprise `~$35/1000` — **bloqueado por padrao** (`SCRAPER_ALLOW_TEXT_SEARCH=false`).
- **Geocoding**: pago 1x por cidade (depois fica em `.bounds_cache.json`, R$ 0) ou gratis com `--bounds`.
- **Grade 2km em Imperatriz**: 36 celulas = ~36 reqs/categoria (~US$ 0.18 em Essentials).

## Trava de orcamento (cota gratuita ~US$ 200/mes)

- `economy.py` + `.scraper_budget.json`: conta cada chamada por SKU e **aborta ANTES de gastar** se estourar `SCRAPER_MONTHLY_BUDGET_USD` (default 150), `SCRAPER_MAX_REQUESTS_PER_RUN` (200), `SCRAPER_MAX_CELLS` (200) ou `SCRAPER_MAX_CATEGORIES` (5).
- Pre-flight: toda execucao mostra `reqs estimadas + ~US$` e bloqueia sem gastar nada se passar do teto.
- `--dry-run`: estima grade+custo **sem chamar a API** (R$ 0). Exige `--bounds` ou cache previo.
- `run_all_categories.py`: pula categorias ja feitas (`.scraper_progress.json`), `--only food,pharmacy`, `--dry-run`, `--reset-progress`.
- Exemplos:
  ```bash
  ./venv/bin/python scraper_headless.py --city Imperatriz --state MA --bounds '-5.572119,-5.465800,-47.525374,-47.430214' --dry-run
  ./venv/bin/python run_all_categories.py --only food,pharmacy --dry-run
  ./venv/bin/python run_all_categories.py --only food --bounds '-5.572119,-5.465800,-47.525374,-47.430214'
  ```
- Airbag no Google Cloud: `APIs & Services > Quotas > Places API (New)` (quota diaria baixa) + `Billing > Budgets & alerts` (50%/90%/100% dos $200).

## Dedup real

- Coluna nova `ImportedPlace.googlePlaceId` (UNIQUE, criada via `ensure_schema()` no scraper). Migracao Prisma pendente em `backend/prisma`: adicionar `googlePlaceId String? @unique`.

## Scraper do TripAdvisor (restaurantes e hoteis)

`scrape_tripadvisor.py` raspa **todos** os restaurantes e hoteis de
Imperatriz-MA do TripAdvisor (listagem + detalhe + reviews + fotos +
menu + comodidades) e grava no D1 remoto.

```bash
# Aplica as tabelas novas no D1 (uma vez)
./venv/bin/python tripadvisor_d1.py --apply-migration
./venv/bin/python tripadvisor_d1.py --check

# Teste offline: valida a extracao contra fixtures locais (sem rede)
./venv/bin/python scrape_tripadvisor.py --self-test

# Execucao real
./venv/bin/python scrape_tripadvisor.py --type both --dry-run        # so extrai
./venv/bin/python scrape_tripadvisor.py --type restaurant            # grava no D1
./venv/bin/python scrape_tripadvisor.py --type hotel --resume        # retoma
./venv/bin/python scrape_tripadvisor.py --type restaurant --max-pages 2 --limit 10 --max-reviews 20 --max-photos 30
```

### O que raspa

- **Listagem**: paginacao completa de `Restaurants-g303334` e
  `Hotels-g303334` (offset `-oa30`, `-oa60`, ...).
- **Detalhe**: nome, endereco, telefone, site, coordenadas (meta
  `og:latitude`/`og:longitude` ou JSON-LD), rating, total de
  reviews, faixa de preco, ranking ("#5 de 120 Restaurantes..."),
  cozinhas, horarios, fechamento permanente.
- **Reviews**: todas as paginas (URL determinista `-Reviews-or10-...`),
  com clique nos botoes "More" para o texto completo, autor,
  localizacao, contribuities, data da visita, fotos do review.
- **Fotos**: galeria (`PhotoGallery-...`) com scroll para lazy-load.
- **Menu** (restaurantes): secoes, itens, descricao, preco (R$).
- **Comodidades** (hoteis): por categoria (Internet, Pool, ...).

### Escrita no D1

`tripadvisor_d1.py` grava em 6 tabelas (migration
`backend/migrations/0014_tripadvisor_tables.sql`):

| Tabela | Conteudo |
|---|---|
| `ImportedPlace` | lugar principal (`googlePlaceId = "taf:<id>"`) |
| `TripAdvisorPlace` | detalhes ricos (rating, cozinhas, ranking...) |
| `TripAdvisorReview` | reviews |
| `TripAdvisorPhoto` | fotos |
| `TripAdvisorMenu` | itens de menu |
| `TripAdvisorHotelAmenity` | comodidades |

- Ids deterministicos (`taf:<id>`, `taf:<id>:rev:<reviewId>`):
  reexecucoes **atualizam** em vez de duplicar (upsert).
- `ImportedPlace.id = uuid5` derivado do id TripAdvisor: o FK
  `importedPlaceId` nunca precisa de consulta antes do INSERT.
- Lotes de 50 statements via `D1RestClient` (mesmos limites/retries
  do `cloudflare_d1.py`); fallback um-a-um se um lote falhar.
- Lugares novos aparecem no autocomplete do backend
  (`/api/places/autocomplete`, `cityContext = 'Imperatriz-MA'`).

### Anti-bot (DataDome)

O TripAdvisor usa DataDome. O scraper:

- Chrome real (Selenium) com flags anti-automation, UA rotacionada,
  `navigator.webdriver` sobrescrito via CDP;
- Detecta o desafio (titulo `tripadvisor.com.br`, iframe de CAPTCHA,
  `captcha-delivery.com`) e **espera ate 45s** para o desafio se
  resolver via JS;
- Entre tentativas: **recicla o browser** (fingerprint novo) com
  backoff exponencial;
- Bloqueio persistente: salva o estado e encerra com codigo **2**
  (retome depois com `--resume`, quando o IP esfriar).

Configuracao no `.env`: `TRIPADVISOR_DELAY_MIN/MAX` (3-8s),
`TRIPADVISOR_MAX_RETRIES`, `TRIPADVISOR_HEADLESS`,
`TRIPADVISOR_CHALLENGE_WAIT`.

### Estado e retomada

Progresso em `.ta_state.json` (listagem feita, lugares concluidos,
contadores). `--resume` pula o que ja foi raspado.

## Modo local (`--local`): paginas salvas por voce

O DataDome bloqueia raspagem automatica do IP. Alternativa:
**voce salva as paginas no navegador** (pessoa real, sem
bloqueio) e o scraper processa os arquivos HTML:

```bash
# 1) Listagem salva: extrai o ranking (nome, endereco,
#    coordenada, rating, #posicao) e GRAVA no D1
./venv/bin/python scrape_tripadvisor.py --local \
    "/home/irismar/Downloads/OS 10 MELHORES hotéis_ Imperatriz 2026 (com preços).html"

# 2) Apos gravar a listagem, o scraper imprime as URLs de
#    detalhe e salva em .ta_listing_urls.txt. Abra cada uma
#    no navegador e salve a pagina (Ctrl+S).

# 3) Passe as paginas de detalhe: completa telefone, site,
#    reviews, fotos, amenidades (upsert no mesmo registro)
./venv/bin/python scrape_tripadvisor.py --local \
    ~/Downloads/Hotel_Tropical*.html \
    ~/Downloads/Pousada_Ponta_Do_Sol*.html
```

- Listagens: o JSON-LD `ItemList` do "OS 10 MELHORES" tem
  nome, endereco, lat/lng, rating, total de reviews e
  posicao do ranking — dados suficientes para o lugar ja
  aparecer no autocomplete.
- Detalhes: a mesma extracao do modo ao vivo, sobre o
  arquivo salvo (sem rede, sem bloqueio).
- So lugares de Imperatriz (geocode `g303334`) sao
  considerados; recomendacoes de outras cidades sao
  descartadas.
- Reexecucao: upsert — rodar de novo atualiza, nao duplica.

## Backend remoto (Cloudflare D1)

O scraper grava direto no D1 remoto via REST API (`cloudflare_d1.py`), sem depender do PostgreSQL local.

- Destino: `PLACES_STORAGE=cloudflare|postgres|both` no `.env` ou `--storage` nos CLIs (`both` grava nos dois).
- Variáveis: `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_D1_DATABASE_ID`, `CLOUDFLARE_API_TOKEN`.
- Token: crie em <https://dash.cloudflare.com/profile/api-tokens> (Create Token > Custom token > Account > D1 > Edit) e cole em `CLOUDFLARE_API_TOKEN` no `.env`.
- Sem token, o script usa a credencial OAuth do wrangler (temporária, ~1h): renove com `npx wrangler whoami`.
- Dedup: índice único `googlePlaceId` + cache local `(nome, lat, lng)` para registros sem id; reexecuções não duplicam.
- Lotes: `PLACES_D1_BATCH_SIZE` statements por chamada (limites do D1: 100 parâmetros/statement; API: 30s por chamada). Há retry automático em 429/5xx e fallback um-a-um se um lote falhar.

```bash
# Farmacias de Imperatriz inteira direto no D1 staging
./venv/bin/python scraper_headless.py --city Imperatriz --state MA --category pharmacy \
  --bounds '-5.572119,-5.465800,-47.525374,-47.430214' --storage cloudflare --yes

# Conferir o total gravado no D1 remoto
./venv/bin/python -c "from cloudflare_d1 import CloudflareD1Store; s=CloudflareD1Store.from_env(); s.connect(); print(s.count_places('Imperatriz-MA'))"
```

## Logs

- Console: tempo real na interface
- Arquivo: `scraper.log` (rotação manual)

## Avisos importantes

⚠️ **A API Key exposta no chat deve ser rotacionada IMEDIATAMENTE no Google Cloud Console!**

⚠️ Respeite os Terms of Service do Google Places API - não faça scraping excessivo ou armazenamento permanente sem necessidade.

⚠️ Use apenas para popular seu próprio banco de dados para autocomplete do seu app.