import { getHexagonEdgeLengthAvg, gridDisk, latLngToCell } from 'h3-js';
import logger from './logger';

export interface LatLng {
  lat: number;
  lng: number;
}

const EARTH_RADIUS_KM = 6371;
export const PROVIDER_H3_RESOLUTION = 7;

export type VehicleCategory = 'carro' | 'moto';

export function normalizeVehicleCategory(value: unknown): VehicleCategory | null {
  if (typeof value !== 'string') return null;
  const normalized = value.trim().toLocaleLowerCase('pt-BR').normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  if (['carro', 'car', 'auto', 'automovel', 'automobile'].includes(normalized)) return 'carro';
  if (['moto', 'motocicleta', 'motorcycle', 'motorbike'].includes(normalized)) return 'moto';
  return null;
}

export interface ProviderCategoryData {
  vehicleType?: string | null;
  services: Array<{ category: string; active?: boolean }>;
}

export function providerMatchesVehicleCategory(
  provider: ProviderCategoryData,
  requestedCategory: string,
): boolean {
  const requestedVehicle = normalizeVehicleCategory(requestedCategory);
  if (!requestedVehicle) return provider.services.some((service) =>
    service.active !== false && service.category === requestedCategory,
  );

  const vehicleType = normalizeVehicleCategory(provider.vehicleType);
  const activeServices = provider.services.filter((service) => service.active !== false);
  const matchingService = activeServices.some((service) =>
    normalizeVehicleCategory(service.category) === requestedVehicle,
  );
  const hasTransportService = activeServices.some((service) =>
    normalizeVehicleCategory(service.category) !== null,
  );

  if (vehicleType && vehicleType !== requestedVehicle) return false;
  return matchingService || (!hasTransportService && vehicleType === requestedVehicle);
}

export function h3CellFor(point: LatLng): string {
  return latLngToCell(point.lat, point.lng, PROVIDER_H3_RESOLUTION);
}

export function h3CellsWithinRadius(point: LatLng, radiusKm: number): string[] {
  const edgeLengthKm = getHexagonEdgeLengthAvg(PROVIDER_H3_RESOLUTION, 'km');
  const ringSize = Math.max(1, Math.ceil(radiusKm / (edgeLengthKm * 2)) + 1);
  return gridDisk(h3CellFor(point), ringSize);
}

export function haversineKm(a: LatLng, b: LatLng): number {
  const dLat = toRad(b.lat - a.lat);
  const dLng = toRad(b.lng - a.lng);
  const lat1 = toRad(a.lat);
  const lat2 = toRad(b.lat);
  const h = Math.sin(dLat / 2) ** 2 +
              Math.sin(dLng / 2) ** 2 * Math.cos(lat1) * Math.cos(lat2);
  return 2 * EARTH_RADIUS_KM * Math.asin(Math.sqrt(h));
}

function toRad(deg: number): number {
  return (deg * Math.PI) / 180;
}

export interface NearbyProvider {
  providerId: string;
  userId: string;
  name: string;
  distanceKm: number;
  ratingAvg: number;
  serviceAreaRadiusKm: number;
}

import { prisma } from './prisma';

export async function findNearbyProviders(
  lat: number,
  lng: number,
  radiusKm: number,
  category?: string,
  requireMercadoPagoPoint = false,
  requireMercadoPagoConnection = false,
): Promise<NearbyProvider[]> {
  const cells = h3CellsWithinRadius({ lat, lng }, radiusKm);
  const freshSince = new Date(Date.now() - 2 * 60 * 1000);
  const providers = await prisma.provider.findMany({
    where: {
      available: true,
      active: true,
      vehicleVerificationStatus: 'APPROVED',
      ...(requireMercadoPagoPoint
        ? {
            mercadoPagoPointAccountId: { not: null },
            mercadoPagoPointCredentialsEncrypted: { not: null },
          }
        : requireMercadoPagoConnection
        ? {
            mercadoPagoAccountId: { not: null },
            mercadoPagoCredentialsEncrypted: { not: null },
          }
        : {}),
      ...(requireMercadoPagoPoint
        ? { mercadoPagoPointDeviceId: { not: null } }
        : {}),
      user: {
        active: true,
        verification: { is: { status: 'APPROVED' } },
      },
      locations: {
        is: {
          updatedAt: { gte: freshSince },
          OR: [{ h3Cell: { in: cells } }, { h3Cell: null }],
        },
      },
    },
    include: {
      user: { select: { id: true, name: true } },
      services: { where: { active: true }, select: { id: true, title: true, category: true } },
      locations: true,
    },
  });

  const result: NearbyProvider[] = [];
  let withinRadiusCount = 0;
  let categoryMismatchCount = 0;
  for (const p of providers) {
    const loc = p.locations;
    if (!loc || loc.updatedAt < freshSince) continue;
    const distance = haversineKm({ lat, lng }, { lat: loc.lat, lng: loc.lng });
    if (distance <= Math.min(radiusKm, p.serviceAreaRadiusKm)) {
      withinRadiusCount++;
      const matchesCategory = !category || providerMatchesVehicleCategory(p, category);
      if (!matchesCategory) { categoryMismatchCount++; continue; }
      result.push({
        providerId: p.id,
        userId: p.userId,
        name: p.user.name,
        distanceKm: Math.round(distance * 100) / 100,
        ratingAvg: p.ratingAvg,
        serviceAreaRadiusKm: p.serviceAreaRadiusKm,
      });
    }
  }

  logger.info('Nearby provider eligibility evaluated', {
    category: category ?? 'any',
    availableProviderCount: providers.length,
    withinRadiusCount,
    categoryMismatchCount,
    eligibleCount: result.length,
  });

  return result.sort((a, b) => a.distanceKm - b.distanceKm);
}
