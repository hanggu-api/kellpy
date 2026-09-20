// Normaliza as categorias de alimentação do catálogo (ImportedPlace) para o
// enum canônico usado por /food/nearby e pelos chips do app:
//   restaurant | fast_food | burger | pizza | cafe | bakery | ice_cream |
//   pub | food_court | acai | espetinho
// Regras de nome têm prioridade (ex.: "Espetinho da Neide" marcado como
// 'restaurant' vira 'espetinho'; "Açaí da Duda" como 'snack_bar' vira 'acai').
// Idempotente: pode rodar quantas vezes quiser.
// Uso: node prisma/reclassify_food.cjs [--dry]
require('dotenv').config();
const { PrismaClient } = require('@prisma/client');
const prisma = new PrismaClient();
const dry = process.argv.includes('--dry');

// Categorias brutas (Google Places / importações) que fazem parte de "Comer".
const CATEGORY_MAP = {
  hamburger_restaurant: 'burger',
  pizza_restaurant: 'pizza',
  pizza_delivery: 'pizza',
  acai_shop: 'acai',
  barbecue_restaurant: 'espetinho',
  mongolian_barbecue_restaurant: 'espetinho',
  bar_and_grill: 'espetinho',
  kebab_shop: 'espetinho',
  barbecue_area: 'espetinho',
  ice_cream_shop: 'ice_cream',
  dessert_shop: 'ice_cream',
  dessert_restaurant: 'ice_cream',
  candy_store: 'ice_cream',
  bakery: 'bakery',
  pastry_shop: 'bakery',
  cake_shop: 'bakery',
  donut_shop: 'bakery',
  confectionery: 'bakery',
  coffee_shop: 'cafe',
  cafe: 'cafe',
  fast_food_restaurant: 'fast_food',
  snack_bar: 'fast_food',
  meal_delivery: 'fast_food',
  chicken_restaurant: 'fast_food',
  sandwich_shop: 'fast_food',
  noodle_shop: 'fast_food',
  diner: 'fast_food',
  bar: 'pub',
  cocktail_bar: 'pub',
  lounge_bar: 'pub',
  pub: 'pub',
  sports_bar: 'pub',
  gastropub: 'pub',
  wine_bar: 'pub',
  oyster_bar_restaurant: 'pub',
  food_court: 'food_court',
};
const RESTAURANT_SOURCES = [
  'restaurant', 'food', 'japanese_restaurant', 'sushi_restaurant',
  'brazilian_restaurant', 'buffet_restaurant', 'family_restaurant',
  'italian_restaurant', 'seafood_restaurant', 'soup_restaurant', 'bistro',
  'middle_eastern_restaurant', 'steak_house', 'vegetarian_restaurant',
  'basque_restaurant', 'breakfast_restaurant', 'health_food_store',
];
for (const key of RESTAURANT_SOURCES) CATEGORY_MAP[key] = 'restaurant';

// Ordem importa: tipo específico ganha do genérico e da combinação
// ("Hamburgueria & Pizzaria" → burger; "Padaria & Sorveteria" → bakery).
const NAME_RULES = [
  [/espetinh|espeto|churrasc|na brasa|assado|kebab|shawa?rma/, 'espetinho'],
  [/hamburgu|amburgu|burger|hanburge|x-?burg/, 'burger'],
  [/pizz/, 'pizza'],
  [/açaí|acai/, 'acai'],
  [/padaria|pão|confeitaria|pastelaria|salgado/, 'bakery'],
  [/sorvete|gelad|picolé|popsicle/, 'ice_cream'],
  [/lanche|lanchonete|hot ?dog|cachorro quente|pastel|tapioca|crepe|sanduich|food truck/, 'fast_food'],
  [/café|cafeteria|coffee/, 'cafe'],
  [/\bbar\b|\bpub\b|boteco|cervejaria|chopperia/, 'pub'],
];

// Categorias ambíguas: só recategoriza se o nome indicar o tipo.
const AMBIGUOUS = ['point_of_interest', 'live_music_venue', 'store'];

const normalize = (s) => (s ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');

function classify(place) {
  const name = normalize(place.name);
  for (const [pattern, category] of NAME_RULES) {
    if (pattern.test(name)) return category;
  }
  if (AMBIGUOUS.includes(place.category)) return null; // nome não indica comida: não mexer
  if (CATEGORY_MAP[place.category]) return CATEGORY_MAP[place.category];
  return null; // categoria fora do escopo de comida (shopping, health...): não mexer
}

(async () => {
  const places = await prisma.importedPlace.findMany({
    where: { category: { in: [...Object.keys(CATEGORY_MAP), ...AMBIGUOUS] } },
    orderBy: [{ createdAt: 'asc' }],
  });
  console.log('lugares de alimentação:', places.length);

  let updated = 0, unchanged = 0, skipped = 0;
  const changes = {};
  for (const place of places) {
    const category = classify(place);
    if (!category) { skipped++; continue; }
    if (category === place.category) { unchanged++; continue; }
    changes[`${place.category} → ${category}`] = (changes[`${place.category} → ${category}`] ?? 0) + 1;
    if (!dry) {
      await prisma.importedPlace.update({ where: { id: place.id }, data: { category } });
    }
    updated++;
  }
  console.log(`recategorizados: ${updated} | já corretos: ${unchanged} | fora do escopo: ${skipped}`);
  console.log('mudanças:', JSON.stringify(changes, null, 1));

  // Duplicatas óbvias (mesmo nome normalizado a menos de 150 m): mantém o mais
  // completo (telefone/site/CEP) e antigo; desativa os demais para a lista não
  // mostrar o mesmo lugar duas vezes. Varre todos os ativos de alimentação.
  if (!dry) {
    const all = await prisma.importedPlace.findMany({
      where: { active: true, category: { in: [...new Set(Object.values(CATEGORY_MAP))] } },
      orderBy: [{ createdAt: 'asc' }],
    });
    const groups = new Map();
    for (const place of all) {
      const key = normalize(place.name).replace(/[^a-z0-9]/g, '');
      if (!key) continue;
      groups.set(key, [...(groups.get(key) ?? []), place]);
    }
    let deactivated = 0;
    for (const [, group] of groups) {
      if (group.length < 2) continue;
      const score = (p) => (p.phone ? 2 : 0) + (p.website ? 2 : 0) + (p.postcode ? 1 : 0);
      const ranked = group.sort((a, b) => score(b) - score(a)
        || a.createdAt.getTime() - b.createdAt.getTime());
      const keep = ranked[0];
      for (const other of ranked.slice(1)) {
        const dLat = (other.lat - keep.lat) * 111000;
        const dLng = (other.lng - keep.lng) * 111000 * Math.cos(keep.lat * Math.PI / 180);
        if (Math.hypot(dLat, dLng) < 150) {
          await prisma.importedPlace.update({ where: { id: other.id }, data: { active: false } });
          deactivated++;
        }
      }
    }
    console.log('duplicatas desativadas:', deactivated);
  }

  if (!dry) {
    const final = await prisma.importedPlace.groupBy({ by: ['category'], _count: { id: true }, where: { active: true } });
    console.log('catálogo final (ativos):', JSON.stringify(final
      .sort((a, b) => b._count.id - a._count.id).map((g) => `${g.category}:${g._count.id}`)));
  }
})().catch((error) => { console.error(error); process.exitCode = 1; })
  .finally(() => prisma.$disconnect());

