# Implementação Marketplace Multi-Seller — Resumo das Mudanças

## Arquivos Criados/Modificados

### 1. Nova Migração D1: `backend/cloudflare_migrations/1107_seller_foundation.sql`
**Tabelas criadas:**
- `Seller` — Entidade principal (identidade + canal de venda)
- `SellerMember` — Equipe da loja com RBAC (owner|manager|staff|delivery)
- `SellerCatalogProductLink` — Link seller ↔ produto (catálogo isolado)
- `SellerOfferLink` — Link seller ↔ oferta (comissão customizada)
- `SellerInventoryLink` — Estoque por seller por oferta+localização
- `CommissionRule` — Regras de comissão (global, por seller, por categoria, por faixa)
- `PayoutAccount` — Stripe Connect account por seller
- `Payout` — Repasses automáticos (split payment)
- `OrderGroup` + `OrderGroupSeller` — Carrinho multi-seller com split
- `AppointmentResource` + `AppointmentSlot` + `Appointment` — Agendamento nativo com capacity

### 2. Middleware de Autenticação: `backend/src/middleware/sellerAuth.ts`
**Funcionalidades:**
- `ensureSellerMiddleware(request, env)` — Valida JWT, busca membership ativo, retorna `SellerContext`
- `requireSellerPermission(context, permission)` — Checa permissão específica
- `getSellerContextFromRequest(request, env)` — Helper para rotas que precisam do contexto opcional
- Permissões por role: owner (tudo), manager (produtos/pedidos/payouts), staff (pedidos), delivery (entregas)

### 3. Worker Vendor: `backend/src/workers/vendor.ts`
**Entrypoint:** `/vendor/*` (requer autenticação de membro da loja)

**Endpoints implementados:**
| Endpoint | Métodos | Permissão | Descrição |
|---|---|---|---|
| `/vendor/me` | GET | — | Perfil da loja + membro + conta payout |
| `/vendor/products` | GET, POST, PATCH, DELETE | write:products | CRUD catálogo do seller |
| `/vendor/orders` | GET, PATCH | write:orders | Pedidos da loja + fulfillment |
| `/vendor/payouts` | GET | read:payouts | Extrato + onboarding Stripe Connect |
| `/vendor/settings` | GET, PATCH | write:settings | Configurações da loja (tema, comissão, horários) |
| `/vendor/members` | GET, POST, DELETE | write:members | Convidar/remover equipe |
| `/vendor/appointments` | GET, PATCH | write:appointments | Agendamentos da loja |
| `/vendor/resources` | GET, POST, PATCH, DELETE | manage:resources | Recursos (salas, equipamentos, profissionais) |

### 4. Catálogo Público Multi-Seller: `backend/src/universalCatalogWorker.ts`
**Função atualizada:** `handleUniversalCatalogPublicRequest`

**Resolução de Seller (ordem de prioridade):**
1. Query param `?sellerId=...` (API direta)
2. Subdomínio `loja.seuapp.com` → busca por `handle`
3. Path `/loja/handle` → busca por `handle`
4. Header `Referer` (fallback para widgets embarcados)

**Novos endpoints públicos:**
| Endpoint | Descrição |
|---|---|
| `GET /catalog/public` | Catálogo completo da loja (filtro por categoria, paginação, ordenação) |
| `GET /catalog/offers` | Ofertas ativas (filtro por produto, com estoque) |
| `GET /catalog/categories` | Categorias da loja (hierárquicas) |
| `GET /catalog/products/:id` | Detalhe do produto + variantes/preços |

---

## Deploy Checklist

### 1. Aplicar Migração D1
```bash
# Desenvolvimento
wrangler d1 migrations apply --local --config wrangler.toml

# Produção
wrangler d1 migrations apply --config wrangler.production.toml
```

### 2. Adicionar Variável de Ambiente
```toml
# wrangler.toml / wrangler.production.toml
[vars]
MAIN_DOMAIN = "seuapp.com"  # seu domínio principal
```

### 3. Registrar Novo Worker (vendor)
**Opção A: Entry point separado (recomendado)**
```toml
# wrangler.vendor.toml
name = "velodireto-vendor"
main = "src/workers/vendor.ts"
compatibility_date = "2024-01-01"

[[d1_databases]]
binding = "DB"
database_name = "velodireto-db"
database_id = "xxx"

[vars]
JWT_SECRET = "seu-jwt-secret"
MAIN_DOMAIN = "seuapp.com"
```

**Opção B: Mesmo worker (mais simples, mas bundle maior)**
Adicione no `worker.ts` existente:
```typescript
// No route(), antes de currentUser:
if (path.startsWith('/vendor/')) {
  const { default: vendorWorker } = await import('./workers/vendor');
  return vendorWorker.fetch(request, env, executionContext);
}
```

### 4. Configurar DNS Wildcard
```
*.seuapp.com  →  CNAME  →  seu-worker.workers.dev
```
Isso permite `academia-joao.seuapp.com`, `clinica-maria.seuapp.com`, etc.

