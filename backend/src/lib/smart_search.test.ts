import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  createReceipt: vi.fn(),
  interpretSearch: vi.fn(),
  osmAutocomplete: vi.fn(),
  placesConfigured: vi.fn(),
  searchBoxSuggest: vi.fn(),
  searchCatalog: vi.fn(),
  searchGoogle: vi.fn(),
}));

vi.mock('./prisma', () => ({ prisma: { searchSelectionReceipt: { create: mocks.createReceipt } } }));
vi.mock('./search_intent', () => ({
  interpretSearch: mocks.interpretSearch,
  intentKey: () => 'intent-key',
}));
vi.mock('./search_catalog', () => ({ searchCatalog: mocks.searchCatalog }));
vi.mock('./mapbox_searchbox', () => ({ searchBoxSuggest: mocks.searchBoxSuggest }));
vi.mock('./google_search', () => ({
  placesConfigured: mocks.placesConfigured,
  searchGoogle: mocks.searchGoogle,
  SearchUpstreamError: class SearchUpstreamError extends Error {},
}));
vi.mock('./osm', () => ({ osmAutocomplete: mocks.osmAutocomplete }));
vi.mock('./logger', () => ({ default: { warn: vi.fn() } }));

import { smartSearch } from './smart_search';

describe('smartSearch address providers', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.interpretSearch.mockResolvedValue({
      kind: 'address', searchQuery: 'av pedro neiva 122', category: '', terms: [],
      openNow: false, confidence: 1, source: 'literal',
    });
    mocks.searchCatalog.mockResolvedValue([]);
    mocks.placesConfigured.mockReturnValue(false);
    mocks.searchBoxSuggest.mockRejectedValue(new Error('Mapbox Search Box unavailable'));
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

  it('uses Mapbox Search Box for address autocomplete and preserves its selection session', async () => {
    const session = '11111111-1111-4111-8111-111111111111';
    mocks.interpretSearch.mockResolvedValueOnce({
      kind: 'place',
      searchQuery: 'Rua das Flores',
      category: '',
      terms: [],
      openNow: false,
      confidence: 1,
      source: 'literal',
    });
    mocks.searchBoxSuggest.mockResolvedValue({
      attribution: 'Mapbox',
      predictions: [{
        place_id: 'mapbox:mapbox-address-id',
        description: 'Rua das Flores, Imperatriz',
        structured_formatting: {
          main_text: 'Rua das Flores',
          secondary_text: 'Imperatriz, MA',
        },
        distance_meters: 300,
        types: ['address'],
        source: 'mapbox_searchbox',
        meta: { sessionToken: session },
      }],
    });

    const result = await smartSearch(
      'Rua das Flores',
      { lat: -5.53, lng: -47.47, radius: 50000 },
      'user-1',
      session,
      true,
    );

    expect(mocks.searchBoxSuggest).toHaveBeenCalledWith(
      'Rua das Flores',
      session,
      -5.53,
      -47.47,
      'address,street,poi,place,locality,neighborhood,postcode',
    );
    expect(mocks.searchGoogle).not.toHaveBeenCalled();
    expect(result.provider).toBe('mapbox');
    expect(result.predictions[0]).toMatchObject({
      place_id: 'mapbox:mapbox-address-id',
      source: 'mapbox',
      meta: {
        kind: 'address',
        sessionToken: session,
        lat: null,
        lng: null,
      },
    });
  });

  it('returns OSM predictions instead of failing when Mapbox is unavailable', async () => {
    const result = await smartSearch('av pedro neiva 122', { lat: -5.53, lng: -47.47, radius: 50000 }, 'user-1');

    expect(mocks.searchBoxSuggest).toHaveBeenCalledOnce();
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

  it('does not use Google when Mapbox address autocomplete fails', async () => {
    mocks.placesConfigured.mockReturnValue(true);

    const result = await smartSearch('av pedro neiva 122', { lat: -5.53, lng: -47.47, radius: 50000 }, 'user-1');

    expect(mocks.searchGoogle).not.toHaveBeenCalled();
    expect(mocks.osmAutocomplete).toHaveBeenCalledOnce();
    expect(result.provider).toBe('osm');
    expect(result.predictions).toHaveLength(1);
  });
});