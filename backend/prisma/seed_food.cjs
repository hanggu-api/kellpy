// Diretório OSM: sem cardápio, preços ou disponibilidade presumidos.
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
  // Reexecuções não sobrescrevem contatos corrigidos manualmente nem reativam locais.
  const result = await prisma.foodPlace.createMany({
    data: catalog.places.map((place) => ({ ...place, fetchedAt: new Date(catalog.fetchedAt) })),
    skipDuplicates: true,
  });
  console.log(JSON.stringify({ imported: result.count, catalog: catalog.places.length,
    total: await prisma.foodPlace.count() }));
}
main().catch((error) => { console.error(error); process.exitCode = 1; })
  .finally(() => prisma.$disconnect());
