import { describe, expect, it, vi } from 'vitest';

const prismaMock = vi.hoisted(() => ({
  importedPlace: {
    findUnique: vi.fn(),
    findFirst: vi.fn(),
    findMany: vi.fn(),
  },
}));

vi.mock('./prisma', () => ({ prisma: prismaMock }));
vi.mock('./google_search', () => ({
  googlePlaceProfile: vi.fn(),
  placesConfigured: () => false,
}));

import { getPlaceProfile } from './place_profile';

describe('getPlaceProfile', () => {
  it('uses the saved profile photo only for Restaurante Smille Foods', async () => {
    const profile = await getPlaceProfile({
      placeId: 'osm:restaurant-1',
      fallbackName: 'Restaurante Smille Foods',
    });
    const otherPlace = await getPlaceProfile({
      placeId: 'osm:restaurant-2',
      fallbackName: 'Outro Restaurante',
    });

    expect(profile.profileImageUrl).toBe(
      '/geo/places/menu/photo/smille_foods_profile.png',
    );
    expect(otherPlace.profileImageUrl).toBeNull();
  });

  it('recognizes the restaurant name returned without its category prefix', async () => {
    const profile = await getPlaceProfile({
      placeId: 'osm:restaurant-1',
      fallbackName: 'Smille Foods',
    });

    expect(profile.profileImageUrl).toBe(
      '/geo/places/menu/photo/smille_foods_profile.png',
    );
  });
});
