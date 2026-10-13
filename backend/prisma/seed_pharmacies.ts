// Farmácias reais de Imperatriz-MA — pesquisa web + OpenStreetMap.
// Coordenadas validadas no OSM; endereço/bairro/CEP do reverse geocode.
// Telefones/sites: só oficiais públicos das redes. Campos vazios = não confirmado.
import { PrismaClient } from '@prisma/client';
import { latLngToCell } from 'h3-js';

const prisma = new PrismaClient();

type SeedPharmacy = {
  name: string;
  address: string;
  neighborhood?: string;
  zipCode?: string;
  phone?: string;
  website?: string;
  instagram?: string;
  logoUrl?: string;
  lat: number;
  lng: number;
  source: string;
};

const PHARMACIES: SeedPharmacy[] = [
  {
    name: 'Drogaria Pague Menos — Centro (Rua Alagoas)',
    address: 'Rua Alagoas, Centro',
    neighborhood: 'Centro',
    zipCode: '65919-170',
    website: 'https://www.paguemenos.com.br',
    logoUrl: 'https://paguemenos.vtexassets.com/assets/vtex.file-manager-graphql/images/84b4424f-4ef4-4416-b7e2-b99e0bb85b36___68269e20361759a8824dbee847873a53.svg',
    instagram: 'https://www.instagram.com/farmaciaspaguemenos',
    lat: -5.5248055,
    lng: -47.4754787,
    source: 'osm:node/2632361166 + nominatim reverse',
  },
  {
    name: 'Drogaria Extra Farma — Beira-Rio (Rua Paraíba)',
    address: 'Rua Paraíba, Beira-Rio, Centro',
    neighborhood: 'Beira-Rio',
    zipCode: '65903-320',
    website: 'https://www.extrafarma.com.br',
    logoUrl: 'https://extrafarmav2.vtexassets.com/arquivos/logo-extrafarma.svg',
    instagram: 'https://www.instagram.com/extrafarma',
    lat: -5.5260875,
    lng: -47.4770553,
    source: 'osm:node/2632361164 + nominatim reverse',
  },
  {
    name: 'Drogaria Big Bem — Centro (Rua Piauí)',
    address: 'Rua Piauí, Centro',
    neighborhood: 'Centro',
    zipCode: '65901-590',
    lat: -5.5183501,
    lng: -47.4864,
    source: 'osm:node/1900425066 + nominatim reverse',
  },
  {
    name: 'Drogaria Alves — Vila Lobão (Av. Marechal Rondon)',
    address: 'Rua Marechal Rondon, Vila Lobão',
    neighborhood: 'Vila Lobão',
    zipCode: '65910-130',
    lat: -5.5086007,
    lng: -47.4649921,
    source: 'osm:node/9939265446 + nominatim reverse',
  },
  {
    name: 'Drogaria Juline — Santa Rita (Rua Bom Jesus, 765)',
    address: 'Rua Bom Jesus, 765, Cinco Irmãos — Santa Rita',
    neighborhood: 'Santa Rita',
    zipCode: '65919-000',
    lat: -5.4981888,
    lng: -47.4856721,
    source: 'osm:node/10220778917 + nominatim reverse',
  },
  {
    name: 'Farmácia Centro — Rua Ceará',
    address: 'Rua Ceará, Centro',
    neighborhood: 'Centro',
    zipCode: '65907-330',
    lat: -5.5140754,
    lng: -47.4882194,
    source: 'osm:node/1888750032 + nominatim reverse',
  },
  {
    name: 'Farmácia Ceará — Centro',
    address: 'Rua Ceará, Centro',
    neighborhood: 'Centro',
    zipCode: '65907-330',
    lat: -5.5176605,
    lng: -47.4856006,
    source: 'osm:node/1888750785 + nominatim reverse',
  },
  {
    name: 'Farmácia Nova Imperatriz — Av. Bernardo Sayão',
    address: 'Avenida Bernardo Sayão, Nova Imperatriz',
    neighborhood: 'Nova Imperatriz',
    zipCode: '65907-005',
    lat: -5.5175403,
    lng: -47.485437,
    source: 'osm:node/1888751129 + nominatim reverse',
  },
  {
    name: 'Farmácia do Trabalhador — Sítio Novo (região)',
    address: 'Sítio Novo do Tocantins — região de Imperatriz',
    neighborhood: 'Sítio Novo do Tocantins',
    zipCode: '77940-000',
    lat: -5.6033973,
    lng: -47.6399009,
    source: 'osm:node/9545274948',
  },
  {
    name: 'Vitta Farma Popular 24hs — Vila Redenção I (Av. Caiçara)',
    address: 'Avenida Caiçara, 14, Vila Redenção I',
    neighborhood: 'Vila Redenção I',
    zipCode: '65910-440',
    phone: '991140967',
    website:
      'https://www.ifood.com.br/delivery/imperatriz-ma/vitta-farma-popular-24hs-vila-redencao-i/6cef6108-8c0b-47f1-8bb5-a8aabeb7345f',
    logoUrl:
      'https://static.ifood-static.com.br/image/upload/t_thumbnail/logosgde/6cef6108-8c0b-47f1-8bb5-a8aabeb7345f/202607031500_Rbfz_.jpeg',
    lat: -5.50941,
    lng: -47.456287,
    source: 'ifood:6cef6108-8c0b-47f1-8bb5-a8aabeb7345f + pagina salva Vitta Farma Popular 24hs',
  },
];
const MEDICINES = [
  { name: 'Dipirona 500mg/ml gotas 20ml', dosage: '500mg/ml', category: 'analgésico' },
  { name: 'Paracetamol 750mg c/20', dosage: '750mg', category: 'analgésico' },
  { name: 'Ibuprofeno 400mg c/10', dosage: '400mg', category: 'anti-inflamatório' },
  { name: 'Amoxicilina 500mg c/21', dosage: '500mg', category: 'antibiótico' },
  { name: 'Losartana 50mg c/30', dosage: '50mg', category: 'pressão' },
  { name: 'Omeprazol 20mg c/28', dosage: '20mg', category: 'gástrico' },
  { name: 'Vitamina C 1g c/10', dosage: '1g', category: 'vitamina' },
  { name: 'Álcool 70% 1L', dosage: '70%', category: 'higiene' },
];

