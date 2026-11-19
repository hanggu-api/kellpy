import { describe, expect, it } from 'vitest';
import type { D1Database } from '@cloudflare/workers-types';

import { handleStorefrontRequest } from './storefrontWorker';

const store = {
  id: 'store-1',
  slug: 'loja-central',
  type: 'market',
  status: 'active',
  name: 'Loja Central',
  description: null,
  whatsapp: null,
  deliveryEnabled: 0,
  deliveryFeeCents: 0,
  deliveryFeeMode: 'FIXED',
  deliveryFreeDistanceMeters: 0,
  bookingEnabled: 0,
  heroImage: null,
  coverImage: null,
  lat: -5.52,
  lng: -47.48,
  address: 'Centro',
  neighborhood: null,
  city: 'Imperatriz',
  state: 'MA',
  phone: null,
  website: null,
  instagram: null,
  facebook: null,
  placeWhatsapp: null,
  ratingAvg: 4.7,
  ratingCount: 3,
};

function createEnvironment(options: {
  orderStatus?: string;
  reviewChanges?: number;
  orderReview?: Record<string, unknown> | null;
  favoriteProductExists?: boolean;
  explorePlaces?: Array<Record<string, unknown>>;
  importedPlaceColumns?: string[];
  storeColumns?: string[];
} = {}) {
  const queries: string[] = [];
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const database = {
    prepare(sql: string) {
      queries.push(sql);
      const statement = {
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('FROM "StoreOrder"')) {
            return {
              id: 'order-1',
              storeId: store.id,
              status: options.orderStatus ?? 'COMPLETED',
            };
          }
          if (sql.includes('FROM "StoreReview"')) return options.orderReview ?? null;
          if (sql.includes('FROM "Store" s')) return { id: store.id };
          if (sql.includes('FROM "StoreProduct" p')) {
            return options.favoriteProductExists === false
              ? null
              : { id: 'product-1' };
          }
          return null;
        },
        async all() {
          if (sql === 'PRAGMA table_info("ImportedPlace")') {
            const columns = options.importedPlaceColumns ?? [
              "description",
              "categoryName",
              "imageUrl",
              "totalScore",
              "reviewsCount",
            ];
            return { results: columns.map((name) => ({ name })) };
          }
          if (sql === 'PRAGMA table_info("Store")') {
            const columns = options.storeColumns ?? [
              "description",
              "brandColor",
              "logoImage",
            ];
            return { results: columns.map((name) => ({ name })) };
          }
          if (sql.includes('FROM "ImportedPlace" p')) {
            return { results: options.explorePlaces ?? [] };
          }
          if (sql.includes('FROM "Store" s')) return { results: [store] };
          if (sql.includes('FROM "StoreCategory"')) return { results: [] };
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          return { meta: { changes: options.reviewChanges ?? 1 } };
        },
      };
      return statement;
    },
  };
  return {
    env: { DB: database as unknown as D1Database },
    queries,
    statements,
  };
}

function respond(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status });
}

