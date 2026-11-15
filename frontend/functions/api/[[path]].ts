// Proxy do painel para a API. Substitui o rewrite do vercel.json, que apontava
// para o backend da VPS removida (flowi.101service.com.br, hoje 502).
// O app Flutter e o painel falam com o mesmo Worker de produção.
export const API_ORIGIN = 'https://uber-backend.carrobomebarato.workers.dev';

interface Env {
  API_ORIGIN?: string;
}

export const onRequest: PagesFunction<Env> = async ({ request, env }) => {
  const incoming = new URL(request.url);
  // /api/v1/... -> <API_ORIGIN>/api/v1/...
  const target = new URL(incoming.pathname + incoming.search, env.API_ORIGIN ?? API_ORIGIN);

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

  // A API responde JSON; o painel lê a resposta direto. Em erro (ex.: Worker
  // fora do ar) devolvemos JSON também, senão o fetch cai no HTML do 404.
  const body = await upstream.arrayBuffer();
  const responseHeaders = new Headers();
  const contentType = upstream.headers.get('content-type');
  responseHeaders.set('content-type', contentType ?? 'application/json; charset=utf-8');
  const requestId = upstream.headers.get('x-request-id');
  if (requestId) responseHeaders.set('x-request-id', requestId);

  return new Response(body, {
    status: upstream.status,
    statusText: upstream.statusText,
    headers: responseHeaders,
  });
};
