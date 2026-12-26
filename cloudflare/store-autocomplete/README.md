# Store and place-content Worker

These Workers handle place autocomplete and read-only store/place content.
Autocomplete, place details, profiles, and read-only food/pharmacy directory
routes use the primary Cloudflare Worker through its Service Binding. Place
menus and their image URLs are read from D1. The optimized image URLs point to
the primary Worker, which serves the image bytes from R2; the legacy photo
route continues to read the bound R2 bucket.

Supported paths under `/api/v1`:

- `GET /geo/places/autocomplete` (authenticated; forwarded to the primary
  Cloudflare Worker, with a local D1 place-catalog fallback on server errors)
- `GET /geo/places/menu` (authenticated, served from the D1 menu catalog)
- `GET /geo/places/profile` and `/geo/places/details` (authenticated, forwarded
  to the primary Cloudflare Worker)
- `GET /geo/places/menu/photo/:file` (legacy public image from the bound R2
  bucket, stored under `menu-images/`)
- `GET /food/nearby`, `/pharmacies/nearby`, `/pharmacies/medicines`, and
  `/pharmacies/medicines/:id/nearby` (authenticated read-only directories and
  catalog lookups)

Only these read-only paths are proxied. Operational actions such as booking,
ordering, cart submission, or account changes continue to use `API_BASE_URL`
directly from Flutter.

## Configure and deploy

1. The `PRIMARY_API` Service Binding points to the main Cloudflare Worker
   (`uber-backend-staging` in staging and `uber-backend` in production).
2. Deploy staging for verification:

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
`PlaceMenuCatalogImage` stores the full Worker URLs for the eight WebP variants
of each catalog `imageFile`; `imageUrl` is the medium variant. The URLs point to
the primary Worker route `/api/v1/menu-images/:file`, which reads the image
bytes from R2. A missing D1 image mapping returns null URLs and is logged; the
client should show its image placeholder rather than request a local file.

The schema and catalog snapshot are in
`backend/cloudflare_migrations/1011_place_menu_catalogs.sql` and
`1012_seed_place_menu_catalogs.sql`. The image URL table is backfilled by
`1112_place_menu_image_urls.sql`. Back up the target D1 database before applying
new migrations. Regenerate the catalog seed snapshot after editing the source
JSON catalogs with:

```sh
node backend/scripts/generate_place_menu_seed.mjs
```

Apply the schema and seed migrations to the selected D1 database before
deploying that Worker environment. The Flutter debug build uses the staging
store Worker by default; release builds use the production Worker.
