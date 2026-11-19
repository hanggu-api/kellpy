import { afterEach, describe, expect, it, vi } from 'vitest';

vi.mock('./geo', () => ({ haversineKm: () => 0 }));
vi.mock('./logger', () => ({ default: { warn: vi.fn() } }));

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe('OSM', () => {
  it('espaça requisições concorrentes ao geocodificador', async () => {
    vi.resetModules();
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-09-12T12:00:00Z'));
    const times: number[] = [];
    vi.stubGlobal('fetch', vi.fn(async () => {
      times.push(Date.now());
      return { ok: true, json: async () => ({ display_name: 'Rua' }) };
    }));
    const { osmReverse } = await import('./osm');
    const pending = Promise.all([osmReverse(1, 1), osmReverse(2, 2), osmReverse(3, 3)]);
    await vi.runAllTimersAsync();
    await pending;
    expect(times).toHaveLength(3);
    expect(times[1] - times[0]).toBeGreaterThanOrEqual(1100);
    expect(times[2] - times[1]).toBeGreaterThanOrEqual(1100);
  });

  it('rejeita identificadores com coordenadas vazias ou fora da faixa', async () => {
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);
    const { osmPlaceDetails } = await import('./osm');
    for (const id of ['osm:,', 'osm:91,0', 'osm:0,181', 'osm:abc,1']) {
      expect(await osmPlaceDetails(id)).toBeNull();
    }
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('retorna categorias OSM em português', async () => {
    vi.resetModules();
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => ({
        ok: true,
        json: async () => ({
          elements: [
            {
              id: 123,
              type: 'node',
              lat: -5.52,
              lon: -47.48,
              tags: { name: 'Lanchonete', amenity: 'fast_food' },
            },
          ],
        }),
      })),
    );
    const { overpassPOISearch } = await import('./osm');

    const places = await overpassPOISearch('fast food', -5.52, -47.48);

    expect(places[0]?.category).toBe('Restaurante de comida rápida');
  });
});
