# Store and place-content Worker

These Workers forward store autocomplete searches and read-only store/place
content requests to the existing VPS API. They do not connect to
PostgreSQL. Search, store lists, profiles, and menus are always returned with
`Cache-Control: no-store`; only public menu photos retain the backend's
explicit public cache lifetime.

Supported paths under `/api/v1`:

- `GET /geo/places/autocomplete` (authenticated; forwarded to the protected
  internal autocomplete route with the Worker secret)
- `GET /geo/places/profile`, `/geo/places/details`, and `/geo/places/menu`
  (authenticated)
- `GET /geo/places/menu/photo/:file` (public static image)
- `GET /food/nearby`, `/pharmacies/nearby`, `/pharmacies/medicines`, and
  `/pharmacies/medicines/:id/nearby` (authenticated read-only directories and
  catalog lookups)

Only these read-only paths are proxied. Operational actions such as booking,
ordering, cart submission, or account changes continue to use `API_BASE_URL`
directly from Flutter.

## Configure and deploy

1. Set `AUTOCOMPLETE_WORKER_SECRET` in the VPS API environment and restart the
   API. Generate a random secret locally with `openssl rand -hex 32`; do not
   put the value in this repository.
2. Set the non-secret `VPS_API_BASE_URL` and
   `VPS_AUTOCOMPLETE_API_URL` vars in `wrangler.toml` for the API environment.
   The first is the `/api/v1` base URL; the second is the protected
   `/geo/internal/places/autocomplete` endpoint.
3. From this directory, set the same secret as a Worker secret:

   ```sh
   npx wrangler secret put VPS_AUTOCOMPLETE_SECRET
   ```

4. Deploy staging for verification:

   ```sh
   npx wrangler deploy
   ```

5. Deploy production after setting the same secret for that environment:

   ```sh
   npx wrangler secret put VPS_AUTOCOMPLETE_SECRET --env production
   npx wrangler deploy --env production
   ```

6. Flutter uses the production Worker URL by default for autocomplete and
   read-only store/place content. Keep `API_BASE_URL` and `WS_BASE_URL` pointed
   at the VPS for operational actions and WebSockets. `EDGE_API_BASE_URL` can
   override the edge URL for a build; existing builds that set
   `AUTOCOMPLETE_API_BASE_URL` remain compatible.

`ALLOWED_ORIGINS` is only used by Flutter Web. Native Flutter requests have no
browser `Origin` header. Add the actual Pages/custom-domain origin before
testing the browser build.

The production Worker is `velodireto-store-autocomplete`; staging uses
`velodireto-store-autocomplete-staging`.
