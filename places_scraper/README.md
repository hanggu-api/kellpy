# Google Places Grid Scraper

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

## Logs

- Console: tempo real na interface
- Arquivo: `scraper.log` (rotação manual)

## Avisos importantes

⚠️ **A API Key exposta no chat deve ser rotacionada IMEDIATAMENTE no Google Cloud Console!**

⚠️ Respeite os Terms of Service do Google Places API - não faça scraping excessivo ou armazenamento permanente sem necessidade.

⚠️ Use apenas para popular seu próprio banco de dados para autocomplete do seu app.