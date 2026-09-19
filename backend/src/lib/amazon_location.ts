import { LocationClient, SearchPlaceIndexForTextCommand } from '@aws-sdk/client-location';
import logger from './logger';
import { haversineKm } from './geo';

const TIMEOUT_MS = 8000;
const placeIndexName = () => process.env.AMAZON_LOCATION_PLACE_INDEX?.trim() ?? '';

let _locationClient: LocationClient | null = null;
let clientRegion = '';

function getLocationClient(): LocationClient {
  const region = process.env.AWS_REGION!.trim();
  if (!_locationClient || region !== clientRegion) {
    _locationClient?.destroy();
    _locationClient = new LocationClient({ region, maxAttempts: 1 });
    clientRegion = region;
  }
  return _locationClient;
}

export const amazonConfigured = (): boolean => {
  return Boolean(process.env.AWS_REGION?.trim() && placeIndexName());
};

export async function amazonAutocomplete(
  input: string,
  biasLat?: number,
  biasLng?: number,
): Promise<Array<{
  placeId: string;
  description: string;
  mainText: string;
  secondaryText: string;
  distanceMeters: number;
  lat: number;
  lng: number;
  types: string[];
  source: 'amazon';
}>> {
  if (!amazonConfigured()) return [];
  const client = getLocationClient();
  const params: {
    IndexName: string;
    Text: string;
    MaxResults: number;
    Language: string;
    BiasPosition?: number[];
  } = {
    IndexName: placeIndexName(),
    Text: input,
    MaxResults: 10,
    Language: 'pt-BR',
  };
  if (biasLat != null && biasLng != null) {
    params.BiasPosition = [biasLng, biasLat];
  }
  try {
    const command = new SearchPlaceIndexForTextCommand(params);
    const response = await client.send(command, { abortSignal: AbortSignal.timeout(TIMEOUT_MS) });
    if (!response.Results || response.Results.length === 0) return [];

    const centerLat = biasLat ?? -5.5266;
    const centerLng = biasLng ?? -47.4777;

    return response.Results.flatMap((result) => {
      const coords = result.Place?.Geometry?.Point;
      const lng = coords?.[0];
      const lat = coords?.[1];
      if (lat == null || lng == null || !Number.isFinite(lat) || !Number.isFinite(lng)
        || Math.abs(lat) > 90 || Math.abs(lng) > 180) return [];
      const awsDistance = result.Distance;
      const distanceM = awsDistance != null && Number.isFinite(awsDistance) && awsDistance >= 0
        ? Math.round(awsDistance)
        : Math.round(haversineKm({ lat: centerLat, lng: centerLng }, { lat, lng }) * 1000);

      const place = result.Place!;
      const label = place.Label;
      if (!label) return [];
      const parts = label.split(',').map((s) => s.trim());
      const isBusiness = (place.Categories ?? []).some((c) =>
        !['Address', 'Street', 'City', 'Region', 'Country', 'PostalCode'].includes(c));
      const mainText = !isBusiness && place.Street
        ? [place.Street, place.AddressNumber].filter(Boolean).join(', ')
        : parts[0];
      const secondaryText = !isBusiness && place.Street
        ? [place.Neighborhood, place.Municipality, place.Region, place.PostalCode].filter(Boolean).join(', ')
        : parts.slice(1).join(', ');
      return {
        placeId: result.PlaceId ? `amazon:${result.PlaceId}` : `amazon:coords:${lng},${lat}`,
        description: label,
        mainText,
        secondaryText,
        distanceMeters: distanceM,
        lat,
        lng,
        types: isBusiness ? ['establishment', ...(place.Categories ?? [])]
          : place.Street ? [place.AddressNumber ? 'street_address' : 'route'] : inferTypesFromLabel(label),
        source: 'amazon' as const,
      };
    });
  } catch (error) {
    logger.warn('Amazon Location autocomplete falhou', { error: (error as Error).message });
    return [];
  }
}

function inferTypesFromLabel(label: string): string[] {
  const lower = label.toLowerCase();
  const types: string[] = [];
  if (/\b(av|bairro|rua|street|avenida|avenue|road|rd|dr|avenue)\b/.test(lower)) types.push('street_address');
  if (/\b(cidade|city|town|municipality)\b/.test(lower)) types.push('locality');
  if (/\b(estado|state|provincia)\b/.test(lower)) types.push('administrative_area_level_1');
  if (/\b(farmacia|pharmacy|drugstore)\b/.test(lower)) types.push('pharmacy');
  if (/\b(restaurante|restaurant|food)\b/.test(lower)) types.push('restaurant');
  if (/\b(mercado|market|supermarket|supermercado)\b/.test(lower)) types.push('supermarket');
  if (types.length === 0) types.push('establishment');
  return types;
}