### 5. Stripe Connect (para payouts)
1. Criar conta Stripe Connect (Platform)
2. Configurar webhook para `/vendor/payouts/webhook` (futuro)
3. Adicionar `STRIPE_SECRET_KEY` e `STRIPE_WEBHOOK_SECRET` no wrangler

---

## Integração com Frontend Existente

### Flutter App (Vendor Panel)
- Nova tela: `/seller` (VendorPanel) consumindo `/vendor/*`
- Reutilizar `AuthProvider` — mesmo JWT, só adicionar `sellerContext` no estado
- `vendor_products.dart` → GET/POST `/vendor/products`
- `vendor_orders.dart` → GET/PATCH `/vendor/orders`
- `vendor_payouts.dart` → GET `/vendor/payouts` + botão "Conectar Stripe"

### Flutter App (Storefront Cliente)
- `client_home.dart` / `client_explore_screen.dart`:
  - Substituir `storeId` por `sellerId` (ou resolver automaticamente via subdomínio)
  - Carrinho multi-seller: `MultiSellerCart` com `SellerCartGroup[]`
  - Checkout: `POST /store/checkout` → cria `OrderGroup` + `PaymentIntent` com split

### React Admin (Frontend)
- `/vendor/*` rotas já existem no `App.tsx` (role `STORE_ADMIN`)
- Atualizar `store-management.api.ts` para usar `/vendor/*` endpoints
- Nova página: `VendorDashboard` (analytics, comissões, payouts)

---

## Próximos Passos (Fases)

### F0 ✅ — Fundação (CONCLUÍDO)
- [x] Migração D1 completa
- [x] Middleware `ensureSellerMiddleware`
- [x] Worker `/vendor/*` com CRUD completo
- [x] Catálogo público multi-seller

### F1 — Catálogo & Onboarding (1-2 semanas)
- [ ] Tela de registro de seller público (`/vendor/register`)
- [ ] Fluxo de convite JWT (`/vendor/members/invite`)
- [ ] Validação de handle único (subdomínio)
- [ ] Upload de logo/tema via R2 (`seller-assets` bucket)

### F2 — Split Order & Pagamentos (2-3 semanas)
- [ ] `OrderGroupCoordinator` Durable Object
- [ ] Stripe Connect onboarding no `/vendor/payouts/account/onboard`
- [ ] Webhook Stripe para confirmar pagamento + criar payouts
- [ ] Carrinho multi-seller no Flutter + React

### F3 — Agendamento Nativo (2 semanas)
- [ ] `AppointmentEngine` Durable Object (conflitos, capacity, buffer)
- [ ] Geração de slots por recurso (`/vendor/resources/:id/slots`)
- [ ] Integração com `CatalogOffer` (serviços agendáveis)
- [ ] Notificações (push/email) para agendamentos

### F4 — Admin Marketplace (1-2 semanas)
- [ ] `/admin/sellers` — Aprovar/suspender sellers
- [ ] `/admin/commissions` — Regras globais de comissão
- [ ] `/admin/payouts` — Ver/reprocessar repasses
- [ ] `/admin/analytics` — GMV, sellers ativos, churn

---

## Testes Rápidos (após deploy)

```bash
# 1. Criar seller via admin (ou SQL direto)
INSERT INTO Seller (id, handle, name, legal_name, tax_id, type, status, commission_rate_bps)
VALUES ('seller_test_1', 'academia-joao', 'Academia do João', 'João Silva ME', '12.345.678/0001-90', 'store', 'active', 1500);

# 2. Criar membro owner
INSERT INTO SellerMember (id, seller_id, user_id, role)
VALUES ('member_test_1', 'seller_test_1', 'user_id_do_joao', 'owner');

# 3. Testar resolução de seller
curl "https://api.seuapp.com/catalog/public?sellerId=seller_test_1"
curl -H "Host: academia-joao.seuapp.com" "https://api.seuapp.com/catalog/public"

# 4. Testar vendor API (com JWT do owner)
curl -H "Authorization: Bearer <JWT_DO_JOAO>" "https://api.seuapp.com/vendor/me"
curl -H "Authorization: Bearer <JWT_DO_JOAO>" -X POST "https://api.seuapp.com/vendor/products" \
  -d '{"categoryId":"cat_1","name":"Whey Protein","slug":"whey-protein","priceCents":12000}'
```

---

## Rollback Plan
Se houver problemas:
1. `wrangler d1 migrations rollback --config wrangler.production.toml` (volta migração 1107)
2. Remover `MAIN_DOMAIN` do wrangler
3. Remover rotas `/vendor/*` do worker principal (se Opção B)
4. Worker vendor separado: apenas não deployar

---

## Arquivos para Revisão de Código
1. `backend/cloudflare_migrations/1107_seller_foundation.sql` — **Crítico** (schema)
2. `backend/src/middleware/sellerAuth.ts` — **Crítico** (auth)
3. `backend/src/workers/vendor.ts` — **Crítico** (API seller)
4. `backend/src/universalCatalogWorker.ts` — **Importante** (catálogo público)
5. `backend/src/worker.ts` — `MAIN_DOMAIN` no Env (menor)

Pronto para aplicar a migração e deployar o worker vendor! 🚀