async function main() {
  let upserts = 0;
  for (const p of PHARMACIES) {
    const existing = await prisma.pharmacy.findFirst({ where: { name: p.name } });
    const data = {
      address: p.address,
      neighborhood: p.neighborhood ?? null,
      city: p.zipCode === '77940-000' ? 'Sítio Novo do Tocantins' : 'Imperatriz',
      state: p.zipCode === '77940-000' ? 'TO' : 'MA',
      zipCode: p.zipCode ?? null,
      phone: p.phone ?? null,
      website: p.website ?? null,
      instagram: p.instagram ?? null,
      ...(p.logoUrl ? { logoUrl: p.logoUrl } : {}),
      lat: p.lat,
      lng: p.lng,
      h3Cell: latLngToCell(p.lat, p.lng, 7),
      open: true,
      source: p.source,
    };
    if (existing) {
      await prisma.pharmacy.update({ where: { id: existing.id }, data });
    } else {
      await prisma.pharmacy.create({ data: { name: p.name, ...data } });
    }
    upserts++;
  }
  console.log(`Farmacias: ${upserts} registros (Imperatriz-MA)`);

  let meds = 0;
  for (const m of MEDICINES) {
    const existing = await prisma.medicine.findFirst({ where: { name: m.name } });
    if (!existing) {
      await prisma.medicine.create({ data: { ...m, active: true } });
      meds++;
    }
  }
  console.log(`Remedios: ${meds} novos`);

  // O catálogo não comprova disponibilidade: ofertas demo são só opt-in local.
  if (process.env.NODE_ENV === 'production' || !process.argv.includes('--demo')) {
    console.log('Sem preços ou estoques fictícios. Consulte a disponibilidade na farmácia.');
    return;
  }

  const pharmacies = await prisma.pharmacy.findMany({
    where: { city: 'Imperatriz', open: true },
    select: { id: true },
  });
  const medicines = await prisma.medicine.findMany({
    where: { active: true },
    select: { id: true },
  });
  let stocks = 0;
  for (const ph of pharmacies) {
    for (const med of medicines) {
      const price = 8 + ((ph.id.charCodeAt(0) + med.id.charCodeAt(0)) % 60);
      await prisma.pharmacyStock.upsert({
        where: { pharmacyId_medicineId: { pharmacyId: ph.id, medicineId: med.id } },
        create: { pharmacyId: ph.id, medicineId: med.id, price, inStock: true },
        update: { inStock: true },
      });
      stocks++;
    }
  }
  console.log(`Estoque demo: ${stocks} vinculos farmacia x remedio`);
}

main()
  .catch((e) => {
    console.error('Erro no seed de farmacias:', e);
    process.exit(1);
  })
  .finally(() => prisma.$disconnect());
