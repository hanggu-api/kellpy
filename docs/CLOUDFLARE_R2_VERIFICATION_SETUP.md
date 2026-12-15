# R2 storage for verification documents

The Cloudflare Worker stores identity and vehicle documents in a private R2
bucket through the `ASSETS_BUCKET` binding. The production and staging bindings
are defined separately in `backend/wrangler.production.toml` and
`backend/wrangler.staging.toml`. Keep public bucket access disabled.

## Upload flow

1. The authenticated provider requests an upload URL from
   `/api/v1/verification/provider/assets/presign`; delivery couriers use
   `/api/v1/verification/delivery-driver/assets/presign`.
2. The Worker validates the document type, content type, size, and role, then
   records the expected metadata in D1.
3. The app uploads to the returned Worker `/uploads/...` URL. The Worker
   validates the request and writes the object through the private R2 binding.
4. Before submission, the Worker verifies the stored object's size and content
   type against D1. Administrative previews use the authenticated Worker path.

Uploads are proxied through the Worker; the app does not receive R2 credentials
or direct access to the bucket. No browser CORS rule is required for this flow.

## Operations

- Keep staging and production bucket bindings isolated.
- Back up production D1 before schema changes; R2 objects are not included in a
  D1 SQL export.
- Do not place bucket credentials or user documents in source control, build
  artifacts, or application logs.
- Face Liveness remains an external Rekognition integration; document storage
  uses R2.
