const supportedWidths = new Set([96, 128, 160, 240, 320, 480, 640, 960, 1280, 1600]);
const supportedQualities = new Set([60, 78]);
const variantParameterNames = ['w', 'h', 'q', 'fit'] as const;

type ImageExecutionContext = {
  waitUntil(promise: Promise<unknown>): void;
};

type ImageResponseCache = {
  match(request: Request): Promise<Response | undefined>;
  put(request: Request, response: Response): Promise<void>;
};

type WorkerGlobals = typeof globalThis & {
  caches?: { default: ImageResponseCache };
};

export type ImageVariant = {
  width?: number;
  height?: number;
  quality: number;
  fit: 'cover' | 'contain' | 'scale-down';
};

type ParsedImageVariant =
  | { kind: 'none' }
  | { kind: 'invalid' }
  | { kind: 'variant'; variant: ImageVariant };

export function parseImageVariant(url: URL): ParsedImageVariant {
  if (!variantParameterNames.some((name) => url.searchParams.has(name))) {
    return { kind: 'none' };
  }

  const width = parseDimension(url.searchParams.get('w'));
  const height = parseDimension(url.searchParams.get('h'));
  const quality = Number(url.searchParams.get('q'));
  const fit = url.searchParams.get('fit');

  if (
    (width === null && height === null) ||
    (url.searchParams.has('w') && width === null) ||
    (url.searchParams.has('h') && height === null) ||
    !supportedQualities.has(quality) ||
    (fit !== 'cover' && fit !== 'contain' && fit !== 'scale-down')
  ) {
    return { kind: 'invalid' };
  }

  return {
    kind: 'variant',
    variant: { width: width ?? undefined, height: height ?? undefined, quality, fit },
  };
}

function parseDimension(value: string | null): number | null {
  if (value === null || !/^\d+$/.test(value)) return null;
  const dimension = Number(value);
  return Number.isSafeInteger(dimension) && supportedWidths.has(dimension)
    ? dimension
    : null;
}

function variantCacheRequest(
  request: Request,
  variant: ImageVariant,
  origin: string | null,
): Request {
  const url = new URL(request.url);
  url.search = '';
  if (variant.width !== undefined) url.searchParams.set('w', String(variant.width));
  if (variant.height !== undefined) url.searchParams.set('h', String(variant.height));
  url.searchParams.set('q', String(variant.quality));
  url.searchParams.set('fit', variant.fit);
  return new Request(url, {
    headers: origin === null ? undefined : { Origin: origin },
  });
}

export async function serveImageVariant(
  request: Request,
  images: ImagesBinding | undefined,
  body: ReadableStream<Uint8Array>,
  options: {
    contentType: string;
    cacheControl: string;
    origin: string | null;
  },
  executionContext?: ImageExecutionContext,
): Promise<Response | null> {
  const parsed = parseImageVariant(new URL(request.url));
  if (parsed.kind === 'none') return null;

  const corsHeaders = {
    'Access-Control-Allow-Origin': options.origin ?? '*',
    'Cache-Control': 'no-store',
    'Content-Type': 'text/plain; charset=utf-8',
    Vary: 'Origin',
    'X-Content-Type-Options': 'nosniff',
  };
  if (parsed.kind === 'invalid') {
    return new Response('Parâmetros de imagem inválidos.', {
      status: 400,
      headers: corsHeaders,
    });
  }

  if (
    !options.contentType.startsWith('image/') ||
    options.contentType === 'image/svg+xml'
  ) {
    return null;
  }
  if (!images) {
    return new Response('Redimensionamento de imagens indisponível.', {
      status: 503,
      headers: corsHeaders,
    });
  }

  const cacheRequest = variantCacheRequest(
    request,
    parsed.variant,
    options.origin,
  );
  const cache = (globalThis as WorkerGlobals).caches?.default ?? null;
  const cached = cache ? await cache.match(cacheRequest) : undefined;
  if (cached) return cached;

  const transformed = await images
    .input(body)
    .transform({
      width: parsed.variant.width,
      height: parsed.variant.height,
      fit: parsed.variant.fit,
    })
    .output({
      format: 'image/webp',
      quality: parsed.variant.quality,
      anim: true,
    });
  const transformedResponse = transformed.response();
  const headers = new Headers(transformedResponse.headers);
  headers.set('Access-Control-Allow-Origin', options.origin ?? '*');
  headers.set('Cache-Control', options.cacheControl);
  headers.set('Vary', 'Origin');
  headers.set('X-Content-Type-Options', 'nosniff');
  const response = new Response(transformedResponse.body, {
    status: transformedResponse.status,
    statusText: transformedResponse.statusText,
    headers,
  });

  if (cache) {
    const cacheWrite = cache.put(cacheRequest, response.clone());
    if (executionContext) executionContext.waitUntil(cacheWrite);
    else await cacheWrite;
  }

  return response;
}
