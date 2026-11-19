import type { D1Database, R2Bucket } from '@cloudflare/workers-types';
import { describe, expect, it } from 'vitest';
import { handleStoreManagementRequest } from './storeManagementWorker';

function createEarningsEnvironment() {
  const queries: string[] = [];
  const db = {
    prepare(sql: string) {
      queries.push(sql);
      const statement = {
        bind() {
          return statement;
        },
        async first() {
          if (sql.includes('SUM(o."courierFeeCents")')) {
            return { confirmedCents: 3750, confirmedDeliveries: 2 };
          }
          if (sql.includes('SUM(o."deliveryFeeCents")')) {
            return { confirmedCents: 900, confirmedDeliveries: 2 };
          }
          return null;
        },
      };
      return statement;
    },
  };
  return {
    env: { DB: db as unknown as D1Database, JWT_SECRET: 'test-secret' },
    queries,
  };
}

function createCategoryImageEnvironment(logoImage: string | null = null) {
  const queries: string[] = [];
  const objects = new Map<string, { bytes: Uint8Array; contentType: string }>();
  const db = {
    prepare(sql: string) {
      queries.push(sql);
      const statement = {
        bind() {
          return statement;
        },
        async first() {
          if (sql.includes('FROM "Store" s')) {
            return {
              id: 'store-1',
              placeId: 'place-1',
              slug: 'test-store',
              type: 'food',
              status: 'active',
              name: 'Test Store',
              description: null,
              whatsapp: null,
              bookingEnabled: 0,
              brandColor: '#4A08A8',
              logoImage,
              heroImage: null,
              coverImage: null,
              deliveryEnabled: 1,
              deliveryFeeCents: 500,
              deliveryFeeMode: 'FIXED',
              deliveryFreeDistanceMeters: 0,
              address: 'Rua de Teste',
              city: 'Imperatriz',
              state: 'MA',
              website: null,
              instagram: null,
              facebook: null,
            };
          }
          if (sql.includes('SELECT "imageObjectKey" FROM "StoreCategory"')) {
            return { imageObjectKey: 'store-category-images/old-image' };
          }
          return null;
        },
        async run() {
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
  };
  const bucket = {
    async put(
      key: string,
      value: Uint8Array,
      options: { httpMetadata: { contentType: string } },
    ) {
      objects.set(key, {
        bytes: value,
        contentType: options.httpMetadata.contentType,
      });
    },
    async head(key: string) {
      const object = objects.get(key);
      return object
        ? {
            size: object.bytes.length,
            httpMetadata: { contentType: object.contentType },
          }
        : null;
    },
    async delete(key: string) {
      objects.delete(key);
    },
  };
  return {
    env: {
      DB: db as unknown as D1Database,
      JWT_SECRET: 'test-secret',
      ASSETS_BUCKET: bucket as unknown as R2Bucket,
    },
    queries,
    objects,
  };
}

function createUnpaidPointDeliveryEnvironment() {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const database = {
    prepare(sql: string) {
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('FROM "StoreDeliveryAssignment" a JOIN "StoreOrder"')) {
            return {
              id: 'assignment-1',
              orderId: 'order-1',
              storeId: 'store-1',
              status: 'PICKED_UP',
              userId: 'client-1',
              pickupPinHash: 'pickup-hash',
              deliveryPinHash: 'delivery-hash',
              orderStatus: 'OUT_FOR_DELIVERY',
              paymentMethod: 'CARD_ON_DELIVERY',
              paymentStatus: 'UNPAID',
            };
          }
          return null;
        },
        async run() {
          statements.push({ sql, values: statement.values });
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(batchStatements: Array<{ sql: string; values: unknown[] }>) {
      statements.push(
        ...batchStatements.map((statement) => ({
          sql: statement.sql,
          values: statement.values,
        })),
      );
      return batchStatements.map(() => ({ meta: { changes: 1 } }));
    },
  };
  return {
    env: { DB: database as unknown as D1Database, JWT_SECRET: 'test-secret' },
    statements,
  };
}

describe('Cloudflare store management routes', () => {
  it('reports the courier fee, not the customer delivery fee, as earnings', async () => {
    const environment = createEarningsEnvironment();
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/delivery-driver/earnings?dayStart=2026-11-10T00%3A00%3A00.000Z&dayEnd=2026-11-10T23%3A59%3A59.999Z',
      ),
      environment.env,
      '/delivery-driver/earnings',
      { id: 'courier-1', role: 'DELIVERY_DRIVER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(environment.queries[0]).toContain('SUM(o."courierFeeCents")');
    expect(await response!.json()).toEqual({
      confirmedCents: 3750,
      confirmedDeliveries: 2,
    });
  });

  it('stores a category image and replaces the previous R2 object', async () => {
    const environment = createCategoryImageEnvironment();
    const png = new Uint8Array([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    ]);
    const request = new Request(
      'https://api.example/api/v1/provider/stores/store-1/categories/category-1/image',
      {
        method: 'PUT',
        headers: {
          'Content-Type': 'image/png',
          'Content-Length': `${png.length}`,
        },
        body: png,
      },
    );
    const response = await handleStoreManagementRequest(
      request,
      environment.env,
      '/provider/stores/store-1/categories/category-1/image',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(201);
    const body = await response!.json() as {
      imageUrl: string;
      isUploadedImage: boolean;
    };
    expect(body.imageUrl).toMatch(
      /^https:\/\/api\.example\/api\/v1\/store-category-images\/[0-9a-f-]{36}$/i,
    );
    expect(body.isUploadedImage).toBe(true);
    expect(environment.objects.size).toBe(1);
    expect(environment.objects.has('store-category-images/old-image')).toBe(
      false,
    );
    expect(
      environment.queries.some((sql) =>
        sql.includes('UPDATE "StoreCategory"') &&
        sql.includes('"imageObjectKey"=?')
      ),
    ).toBe(true);
  });

  it('stores a store logo image and replaces the previous uploaded logo', async () => {
    const previousKey = 'store-images/11111111-1111-4111-8111-111111111111';
    const previousUrl = `https://api.example/api/v1/${previousKey}`;
    const environment = createCategoryImageEnvironment(previousUrl);
    environment.objects.set(previousKey, {
      bytes: new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      contentType: 'image/png',
    });
    const png = new Uint8Array([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    ]);
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/logo-image',
        {
          method: 'PUT',
          headers: {
            'Content-Type': 'image/png',
            'Content-Length': `${png.length}`,
          },
          body: png,
        },
      ),
      environment.env,
      '/provider/stores/store-1/logo-image',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(201);
    const body = await response!.json() as { logoImage: string };
    expect(body.logoImage).toMatch(
      /^https:\/\/api\.example\/api\/v1\/store-images\/[0-9a-f-]{36}$/i,
    );
    expect(environment.objects.size).toBe(1);
    expect(environment.objects.has(previousKey)).toBe(false);
    expect(
      environment.queries.some((sql) =>
        sql.includes('UPDATE "Store" SET "logoImage"=?')
      ),
    ).toBe(true);
  });

  it('rejects category uploads whose bytes do not match the declared format', async () => {
    const environment = createCategoryImageEnvironment();
    const fakePng = new Uint8Array([0x00, 0x01, 0x02]);
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/categories/category-1/image',
        {
          method: 'PUT',
          headers: {
            'Content-Type': 'image/png',
            'Content-Length': `${fakePng.length}`,
          },
          body: fakePng,
        },
      ),
      environment.env,
      '/provider/stores/store-1/categories/category-1/image',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(415);
    expect(await response!.json()).toEqual({
      error: 'O conteúdo não corresponde ao formato da imagem.',
    });
    expect(environment.objects).toHaveProperty('size', 0);
  });

  it('requires Mercado Pago confirmation before the courier completes a Point order', async () => {
    const environment = createUnpaidPointDeliveryEnvironment();
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/delivery-driver/deliveries/assignment-1/complete',
        {
          method: 'POST',
          body: JSON.stringify({ pin: '123456' }),
        },
      ),
      environment.env,
      '/delivery-driver/deliveries/assignment-1/complete',
      { id: 'courier-1', role: 'DELIVERY_DRIVER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(409);
    expect(await response!.json()).toMatchObject({
      code: 'POINT_PAYMENT_NOT_CONFIRMED',
    });
    expect(environment.statements).toHaveLength(0);
  });
});
