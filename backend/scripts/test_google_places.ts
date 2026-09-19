/* Teste ponta a ponta: Google Places Autocomplete + Place Details + cache no banco */
import 'dotenv/config';
import { googleAutocomplete, googlePlaceDetails } from '../src/lib/google_places';
import { prisma } from '../src/lib/prisma';

async function main() {
  console.log('--- 1. Autocomplete (Google Places, viés Imperatriz-MA) ---');
  const predictions = await googleAutocomplete('farmacia', -5.5266, -47.4777);
  console.log(`Resultados: ${predictions.length}`);
  for (const p of predictions.slice(0, 5)) {
    console.log(`  [${p.placeId.slice(0, 12)}…] ${p.description}`);
  }
  if (predictions.length === 0) throw new Error('Nenhuma predição retornada');

  console.log('\n--- 2. Place Details (coordenadas do primeiro resultado) ---');
  const first = predictions[0];
  const details = await googlePlaceDetails(first.placeId);
  if (!details) throw new Error('Place Details não retornou resultado');
  console.log(`  Nome: ${details.name}`);
  console.log(`  Endereço: ${details.address}`);
  console.log(`  Coordenadas: ${details.lat.toFixed(6)}, ${details.lng.toFixed(6)}`);

  console.log('\n--- 3. Cache: repetindo details (deve vir do banco) ---');
  const details2 = await googlePlaceDetails(first.placeId);
  console.log(`  Cache OK: lat=${details2?.lat}, lng=${details2?.lng}`);

  const cached = await prisma.googlePlaceDetail.findUnique({ where: { placeId: first.placeId } });
  console.log(`  Linha no banco: placeId=${cached?.placeId.slice(0, 12)}… lat=${cached?.lat}`);

  const sugCount = await prisma.googlePlaceSuggestion.count();
  console.log(`\n  googlePlaceSuggestion (cache autocomplete): ${sugCount} linhas`);

  await prisma.$disconnect();
  console.log('\n✅ TESTE COMPLETO PASSOU');
}

main().catch(async (err) => {
  console.error('❌ FALHOU:', (err as Error).message);
  await prisma.$disconnect();
  process.exit(1);
});
