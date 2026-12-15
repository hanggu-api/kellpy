interface Env {
  DB: D1Database;
  ASSETS_BUCKET: R2Bucket;
}

const ASSET_PREFIX = 'app-assets/v1/';
const CONTENT_TYPES: Record<string, string> = {
  '.avif': 'image/avif',
  '.gif': 'image/gif',
  '.jpeg': 'image/jpeg',
  '.jpg': 'image/jpeg',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.webp': 'image/webp',
};
const WEBP_COMPATIBLE_EXTENSIONS = new Set(['.jpeg', '.jpg', '.png']);

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Cross-Origin-Resource-Policy': 'cross-origin',
  'X-Content-Type-Options': 'nosniff',
};

export const onRequest: PagesFunction<Env> = async ({ request, env }) => {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response('Method not allowed', {
      status: 405,
      headers: { Allow: 'GET, HEAD', ...corsHeaders },
    });
  }

  let key: string;
  try {
    key = decodeURIComponent(new URL(request.url).pathname.slice(1));
  } catch {
    return new Response('Invalid asset path', { status: 400, headers: corsHeaders });
  }

  if (!key.startsWith(ASSET_PREFIX)) {
    return new Response('Not found', { status: 404, headers: corsHeaders });
  }

  const assetKey = key.slice(ASSET_PREFIX.length);
  const segments = assetKey.split('/');
  const extension = assetKey.slice(assetKey.lastIndexOf('.')).toLowerCase();
  if (
    !CONTENT_TYPES[extension] ||
    assetKey.includes('\\') ||
    segments.some((segment) => segment === '' || segment === '.' || segment === '..')
  ) {
    return new Response('Not found', { status: 404, headers: corsHeaders });
  }

  const asset = await env.DB.prepare(
    'SELECT "objectKey","contentType" FROM "AppAsset" WHERE "key"=? LIMIT 1',
  )
    .bind(assetKey)
    .first<{ objectKey: string; contentType: string }>();
  const contentTypeMatches =
    asset?.contentType === CONTENT_TYPES[extension] ||
    (asset?.contentType === 'image/webp' &&
      WEBP_COMPATIBLE_EXTENSIONS.has(extension));
  if (!asset || !contentTypeMatches) {
    return new Response('Not found', { status: 404, headers: corsHeaders });
  }

  const object = await env.ASSETS_BUCKET.get(asset.objectKey);
  if (!object) {
    return new Response('Not found', { status: 404, headers: corsHeaders });
  }

  const headers = new Headers(corsHeaders);
  object.writeHttpMetadata(headers);
  headers.set('Cache-Control', 'public, max-age=300, must-revalidate');
  headers.set('Content-Type', asset.contentType);
  headers.set('ETag', object.httpEtag);
  if (asset.contentType === 'image/svg+xml') {
    headers.set(
      'Content-Security-Policy',
      "default-src 'none'; style-src 'unsafe-inline'; sandbox",
    );
  }

  return new Response(request.method === 'HEAD' ? null : object.body, {
    headers,
  });
};
