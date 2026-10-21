import { Prisma } from '@prisma/client';
import { prisma } from './prisma';

export interface PublicPlaceLinkInput {
  placeId: string;
  name: string;
  address: string;
  group: string;
  category: string | null;
  types: string[];
  lat: number | null;
  lng: number | null;
}

function slugify(value: string): string {
  return value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 80)
    .replace(/-+$/g, '') || 'estabelecimento';
}

export async function createOrUpdatePublicPlaceLink(input: PublicPlaceLinkInput) {
  const existing = await prisma.publicPlaceLink.findUnique({
    where: { placeId: input.placeId },
  });
  if (existing) {
    return prisma.publicPlaceLink.update({
      where: { placeId: input.placeId },
      data: {
        name: input.name,
        address: input.address,
        group: input.group,
        category: input.category,
        types: input.types,
        lat: input.lat,
        lng: input.lng,
      },
    });
  }

  const baseSlug = slugify(input.name);
  for (let suffix = 1; suffix < 10_000; suffix++) {
    const slug = suffix === 1 ? baseSlug : `${baseSlug}-${suffix}`;
    try {
      return await prisma.publicPlaceLink.create({
        data: { ...input, slug },
      });
    } catch (error) {
      if (!(error instanceof Prisma.PrismaClientKnownRequestError) || error.code !== 'P2002') {
        throw error;
      }

      const samePlace = await prisma.publicPlaceLink.findUnique({
        where: { placeId: input.placeId },
      });
      if (samePlace) {
        return prisma.publicPlaceLink.update({
          where: { placeId: input.placeId },
          data: {
            name: input.name,
            address: input.address,
            group: input.group,
            category: input.category,
            types: input.types,
            lat: input.lat,
            lng: input.lng,
          },
        });
      }
      const slugOwner = await prisma.publicPlaceLink.findUnique({ where: { slug } });
      if (!slugOwner) throw error;
    }
  }

  throw new Error('Não foi possível reservar um endereço público para a loja.');
}
