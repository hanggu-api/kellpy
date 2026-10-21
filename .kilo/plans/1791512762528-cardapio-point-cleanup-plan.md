# cardapio-point — limpeza e correção antes do deploy

## Contexto

`/home/irismar/cardapio-point` é um app Cloudflare Pages Functions + D1
(`cardapio-db`, uuid `bc38122d-fe1a-417c-b73c-622e287b3106`) com:
cardápio público por domínio (`/<codigo>`), checkout Mercado Pago Point
(`/api/public/orders` → Orders API) e painel admin (`/admin.html`) com
CRUD de produtos e autenticação por token base64.

O `server.js` local é um fallback Express duplicado da lógica das
Functions (já extraída para `functions/_lib/mercadopago.js`).

## Estado atual

- D1 remoto já tem schema + seed: `restaurantes` (2), `produtos` (5),
  `pedidos` (0), `users` (rename de `usuarios` — o código usa `users`).
- Autenticaçao em `functions/api/auth/*` query `users` (OK pós-rename).
- `functions/api/orders/[orderId].js` quebra em runtime: o JOIN está
  `LEFT JOIN usuarios u ON u.id = p usuario_id` — espaço em vez de ponto
  (`p.usuario_id`). Toda consulta de detalhe do pedido falha.
- `server.js` (Express local) não foi sincronizado com as Functions.
- Sem testes, sem script de deploy (`wrangler deploy` não configurado),
  sem `.env` de produção (token MP só está em `wrangler.toml`).

## Plano

1. **Corrigir JOIN quebrado** em
   `functions/api/orders/[orderId].js:23`: `p usuario_id` →
   `p.usuario_id`. É um syntax error sqlite que derruba
   `GET /api/orders/:id`.

2. **Sincronizar `server.js`** com as Functions: remover a duplicação da
   lógica de MP (já está em `_lib/mercadopago.js`) ou, melhor, apontar
   `server.js` para usar o mesmo módulo. Opção preferida: manter
   `server.js` como entrypoint local que importa `functions/_lib/mercadopago.js`
   via `require` (caminho relativo) para não duplicar.

3. **Validar deploy**: `npx wrangler deploy` (precisa permissão do
   usuário) e depois testar rotas principais contra a URL publicada:
   - `GET /api/public/menu?dominio=bar1` → cardápio
   - `POST /api/public/orders` → cria pedido + MP
   - `GET /api/orders/:id` → detalhe (depois da correção do JOIN)
   - `POST /api/auth/login` com usuário seed (`dono@lanchonete.com` /
     `123456`)

4. **Testes**: adicionar um smoke test (node) que Valide as rotas
   públicas e de autenticação contra o D1 via `wrangler d1 execute`
   local (sem remote).

## Fora de escopo

- Pagamento real na maquininha (depende do token MP vivo).
- Novas features; só estabilização do que já existe.

## Riscos

- `wrangler deploy` sobrescreve `dist/` (pages_build_output_dir). Confirmar
  que `public/` é o que é publicado.
- Token MP em `wrangler.toml` é secreto — não commitar outro lugar.

## Validação

- `GET /api/orders/:id` retorna `{" pedido": {...}}` sem erro de syntax.
- `wrangler d1 execute cardapio-db --remote --command "SELECT ..."` confirma
  contadores pós-deploy.