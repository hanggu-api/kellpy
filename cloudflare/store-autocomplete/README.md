# Store and place-content Worker

These Workers handle place autocomplete and read-only store/place content.
Autocomplete, place details, and profiles use the primary Cloudflare Worker
through its Service Binding; place menus are read directly from D1, and menu
photos are served from the Worker's R2 bucket. Legacy food/pharmacy directory
routes still use `VPS_API_BASE_URL` and are separate from the current store
checkout flow.

Supported paths under `/api/v1`:

- `GET /geo/places/autocomplete` (authenticated; forwarded to the primary
  Cloudflare Worker, with a local D1 place-catalog fallback on server errors)
- `GET /geo/places/menu` (authenticated, served from the D1 menu catalog)
- `GET /geo/places/profile` and `/geo/places/details` (authenticated, forwarded
  to the primary Cloudflare Worker)
- `GET /geo/places/menu/photo/:file` (public image from the bound R2 bucket,
  stored under `menu-images/`)
- `GET /food/nearby`, `/pharmacies/nearby`, `/pharmacies/medicines`, and
  `/pharmacies/medicines/:id/nearby` (authenticated read-only directories and
  catalog lookups)

Only these read-only paths are proxied. Operational actions such as booking,
ordering, cart submission, or account changes continue to use `API_BASE_URL`
directly from Flutter.

## Configure and deploy

1. The `PRIMARY_API` Service Binding points to the main Cloudflare Worker
   (`uber-backend-staging` in staging and `uber-backend` in production).
2. `VPS_API_BASE_URL` is used only by the legacy food/pharmacy directory
   routes; autocomplete no longer needs a VPS URL or shared secret.
3. Deploy staging for verification:

   ```sh
   npx wrangler deploy
   ```

4. Deploy production after staging verification:

   ```sh
   npx wrangler deploy --env production
   ```

5. Flutter uses the production Worker URL for autocomplete and place content.
   `API_BASE_URL` and `WS_BASE_URL` point to the primary Cloudflare Worker for
   operational actions and WebSockets. `EDGE_API_BASE_URL` can override the
   edge URL for a build; existing builds that set
   `AUTOCOMPLETE_API_BASE_URL` remain compatible.

`ALLOWED_ORIGINS` is only used by Flutter Web. Native Flutter requests have no
browser `Origin` header. Add the actual Pages/custom-domain origin before
testing the browser build.

The production Worker is `velodireto-store-autocomplete`; staging uses
`velodireto-store-autocomplete-staging`.
Staging uses `uber-db-staging` and `uber-assets-staging`; production uses
`uber-db` and `uber-assets`. Each environment has explicit D1 and R2 bindings.

## Menu catalogs

The Worker reads `PlaceMenuCatalog` and its ordered payload chunks from D1.
Product photo files from `backend/prisma/data/menu_images` are uploaded to the
environment's R2 bucket under `menu-images/`. The additive schema and catalog snapshot are in
`backend/cloudflare_migrations/1011_place_menu_catalogs.sql` and
`1012_seed_place_menu_catalogs.sql`. Regenerate the seed snapshot after editing
the source JSON catalogs with:

```sh
node backend/scripts/generate_place_menu_seed.mjs
```

Apply the schema and seed migrations to the selected D1 database before
deploying that Worker environment. The Flutter debug build uses the staging
store Worker by default; release builds use the production Worker.
