/// Catálogo de veículos — fonte única para app (via /api/v1/vehicle-catalog)
/// e validação no backend. Espelha app_flutter/lib/data/vehicle_catalog.dart.

export interface VehicleColorEntry {
  name: string;
  hex: string;
}

export const vehicleBrandsByType: Record<string, string[]> = {
  moto: ['Honda', 'Yamaha', 'Suzuki', 'Bajaj', 'Dafra', 'Kawasaki'],
  carro: [
    'Chevrolet',
    'Fiat',
    'Volkswagen',
    'Toyota',
    'Hyundai',
    'Honda',
    'Renault',
    'Nissan',
    'Jeep',
    'Ford',
  ],
};

export const vehicleModelsByBrand: Record<string, string[]> = {
  Honda: [
    'CG 160 Fan', 'CG 160 Titan', 'Biz 125', 'Pop 110i', 'NXR 160 Bros',
    'XRE 190', 'CB 300F Twister', 'PCX 160',
    'Civic', 'City', 'HR-V', 'WR-V',
  ],
  Yamaha: [
    'Factor 125', 'Factor 150', 'Fazer 250', 'Crosser 150',
    'Lander 250', 'NMax 160', 'Neo 125', 'Fluo 125',
  ],
  Suzuki: ['Burgman 125', 'GSX 150', 'Gixxer 250', 'V-Strom 160'],
  Bajaj: ['Pulsar N150', 'Pulsar N250', 'Dominar 160', 'Dominar 200', 'Dominar 400'],
  Dafra: ['NH 150', 'NH 190', 'Cruisym 150', 'Maxsym 400'],
  Kawasaki: ['Ninja 300', 'Z400', 'Versys-X 300'],
  Chevrolet: ['Onix', 'Onix Plus', 'Tracker', 'Spin', 'Montana'],
  Fiat: ['Argo', 'Mobi', 'Cronos', 'Pulse', 'Fastback', 'Strada', 'Toro'],
  Volkswagen: ['Gol', 'Polo', 'Virtus', 'Nivus', 'T-Cross', 'Saveiro'],
  Toyota: ['Corolla', 'Corolla Cross', 'Yaris', 'Hilux', 'Etios'],
  Hyundai: ['HB20', 'HB20S', 'Creta', 'Tucson'],
  Renault: ['Kwid', 'Sandero', 'Logan', 'Duster', 'Oroch'],
  Nissan: ['Versa', 'Kicks', 'Frontier'],
  Jeep: ['Renegade', 'Compass', 'Commander'],
  Ford: ['Ka', 'EcoSport', 'Ranger'],
};

export const vehicleColors: VehicleColorEntry[] = [
  { name: 'Preto', hex: '#111111' },
  { name: 'Branco', hex: '#FFFFFF' },
  { name: 'Prata', hex: '#C0C0C0' },
  { name: 'Cinza', hex: '#808080' },
  { name: 'Vermelho', hex: '#D32F2F' },
  { name: 'Azul', hex: '#1976D2' },
  { name: 'Verde', hex: '#2E7D32' },
  { name: 'Amarelo', hex: '#FFC107' },
  { name: 'Marrom', hex: '#795548' },
  { name: 'Bege', hex: '#D7CCC8' },
  { name: 'Dourado', hex: '#B8860B' },
  { name: 'Laranja', hex: '#F57C00' },
  { name: 'Rosa', hex: '#EC407A' },
  { name: 'Roxo', hex: '#7B1FA2' },
  { name: 'Vinho', hex: '#6D1A2D' },
];

const motoKeywords = ['CG', 'Biz', 'Pop', 'Bros', 'XRE', 'Twister', 'PCX', 'NXR', 'CB '];

function isMotoModel(model: string): boolean {
  return motoKeywords.some((k) => model.includes(k));
}

export function modelsForBrand(brand: string, type?: string): string[] {
  const all = vehicleModelsByBrand[brand] ?? [];
  if (!type || brand !== 'Honda') return all;
  const wantMoto = type === 'moto';
  return all.filter((m) => isMotoModel(m) === wantMoto);
}

/** Últimos 15 anos + ano seguinte (modelo novo). */
export function vehicleYears(count = 17): string[] {
  const current = new Date().getFullYear();
  return Array.from({ length: count }, (_, i) => String(current + 1 - i));
}

export function isValidVehicleYear(year: string | undefined): boolean {
  if (!year) return true; // opcional — zod trata obrigatoriedade
  if (!/^(19|20)\d{2}$/.test(year)) return false;
  const current = new Date().getFullYear();
  const value = Number(year);
  return value >= current - 15 && value <= current + 1;
}

export function isValidColor(color: string | undefined): boolean {
  if (!color) return true;
  return vehicleColors.some((c) => c.name === color);
}

export function isValidModelForBrand(brand: string | undefined, model: string | undefined, type?: string): boolean {
  if (!brand || !model) return true;
  return modelsForBrand(brand, type).includes(model);
}
