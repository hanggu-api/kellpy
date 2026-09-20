// Diretório OSM: sem cardápio, preços ou disponibilidade presumidos.
// Importa o catálogo para ImportedPlace (tabela usada por /food/nearby).
// Idempotente: cada lugar é referenciado por sourceId (googlePlaceId), e
// reexecuções atualizam campos públicos sem reativar locais desativados.
require('dotenv').config();
const { PrismaClient } = require('@prisma/client');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const prisma = new PrismaClient();

async function main() {
  const catalog = JSON.parse(readFileSync(join(__dirname, 'data/food_imperatriz.json'), 'utf8'));
  const seen = new Set();
  for (const place of catalog.places) {
    if (!place.name || !place.sourceId || seen.has(place.sourceId)
        || place.city !== 'Imperatriz' || !Number.isFinite(place.lat)
        || !Number.isFinite(place.lng) || !place.sourceUrl.startsWith('https://www.openstreetmap.org/')) {
      throw new Error('Cadastro inválido ou duplicado: ' + place.sourceId);
    }
    seen.add(place.sourceId);
  }
  let imported = 0, updated = 0;
  for (const place of catalog.places) {
    const data = {
      name: place.name,
      address: place.address,
      neighborhood: place.neighborhood ?? null,
      city: place.city,
      state: place.state,
      postcode: place.zipCode ?? null,
      lat: place.lat,
      lng: place.lng,
      category: place.category,
      phone: place.phone ?? null,
      website: place.website ?? null,
      openingHours: place.openingHours ?? null,
      source: 'osm_overpass',
      cityContext: 'Imperatriz-MA',
    };
    const existing = await prisma.importedPlace.findUnique({ where: { googlePlaceId: place.sourceId } });
    if (existing) {
      // Reexecuções não sobrescrevem contatos corrigidos manualmente nem reativam locais.
      await prisma.importedPlace.update({ where: { id: existing.id }, data: {
        name: data.name, lat: data.lat, lng: data.lng, category: data.category,
        openingHours: data.openingHours,
      } });
      updated++;
    } else {
      await prisma.importedPlace.create({ data: { ...data, googlePlaceId: place.sourceId } });
      imported++;
    }
  }
  console.log(JSON.stringify({
    imported, updated,
    total: await prisma.importedPlace.count(),
  }));
}
main().catch((error) => { console.error(error); process.exitCode = 1; })
  .finally(() => prisma.$disconnect());
