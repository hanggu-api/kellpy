export const API_ORIGIN =
  'https://uber-backend.carrobomebarato.workers.dev';

interface Env {
  API_ORIGIN?: string;
}

export const onRequest: PagesFunction<Env> = async ({ request, env }) => {
  const incoming = new URL(request.url);
  const target = new URL(
    incoming.pathname + incoming.search,
    env.API_ORIGIN ?? API_ORIGIN,
  );
  const headers = new Headers(request.headers);
  headers.delete('host');
  headers.delete('content-length');

  const hasBody = request.method !== 'GET' && request.method !== 'HEAD';
  const upstream = await fetch(target, {
    method: request.method,
    headers,
    body: hasBody ? await request.arrayBuffer() : undefined,
    redirect: 'manual',
  });

  const responseHeaders = new Headers();
  responseHeaders.set(
    'content-type',
    upstream.headers.get('content-type') ?? 'application/json; charset=utf-8',
  );
  const requestId = upstream.headers.get('x-request-id');
  if (requestId) responseHeaders.set('x-request-id', requestId);

  return new Response(await upstream.arrayBuffer(), {
    status: upstream.status,
    statusText: upstream.statusText,
    headers: responseHeaders,
  });
};