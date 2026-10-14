// Cardápios da "place page" (marketplace) — idempotente.
// Lê prisma/data/menus/*.json e faz upsert por placeKey; reexecuções apenas
// atualizam payload/coordenadas sem duplicar registros.
import { PrismaClient } from '@prisma/client';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

const prisma = new PrismaClient();

interface MenuDoc {
  placeKey: string;
  name: string;
  lat?: number;
  lng?: number;
  source?: string;
  sourceLabel?: string;
  categories: unknown;
}

async function main() {
  const dir = join(__dirname, 'data/menus');
  const files = readdirSync(dir).filter((f) => f.endsWith('.json'));
  if (files.length === 0) throw new Error(`Nenhum cardápio em ${dir}`);

  for (const file of files) {
    const doc = JSON.parse(readFileSync(join(dir, file), 'utf8')) as MenuDoc;
    if (!doc.placeKey || !doc.name || !Array.isArray(doc.categories) || doc.categories.length === 0) {
      throw new Error(`Cardápio inválido: ${file}`);
    }
    const itemCount = doc.categories.reduce(
      (acc: number, c) => acc + (Array.isArray((c as { items?: unknown[] }).items)
        ? ((c as { items: unknown[] }).items).length : 0),
      0,
    );
    if (itemCount === 0) throw new Error(`Cardápio sem itens: ${file}`);

    const { placeKey, name, lat, lng, ...payload } = doc;
    await prisma.placeMenu.upsert({
      where: { placeKey },
      create: { placeKey, name, lat: lat ?? null, lng: lng ?? null, payload },
      update: { name, lat: lat ?? null, lng: lng ?? null, payload, active: true },
    });
    console.log(`✅ ${placeKey} — ${doc.categories.length} categorias, ${itemCount} itens`);
  }
}

main()
  .catch((e) => { console.error(e); process.exit(1); })
  .finally(() => prisma.$disconnect());