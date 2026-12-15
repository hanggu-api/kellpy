import { describe, expect, it } from 'vitest';
import { parseImageVariant, serveImageVariant } from './imageVariants';

const imageUrl =
  'https://api.example.test/store-images/123e4567-e89b-12d3-a456-426614174000';

describe('parseImageVariant', () => {
  it('distinguishes original requests from valid variants', () => {
    expect(parseImageVariant(new URL(imageUrl))).toEqual({ kind: 'none' });
    expect(
      parseImageVariant(
        new URL(`${imageUrl}?w=640&h=480&q=60&fit=cover`),
      ),
    ).toEqual({
      kind: 'variant',
      variant: { width: 640, height: 480, quality: 60, fit: 'cover' },
    });
  });

  it.each([
    'w=1000&q=60&fit=cover',
    'w=640&q=90&fit=cover',
    'w=640&q=60&fit=stretch',
    'h=9999&q=60&fit=contain',
    'w=640&h=9999&q=78&fit=scale-down',
  ])('rejects invalid variant parameters: %s', (query) => {
    expect(parseImageVariant(new URL(`${imageUrl}?${query}`))).toEqual({
      kind: 'invalid',
    });
  });
});

describe('serveImageVariant', () => {
  const options = {
    contentType: 'image/jpeg',
    cacheControl: 'public, max-age=3600',
    origin: null,
  };

  it('rejects invalid variants before attempting transformation', async () => {
    const response = await serveImageVariant(
      new Request(`${imageUrl}?w=9999&q=60&fit=cover`),
      undefined,
      new ReadableStream<Uint8Array>(),
      options,
    );

    expect(response?.status).toBe(400);
  });

  it('reports unavailable transformations instead of serving originals', async () => {
    const response = await serveImageVariant(
      new Request(`${imageUrl}?w=640&q=60&fit=cover`),
      undefined,
      new ReadableStream<Uint8Array>(),
      options,
    );

    expect(response?.status).toBe(503);
  });

  it('leaves SVG assets untransformed', async () => {
    const response = await serveImageVariant(
      new Request(`${imageUrl}?w=640&q=60&fit=cover`),
      undefined,
      new ReadableStream<Uint8Array>(),
      { ...options, contentType: 'image/svg+xml' },
    );

    expect(response).toBeNull();
  });
});
