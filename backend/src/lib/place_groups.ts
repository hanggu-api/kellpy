// ── Grupos de lugar (Parte 1) ───────────────────────────────────────────────
// Centraliza a regra "qual página abrir" para o autocomplete:
//  food = estabelecimento de comida preparada → feed social
//  pharmacy = farmácia/drogaria → página Farmácia
//  fuel = posto de combustível → página Posto
//  hotel = hotel/motel/pousada → página Hotel
//  generic = todo o resto (endereço, clínica, academia, etc.) → página genérica
//
// Farmácia A e Farmácia B usam o MESMO layout, mudando só o banco.
// Restaurantes, lanchonetes e negócios similares usam o feed social.

export type PlaceGroup = 'food' | 'pharmacy' | 'fuel' | 'hotel' | 'generic';

export const PLACE_GROUPS: PlaceGroup[] = ['food', 'pharmacy', 'fuel', 'hotel', 'generic'];

const FOOD_RE = /restaurant|food|cafe|coffee|bakery|pizza|burger|sandwich|steak|dessert|donut|(?:^|[^a-z])bar(?:$|[^a-z])|tea[_ ]house|snack[_ ]bar|juice[_ ]bar|lanchonete|restaurante|padaria|cafeteria|pizzaria|comida|lanche|bebida|fast[_ ]food|meal[_ ]takeaway|meal[_ ]delivery|espetinho|acai|sorveteria|hamburgueria|diner|cuisine|ice[_ ]cream|food[_ ]court|churrascaria|barbecue/i;
const PHARMACY_RE = /pharmacy|drugstore|drogaria|farm[aá]cia|remedio|medicamento/i;
const FUEL_RE = /gas[_ ]station|fuel|posto|gasolina|combust[ií]vel|abastec/i;
const HOTEL_RE = /hotel|lodging|hostel|motel|pousada|guest_house/i;

function normalize(value: string | null | undefined): string {
  return (value ?? '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
}

/** Resolve o grupo a partir dos tipos do provedor + categoria da IA/catálogo. */
export function resolvePlaceGroup(
  types: string[] = [],
  category?: string | null,
  extraText?: string | null,
): PlaceGroup {
  const haystack = [
    ...types.map((t) => normalize(t)),
    normalize(category),
    normalize(extraText),
  ].join(' | ').replace(/_/g, ' ');
  if (!haystack.replace(/[ |]/g, '').length) return 'generic';
  if (PHARMACY_RE.test(haystack)) return 'pharmacy';
  if (FUEL_RE.test(haystack)) return 'fuel';
  if (HOTEL_RE.test(haystack)) return 'hotel';
  if (FOOD_RE.test(haystack)) return 'food';
  return 'generic';
}

/** Rótulo pt-BR do grupo (usado no autocomplete e nas páginas). */
export function placeGroupLabel(group: PlaceGroup): string {
  switch (group) {
    case 'food':
      return 'Comida';
    case 'pharmacy':
      return 'Farmácia';
    case 'fuel':
      return 'Posto';
    case 'hotel':
      return 'Hotel';
    default:
      return 'Local';
  }
}
