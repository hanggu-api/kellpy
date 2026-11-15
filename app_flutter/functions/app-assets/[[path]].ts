interface Env {
  ASSETS_BUCKET: R2Bucket;
}

const ASSET_PREFIX = 'app-assets/v1/';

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

  const segments = key.split('/');
  if (
    !key.startsWith(ASSET_PREFIX) ||
    !key.endsWith('.webp') ||
    segments.some((segment) => segment === '' || segment === '.' || segment === '..')
  ) {
    return new Response('Not found', { status: 404, headers: corsHeaders });
  }

  const object = await env.ASSETS_BUCKET.get(key);
  if (!object) {
    return new Response('Not found', { status: 404, headers: corsHeaders });
  }

  const headers = new Headers(corsHeaders);
  object.writeHttpMetadata(headers);
  headers.set('Cache-Control', 'public, max-age=31536000, immutable');
  headers.set('Content-Type', 'image/webp');
  headers.set('ETag', object.httpEtag);

  return new Response(request.method === 'HEAD' ? null : object.body, {
    headers,
  });
};
