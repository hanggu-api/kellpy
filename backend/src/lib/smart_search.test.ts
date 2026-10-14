import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  createReceipt: vi.fn(),
  interpretSearch: vi.fn(),
  osmAutocomplete: vi.fn(),
  placesConfigured: vi.fn(),
  searchCatalog: vi.fn(),
  searchGoogle: vi.fn(),
}));

vi.mock('./prisma', () => ({ prisma: { searchSelectionReceipt: { create: mocks.createReceipt } } }));
vi.mock('./search_intent', () => ({
  interpretSearch: mocks.interpretSearch,
  intentKey: () => 'intent-key',
}));
vi.mock('./search_catalog', () => ({ searchCatalog: mocks.searchCatalog }));
vi.mock('./google_search', () => ({
  placesConfigured: mocks.placesConfigured,
  searchGoogle: mocks.searchGoogle,
  SearchUpstreamError: class SearchUpstreamError extends Error {},
}));
vi.mock('./osm', () => ({ osmAutocomplete: mocks.osmAutocomplete }));
vi.mock('./logger', () => ({ default: { warn: vi.fn() } }));

import { smartSearch } from './smart_search';

describe('smartSearch OSM fallback', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.interpretSearch.mockResolvedValue({
      kind: 'address', searchQuery: 'av pedro neiva 122', category: '', terms: [],
      openNow: false, confidence: 1, source: 'literal',
    });
    mocks.searchCatalog.mockResolvedValue([]);
    mocks.placesConfigured.mockReturnValue(false);
    mocks.osmAutocomplete.mockResolvedValue([{
      place_id: 'osm:-5.5125,-47.4594',
      description: 'Rodovia Pedro Neiva de Santana, Imperatriz, Maranhão',
      structured_formatting: { main_text: 'Rodovia Pedro Neiva de Santana', secondary_text: 'Imperatriz, Maranhão' },
      distance_meters: 1800,
      types: ['highway', 'residential'],
      lat: '-5.5125',
      lon: '-47.4594',
    }]);
    mocks.createReceipt.mockResolvedValue({ id: 'receipt-1' });
  });

  it('returns OSM predictions instead of failing when Google Places is unconfigured', async () => {
    const result = await smartSearch('av pedro neiva 122', { lat: -5.53, lng: -47.47, radius: 50000 }, 'user-1');

    expect(mocks.osmAutocomplete).toHaveBeenCalledWith('av pedro neiva 122', -5.53, -47.47);
    expect(mocks.searchGoogle).not.toHaveBeenCalled();
    expect(result.provider).toBe('osm');
    expect(result.predictions[0]).toMatchObject({
      place_id: 'osm:-5.5125,-47.4594',
      source: 'osm',
      distance_meters: 1800,
      meta: {
        lat: -5.5125,
        lng: -47.4594,
        kind: 'address',
        group: 'generic',
        attributions: [{ provider: 'OpenStreetMap', providerUri: 'https://www.openstreetmap.org/copyright' }],
      },
    });
  });

  it('falls back to OSM when the configured Google Places request fails', async () => {
    mocks.placesConfigured.mockReturnValue(true);
    mocks.searchGoogle.mockRejectedValue(new Error('Google Places unavailable'));

    const result = await smartSearch('av pedro neiva 122', { lat: -5.53, lng: -47.47, radius: 50000 }, 'user-1');

    expect(mocks.searchGoogle).toHaveBeenCalledOnce();
    expect(mocks.osmAutocomplete).toHaveBeenCalledOnce();
    expect(result.provider).toBe('osm');
    expect(result.predictions).toHaveLength(1);
  });
});