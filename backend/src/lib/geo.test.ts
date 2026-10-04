import { describe, expect, it } from 'vitest';
import { normalizeVehicleCategory, providerMatchesVehicleCategory } from './geo';

describe('provider vehicle category eligibility', () => {
  it('uses vehicleType when a legacy provider has no active ProviderService', () => {
    expect(providerMatchesVehicleCategory({ vehicleType: 'car', services: [] }, 'carro')).toBe(true);
    expect(providerMatchesVehicleCategory({ vehicleType: 'car', services: [] }, 'moto')).toBe(false);
  });

  it('rejects a transport category that conflicts with vehicleType', () => {
    expect(providerMatchesVehicleCategory({ vehicleType: 'carro', services: [{ category: 'moto' }] }, 'moto')).toBe(false);
    expect(providerMatchesVehicleCategory({ vehicleType: 'carro', services: [{ category: 'carro' }] }, 'carro')).toBe(true);
  });

  it('normalizes supported vehicle aliases', () => {
    expect(normalizeVehicleCategory(' motocicleta ')).toBe('moto');
    expect(normalizeVehicleCategory('automóvel')).toBe('carro');
    expect(normalizeVehicleCategory('restaurant')).toBeNull();
  });
});