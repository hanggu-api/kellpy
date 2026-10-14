import { describe, expect, it } from 'vitest';
import {
  isValidColor,
  isValidModelForBrand,
  isValidVehicleYear,
  modelsForBrand,
  vehicleBrandsByType,
  vehicleColors,
  vehicleYears,
} from './vehicleCatalog';

describe('vehicleCatalog', () => {
  it('liga marca aos modelos (carro x moto)', () => {
    expect(vehicleBrandsByType.carro).toContain('Chevrolet');
    expect(vehicleBrandsByType.moto).toContain('Honda');
    // Honda atende os dois tipos — o filtro separa CG 160 de Civic.
    expect(modelsForBrand('Honda', 'moto')).toContain('CG 160 Fan');
    expect(modelsForBrand('Honda', 'moto')).not.toContain('Civic');
    expect(modelsForBrand('Honda', 'carro')).toContain('Civic');
    expect(modelsForBrand('Honda', 'carro')).not.toContain('CG 160 Fan');
    expect(isValidModelForBrand('Chevrolet', 'Onix', 'carro')).toBe(true);
    expect(isValidModelForBrand('Chevrolet', 'CG 160 Fan', 'carro')).toBe(false);
  });

  it('traz cores básicas com verde, amarelo e marrom', () => {
    const names = vehicleColors.map((c) => c.name);
    for (const expected of ['Preto', 'Verde', 'Amarelo', 'Marrom']) {
      expect(names).toContain(expected);
    }
    expect(isValidColor('Verde')).toBe(true);
    expect(isValidColor('Roxo Neon')).toBe(false);
  });

  it('gera pelo menos 15 anos até o ano vigente + 1', () => {
    const years = vehicleYears();
    const current = new Date().getFullYear();
    expect(years.length).toBeGreaterThanOrEqual(17);
    expect(years[0]).toBe(String(current + 1));
    expect(years).toContain(String(current - 15));
    expect(isValidVehicleYear(String(current))).toBe(true);
    expect(isValidVehicleYear(String(current - 16))).toBe(false);
  });
});
