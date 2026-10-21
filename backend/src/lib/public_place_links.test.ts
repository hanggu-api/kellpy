import { Prisma } from '@prisma/client';
import { beforeEach, expect, it, vi } from 'vitest';
import { prisma } from './prisma';
import { createOrUpdatePublicPlaceLink } from './public_place_links';

vi.mock('./prisma', () => ({
  prisma: {
    publicPlaceLink: {
      findUnique: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
    },
  },
}));

const input = {
  placeId: 'google-place-id',
  name: 'Café São Luís',
  address: 'Centro',
  group: 'food',
  category: 'Restaurante',
  types: ['restaurant'],
  lat: -5.5,
  lng: -47.4,
};

beforeEach(() => vi.clearAllMocks());

it('cria um slug legível e guarda os dados do estabelecimento', async () => {
  vi.mocked(prisma.publicPlaceLink.findUnique).mockResolvedValue(null);
  vi.mocked(prisma.publicPlaceLink.create).mockImplementation(async ({ data }) => ({
    id: 'link-id',
    ...data,
    createdAt: new Date(),
    updatedAt: new Date(),
  }));

  const result = await createOrUpdatePublicPlaceLink(input);

  expect(result.slug).toBe('cafe-sao-luis');
  expect(result.placeId).toBe(input.placeId);
});

it('mantém o slug original quando o nome do estabelecimento muda', async () => {
  vi.mocked(prisma.publicPlaceLink.findUnique).mockResolvedValue({
    id: 'link-id',
    slug: 'nome-original',
    ...input,
    createdAt: new Date(),
    updatedAt: new Date(),
  });
  vi.mocked(prisma.publicPlaceLink.update).mockImplementation(async ({ data }) => ({
    id: 'link-id',
    slug: 'nome-original',
    ...input,
    ...data,
    createdAt: new Date(),
    updatedAt: new Date(),
  }));

  const result = await createOrUpdatePublicPlaceLink({
    ...input,
    name: 'Novo nome',
  });

  expect(result.slug).toBe('nome-original');
  expect(result.name).toBe('Novo nome');
  expect(prisma.publicPlaceLink.create).not.toHaveBeenCalled();
});

it('escolhe o próximo slug quando outro estabelecimento já usa o nome', async () => {
  const slugOwner = {
    id: 'other-link',
    slug: 'cafe-sao-luis',
    placeId: 'other-place-id',
    name: 'Outro estabelecimento',
    address: '',
    group: 'food',
    category: null,
    types: [],
    lat: null,
    lng: null,
    createdAt: new Date(),
    updatedAt: new Date(),
  };
  vi.mocked(prisma.publicPlaceLink.findUnique)
    .mockResolvedValueOnce(null)
    .mockResolvedValueOnce(null)
    .mockResolvedValueOnce(slugOwner);
  vi.mocked(prisma.publicPlaceLink.create)
    .mockRejectedValueOnce(
      new Prisma.PrismaClientKnownRequestError('Unique constraint failed', {
        code: 'P2002',
        clientVersion: 'test',
      }),
    )
    .mockImplementationOnce(async ({ data }) => ({
      id: 'link-id',
      ...data,
      createdAt: new Date(),
      updatedAt: new Date(),
    }));

  const result = await createOrUpdatePublicPlaceLink(input);

  expect(result.slug).toBe('cafe-sao-luis-2');
});
