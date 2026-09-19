import { searchGoogle, googleDetails, placesConfigured } from './google_search';

export const googleConfigured = placesConfigured;
export const googlePlaceDetails = googleDetails;
export async function googleAutocomplete(input: string, lat = -5.5266, lng = -47.4777) {
  const results = await searchGoogle({ kind: 'address', searchQuery: input, category: '', terms: [],
    openNow: false, confidence: 0, source: 'literal' }, { lat, lng, radius: 30000 });
  return results.map(p => ({ placeId: p.place_id, description: p.description,
    mainText: p.structured_formatting.main_text, secondaryText: p.structured_formatting.secondary_text,
    distanceMeters: p.distance_meters, types: p.types, isEstablishment: p.types.includes('establishment'),
    lat: p.meta.lat, lng: p.meta.lng,
  }));
}