describe('Cloudflare client store features', () => {
  it('includes real aggregate ratings in store search results', async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request('https://api.example/api/v1/stores/search?limit=10'),
      environment.env,
      '/stores/search',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );

    expect(response?.status).toBe(200);
    await expect(response!.json()).resolves.toMatchObject([
      { id: store.id, ratingAvg: 4.7, ratingCount: 3 },
    ]);
    expect(environment.queries[0]).toContain('"StoreReview"');
  });

  it('records one rating only for a completed order owned by the client', async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request('https://api.example/api/v1/client/store-orders/order-1/review', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ rating: 5, comment: 'Ótimo atendimento' }),
      }),
      environment.env,
      '/client/store-orders/order-1/review',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );

    expect(response?.status).toBe(201);
    await expect(response!.json()).resolves.toMatchObject({
      orderId: 'order-1',
      storeId: store.id,
      rating: 5,
      comment: 'Ótimo atendimento',
    });
    expect(environment.statements).toHaveLength(1);
    expect(environment.statements[0]?.sql).toContain(
      `o."status"='COMPLETED'`,
    );
    expect(environment.statements[0]?.sql).toContain(
      'ON CONFLICT("orderId") DO NOTHING',
    );
    expect(environment.statements[0]?.values).toEqual([
      5,
      'Ótimo atendimento',
      expect.any(String),
      'order-1',
      'client-1',
    ]);
  });

  it('rejects reviews for orders that are not completed', async () => {
    const environment = createEnvironment({ orderStatus: 'PREPARING' });
    const response = await handleStorefrontRequest(
      new Request('https://api.example/api/v1/client/store-orders/order-1/review', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ rating: 4 }),
      }),
      environment.env,
      '/client/store-orders/order-1/review',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it('rejects invalid ratings and non-client callers', async () => {
    const invalidRating = createEnvironment();
    const invalidResponse = await handleStorefrontRequest(
      new Request('https://api.example/api/v1/client/store-orders/order-1/review', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ rating: 6 }),
      }),
      invalidRating.env,
      '/client/store-orders/order-1/review',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );
    expect(invalidResponse?.status).toBe(400);

    const nonClient = createEnvironment();
    const forbiddenResponse = await handleStorefrontRequest(
      new Request('https://api.example/api/v1/client/store-orders/order-1/review', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ rating: 5 }),
      }),
      nonClient.env,
      '/client/store-orders/order-1/review',
      { id: 'provider-1', role: 'PROVIDER' },
      respond,
    );
    expect(forbiddenResponse?.status).toBe(403);
    expect(nonClient.statements).toHaveLength(0);
  });

  it('returns the saved rating with the client order list', async () => {
    const environment = createEnvironment({
      orderReview: { rating: 5, comment: 'Excelente' },
    });
    const response = await handleStorefrontRequest(
      new Request('https://api.example/api/v1/client/store-orders'),
      environment.env,
      '/client/store-orders',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(environment.queries[0]).toContain('LEFT JOIN "StoreReview"');
  });

  it('returns only the authenticated client favorites from D1', async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request('https://api.example/api/v1/client/favorites'),
      environment.env,
      '/client/favorites',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );

    expect(response?.status).toBe(200);
    await expect(response!.json()).resolves.toMatchObject({
      stores: [{ id: store.id, name: store.name }],
      products: [],
    });
    expect(environment.queries[0]).toContain('"ClientFavoriteStore"');
    expect(environment.statements).toHaveLength(0);
  });

  it('explores imported places regardless of storefront status with pagination', async () => {
      const environment = createEnvironment({
        explorePlaces: [
          {
            id: 'place-1',
            name: 'Farmácia do Centro',
            description: null,
            address: 'Rua Central, 10',
            neighborhood: 'Centro',
            city: 'Imperatriz',
            state: 'MA',
            lat: -5.52,
            lng: -47.48,
            category: 'pharmacy',
            categoryName: 'pharmacy',
            active: 1,
            phone: null,
            website: null,
            whatsapp: null,
            imageUrl: null,
            totalScore: null,
            reviewsCount: null,
            storeStatus: null,
            storeDescription: null,
            heroImage: null,
            coverImage: null,
            deliveryEnabled: null,
            bookingEnabled: null,
          },
          {
            id: 'place-2',
            name: 'Farmácia do Bairro',
            address: 'Rua do Bairro, 20',
            neighborhood: 'Vila',
            city: 'Imperatriz',
            state: 'MA',
            lat: -5.53,
            lng: -47.49,
            category: 'pharmacy',
            active: 1,
            storeStatus: 'paused',
          },
        ],
      });
      const response = await handleStorefrontRequest(
        new Request(
          'https://api.example/api/v1/places/explore?type=pharmacy&lat=-5.52&lng=-47.48&limit=1&offset=0',
        ),
        environment.env,
        '/places/explore',
        { id: '', role: 'PUBLIC' },
        respond,
      );

      expect(response?.status).toBe(200);
      await expect(response!.json()).resolves.toMatchObject({
        places: [
          {
            id: 'place-1',
            slug: 'place-1',
            status: 'inactive',
            name: 'Farmácia do Centro',
            categoryName: 'pharmacy',
            distanceKm: 0,
          },
        ],
        hasMore: true,
        nextOffset: 1,
      });
      const exploreQuery = environment.queries.find((query) =>
        query.includes('FROM "ImportedPlace" p'),
      );
      expect(exploreQuery).toContain('FROM "ImportedPlace" p');
      expect(exploreQuery).toContain('LEFT JOIN "Store"');
      expect(exploreQuery).not.toContain('p."active"=1');
  });

  it('accepts the beauty category and returns Google Maps barbershop types', async () => {
    const environment = createEnvironment({
      explorePlaces: [
        {
          id: 'barbershop-1',
          name: 'Barbearia do Centro',
          address: 'Centro',
          lat: -5.52,
          lng: -47.48,
          category: 'barber_shop',
          categoryName: 'Barber shop',
          active: 1,
          storeStatus: 'active',
        },
      ],
    });
    const response = await handleStorefrontRequest(
      new Request(
        'https://api.example/api/v1/places/explore?type=beauty&lat=-5.52&lng=-47.48',
      ),
      environment.env,
      '/places/explore',
      { id: '', role: 'PUBLIC' },
      respond,
    );

    expect(response?.status).toBe(200);
    await expect(response!.json()).resolves.toMatchObject({
      places: [
        {
          id: 'barbershop-1',
          categoryName: 'Barber shop',
        },
      ],
    });
  });

  it('limits Explore places to 20 km without filtering inactive entries', async () => {
    const environment = createEnvironment({
      importedPlaceColumns: [
        "id",
        "name",
        "address",
        "neighborhood",
        "city",
        "state",
        "lat",
        "lng",
        "category",
        "active",
        "phone",
        "website",
        "whatsapp",
      ],
      storeColumns: [
        "id",
        "placeId",
        "status",
        "description",
        "heroImage",
        "coverImage",
        "deliveryEnabled",
        "bookingEnabled",
      ],
      explorePlaces: [
        {
          id: 'near-inactive-petshop',
          name: 'Pet Shop inativo',
          address: 'Centro',
          lat: -5.62,
          lng: -47.48,
          category: 'pet',
          categoryName: 'Pet Shops',
          active: 0,
          storeStatus: 'paused',
        },
        {
          id: 'far-petshop',
          name: 'Pet Shop distante',
          address: 'Outro município',
          lat: -5.71,
          lng: -47.48,
          category: 'pet',
          categoryName: 'Pet Shops',
          active: 1,
          storeStatus: 'active',
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request(
        'https://api.example/api/v1/places/explore?type=pet&lat=-5.52&lng=-47.48&limit=50&offset=0',
      ),
      environment.env,
      '/places/explore',
      { id: '', role: 'PUBLIC' },
      respond,
    );

    expect(response?.status).toBe(200);
    await expect(response!.json()).resolves.toMatchObject({
      places: [
        {
          id: 'near-inactive-petshop',
          status: 'inactive',
          distanceKm: expect.any(Number),
        },
      ],
      hasMore: false,
      nextOffset: 1,
    });
    const exploreQuery = environment.queries.find((query) =>
      query.includes('FROM "ImportedPlace" p'),
    );
    expect(exploreQuery).toContain('p."lat" BETWEEN ? AND ?');
    expect(exploreQuery).not.toContain('p."description"');
    expect(exploreQuery).not.toContain('p."categoryName"');
    expect(exploreQuery).not.toContain('p."imageUrl"');
    expect(exploreQuery).not.toContain('p."totalScore"');
    expect(exploreQuery).not.toContain('p."reviewsCount"');
    expect(exploreQuery).not.toContain('s."brandColor"');
    expect(exploreQuery).not.toContain('s."logoImage"');
    expect(exploreQuery).not.toContain('p."active"=1');
  });

  it('saves a client product favorite with an idempotent insert', async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request(
        'https://api.example/api/v1/client/favorites/products/product-1',
        { method: 'PUT' },
      ),
      environment.env,
      '/client/favorites/products/product-1',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );

    expect(response?.status).toBe(200);
    await expect(response!.json()).resolves.toEqual({
      id: 'product-1',
      kind: 'product',
      favorited: true,
    });
    expect(environment.statements[0]?.sql).toContain(
      'INSERT OR IGNORE INTO "ClientFavoriteProduct"',
    );
    expect(environment.statements[0]?.values).toEqual([
      'client-1',
      'product-1',
    ]);
  });

  it('requires a valid active product and client role to favorite it', async () => {
    const missingProduct = createEnvironment({ favoriteProductExists: false });
    const missingResponse = await handleStorefrontRequest(
      new Request(
        'https://api.example/api/v1/client/favorites/products/missing',
        { method: 'PUT' },
      ),
      missingProduct.env,
      '/client/favorites/products/missing',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );
    expect(missingResponse?.status).toBe(404);
    expect(missingProduct.statements).toHaveLength(0);

    const provider = createEnvironment();
    const forbiddenResponse = await handleStorefrontRequest(
      new Request(
        'https://api.example/api/v1/client/favorites/products/product-1',
        { method: 'PUT' },
      ),
      provider.env,
      '/client/favorites/products/product-1',
      { id: 'provider-1', role: 'PROVIDER' },
      respond,
    );
    expect(forbiddenResponse?.status).toBe(403);
    expect(provider.statements).toHaveLength(0);
  });

  it('accepts a product review only for a completed order containing that product', async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request(
        'https://api.example/api/v1/client/store-orders/order-1/products/product-1/review',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ rating: 5, comment: 'Muito bom' }),
        },
      ),
      environment.env,
      '/client/store-orders/order-1/products/product-1/review',
      { id: 'client-1', role: 'CLIENT' },
      respond,
    );

    expect(response?.status).toBe(201);
    await expect(response!.json()).resolves.toMatchObject({
      orderId: 'order-1',
      productId: 'product-1',
      rating: 5,
      comment: 'Muito bom',
    });
    expect(environment.statements[0]?.sql).toContain(
      'ON CONFLICT("orderId","productId") DO NOTHING',
    );
    expect(environment.statements[0]?.values).toEqual([
      expect.any(String),
      'order-1',
      'product-1',
      'client-1',
      5,
      'Muito bom',
      expect.any(String),
    ]);
  });
});
