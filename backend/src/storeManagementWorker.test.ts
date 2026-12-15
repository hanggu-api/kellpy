import type { D1Database, R2Bucket } from '@cloudflare/workers-types';
import { describe, expect, it, vi } from 'vitest';
import {
  handleStoreManagementRequest,
  readMp4DurationMs,
} from './storeManagementWorker';

function makeMp4WithDuration(
  durationSeconds: number,
  version: 0 | 1 = 0,
  versionOnePayloadLength = 32,
): Uint8Array {
  const payloadLength = version === 1 ? versionOnePayloadLength : 20;
  const mvhd = new Uint8Array(8 + payloadLength);
  const mvhdView = new DataView(mvhd.buffer);
  mvhdView.setUint32(0, mvhd.length);
  mvhd.set([0x6d, 0x76, 0x68, 0x64], 4);
  mvhd[8] = version;
  if (version === 0) {
    mvhdView.setUint32(8 + 12, 1000);
    mvhdView.setUint32(8 + 16, durationSeconds * 1000);
  } else if (payloadLength >= 32) {
    mvhdView.setUint32(8 + 20, 1000);
    mvhdView.setBigUint64(8 + 24, BigInt(durationSeconds * 1000));
  }
  const moov = new Uint8Array(8 + mvhd.length);
  new DataView(moov.buffer).setUint32(0, moov.length);
  moov.set([0x6d, 0x6f, 0x6f, 0x76], 4);
  moov.set(mvhd, 8);
  return moov;
}

function createRangeBucket(bytes: Uint8Array): R2Bucket {
  return {
    async get(_key: string, options?: { range?: { offset: number; length: number } }) {
      const offset = options?.range?.offset ?? 0;
      const end = options?.range
        ? offset + options.range.length
        : bytes.length;
      const slice = bytes.slice(offset, end);
      return {
        async arrayBuffer() {
          return slice.buffer.slice(
            slice.byteOffset,
            slice.byteOffset + slice.byteLength,
          );
        },
      };
    },
  } as unknown as R2Bucket;
}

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

describe('readMp4DurationMs', () => {
  it('reads version-zero and version-one movie headers', async () => {
    const versionZero = makeMp4WithDuration(120);
    const versionOne = makeMp4WithDuration(75, 1);

    await expect(
      readMp4DurationMs(
        createRangeBucket(versionZero),
        'media.mp4',
        versionZero.length,
      ),
    ).resolves.toBe(120_000);
    await expect(
      readMp4DurationMs(
        createRangeBucket(versionOne),
        'media.mp4',
        versionOne.length,
      ),
    ).resolves.toBe(75_000);
  });

  it('rejects truncated version-one movie headers without throwing', async () => {
    const truncated = makeMp4WithDuration(120, 1, 20);

    await expect(
      readMp4DurationMs(
        createRangeBucket(truncated),
        'media.mp4',
        truncated.length,
      ),
    ).resolves.toBeNull();
  });
});

describe('store manager access', () => {
  function createEnvironment() {
    const queries: string[] = [];
    const database = {
      prepare(sql: string) {
        queries.push(sql);
        let values: unknown[] = [];
        const statement = {
          bind(...nextValues: unknown[]) {
            values = nextValues;
            return statement;
          },
          async first() {
            if (!sql.includes('JOIN "StoreAdmin" sa')) return null;
            const [userId, storeId] = values;
            return userId === 'manager-1' && storeId === 'store-1'
              ? { id: 'store-1' }
              : null;
          },
          async all() {
            return { results: [] };
          },
        };
        return statement;
      },
    };
    return {
      env: { DB: database as unknown as D1Database },
      queries,
    };
  }

  it('lets a STORE_ADMIN manage products only for the linked store', async () => {
    const environment = createEnvironment();
    const json = (body: unknown, status = 200) => Response.json(body, { status });
    const allowed = await handleStoreManagementRequest(
      new Request('https://api.example/api/v1/provider/stores/store-1/products'),
      environment.env,
      '/provider/stores/store-1/products',
      { id: 'manager-1', role: 'STORE_ADMIN' },
      json,
    );
    const denied = await handleStoreManagementRequest(
      new Request('https://api.example/api/v1/provider/stores/other-store/products'),
      environment.env,
      '/provider/stores/other-store/products',
      { id: 'manager-1', role: 'STORE_ADMIN' },
      json,
    );

    expect(allowed?.status).toBe(200);
    await expect(allowed?.json()).resolves.toEqual([]);
    expect(denied?.status).toBe(404);
    expect(environment.queries.filter((sql) => sql.includes('JOIN "StoreAdmin" sa'))).toHaveLength(2);
  });
});

function createCategoryImageEnvironment(
  logoImage: string | null = null,
  categoryIds: string[] = ['store-1:category:1'],
  productImageUrl: string | null = null,
  sharedProductImageUrls: string[] = [],
) {
  const queries: string[] = [];
  const writes: Array<{ sql: string; values: unknown[] }> = [];
  const objects = new Map<string, { bytes: Uint8Array; contentType: string }>();
  let currentProductImageUrl = productImageUrl;
  const db = {
    prepare(sql: string) {
      queries.push(sql);
      let boundValues: unknown[] = [];
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          boundValues = values;
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('SELECT "id","imageUrl"')) {
            return boundValues[0] === 'product-1' &&
                boundValues[1] === 'store-1'
              ? { id: 'product-1', imageUrl: currentProductImageUrl }
              : null;
          }
          if (sql.includes('AS "referenceCount"')) {
            const imageUrl = boundValues[0];
            return {
              referenceCount:
                Number(logoImage === imageUrl) +
                sharedProductImageUrls.filter((url) => url === imageUrl).length,
            };
          }
          if (sql.includes('FROM "Store" s')) {
            return {
              id: 'store-1',
              placeId: 'place-1',
              slug: 'test-store',
              type: 'food',
              status: 'active',
              hasPreparedFoodMenu: 0,
              name: 'Test Store',
              description: null,
              whatsapp: null,
              bookingEnabled: 0,
              pickupEnabled: 1,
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
          if (sql.includes('SELECT "id","name","order","active"')) {
            if (boundValues[0] !== 'store-1:category:1') return null;
            return {
              id: 'store-1:category:1',
              name: 'Destaques',
              order: 0,
              active: 1,
              imageUrl: null,
              imageCredit: null,
              imageLicense: null,
              imageLicenseUrl: null,
              imageSourceUrl: null,
              imageObjectKey: null,
            };
          }
          return null;
        },
        async all() {
          if (sql.includes('SELECT "id" FROM "StoreCategory"')) {
            return { results: categoryIds.map((id) => ({ id })) };
          }
          return { results: [] };
        },
        async run() {
          writes.push({ sql, values: boundValues });
          if (sql.includes('UPDATE "StoreProduct" SET "imageUrl"=?')) {
            currentProductImageUrl = String(boundValues[0]);
          }
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(statements: Array<{ sql: string; values: unknown[] }>) {
      writes.push(...statements);
      return statements.map(() => ({ meta: { changes: 1 } }));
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
    writes,
    objects,
  };
}

function createStoreSettingsEnvironment() {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const store = {
    id: 'store-1',
    placeId: 'place-1',
    slug: 'test-store',
    type: 'food',
    status: 'active',
    hasPreparedFoodMenu: 0,
    name: 'Test Store',
    description: null,
    whatsapp: null,
    bookingEnabled: 0,
    pickupEnabled: 1,
    brandColor: '#4A08A8',
    logoImage: null,
    heroImage: null,
    coverImage: null,
    searchHint: null,
    searchFields: 'name,description,category',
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
          return sql.includes('JOIN "StoreAdmin"') ? store : null;
        },
        async all() {
          return { results: [] };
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

function createProductArchiveEnvironment() {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const store = {
    id: 'store-1',
    placeId: 'place-1',
    slug: 'test-store',
    type: 'food',
    status: 'active',
    name: 'Test Store',
  };
  const product: Record<string, unknown> = {
    id: 'product-1',
    categoryId: null,
    name: 'Produto de teste',
    description: null,
    priceCents: 1500,
    imageUrl: null,
    featured: 0,
    active: 1,
    trackInventory: 0,
    stockQuantity: 0,
    compareAtPriceCents: null,
    archivedAt: null,
  };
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
          if (sql.includes('JOIN "StoreAdmin"')) return store;
          if (sql.includes('SELECT "id" FROM "StoreCategory"')) {
            return { id: 'matrix-category' };
          }
          if (sql.includes('FROM "StoreProduct"')) return product;
          return null;
        },
        async all() {
          if (sql.includes('FROM "StoreProduct"')) {
            return { results: product.archivedAt === null ? [product] : [] };
          }
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('UPDATE "StoreProduct" SET')) {
            product.active = sql.includes('SET "active"=0')
              ? 0
              : statement.values[6];
            if (sql.includes('"archivedAt"=?')) {
              product.archivedAt = statement.values[0];
            }
          }
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
  };
  return {
    env: { DB: database as unknown as D1Database, JWT_SECRET: 'test-secret' },
    statements,
  };
}

function createSharedProductUpdateEnvironment(
  networkRole: 'MATRIX' | 'BRANCH' = 'MATRIX',
) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const store = {
    id: 'matrix-1',
    placeId: 'matrix-place',
    slug: 'fumaca-matrix',
    type: 'restaurant',
    status: 'active',
    name: 'O Fumaça - Matriz Beira Rio',
    hasPreparedFoodMenu: 1,
    description: null,
    whatsapp: null,
    bookingEnabled: 0,
    pickupEnabled: 1,
    brandColor: '#4A08A8',
    logoImage: null,
    heroImage: null,
    coverImage: null,
    searchHint: null,
    searchFields: 'name,description,category',
    deliveryEnabled: 0,
    deliveryFeeCents: 0,
    deliveryFeeMode: 'FIXED',
    deliveryFreeDistanceMeters: 0,
    address: 'Beira Rio',
    city: 'Imperatriz',
    state: 'MA',
    website: null,
  };
  const product = {
    id: 'matrix-product',
    categoryId: 'matrix-category',
    name: 'Produto original',
    description: 'Descrição original',
    priceCents: 1500,
    imageUrl: 'https://images.example/original.jpg',
    featured: 0,
    active: 1,
    trackInventory: 0,
    stockQuantity: 0,
    compareAtPriceCents: null,
    archivedAt: null,
  };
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
          if (sql.includes('JOIN "StoreAdmin"')) return store;
          if (sql.includes('FROM "StoreCategory"')) {
            return { id: 'matrix-category' };
          }
          if (sql.includes('FROM "StoreProduct"')) return product;
          if (sql.includes('FROM "StoreNetworkMember"')) {
            return { role: networkRole };
          }
          return null;
        },
        async all() {
          if (sql.includes('FROM "StoreNetworkProduct" sourceProduct')) {
            return {
              results: networkRole === 'MATRIX'
                ? [{
                  storeId: 'branch-1',
                  productId: 'branch-product',
                  categoryId: 'branch-category',
                }]
                : [],
            };
          }
          return { results: [] };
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
        ...batchStatements.map(({ sql, values }) => ({ sql, values })),
      );
      return batchStatements.map(() => ({ meta: { changes: 1 } }));
    },
  };
  return {
    env: { DB: database as unknown as D1Database, JWT_SECRET: 'test-secret' },
    statements,
  };
}

function createProductMediaPartEnvironment() {
  const uploadedParts: Uint8Array[] = [];
  const store = {
    id: 'store-1',
    placeId: 'place-1',
    slug: 'test-store',
    type: 'food',
    status: 'active',
    name: 'Test Store',
    description: null,
    whatsapp: null,
    bookingEnabled: 0,
    pickupEnabled: 1,
    brandColor: '#4A08A8',
    logoImage: null,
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
  const database = {
    prepare(sql: string) {
      const statement = {
        bind() {
          return statement;
        },
        async first() {
          if (sql.includes('FROM "Store" s')) return store;
          if (sql.includes('SELECT "id" FROM "StoreProduct"')) {
            return { id: 'product-1' };
          }
          if (sql.includes('FROM "StoreProductMediaUpload"')) {
            return {
              id: 'upload-1',
              objectKey: 'store-media/object-1',
              uploadId: 'r2-upload-1',
              mediaType: 'VIDEO',
              contentType: 'video/mp4',
              expectedSizeBytes: 4,
              expiresAt: new Date(Date.now() + 60_000).toISOString(),
            };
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
    resumeMultipartUpload: vi.fn(() => ({
      async uploadPart(_partNumber: number, bytes: Uint8Array) {
        uploadedParts.push(bytes);
        return { etag: 'part-etag' };
      },
    })),
  };
  return {
    env: {
      DB: database as unknown as D1Database,
      ASSETS_BUCKET: bucket as unknown as R2Bucket,
      JWT_SECRET: 'test-secret',
    },
    uploadedParts,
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

function createStoreOrderChatEnvironment(
  status = 'OUT_FOR_DELIVERY',
  courierId: string | null = 'courier-1',
  courierAssignmentStatus: string | null = 'PICKED_UP',
) {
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
          if (sql.includes('FROM "StoreOrder" o')) {
            return {
              id: 'order-1',
              userId: 'client-1',
              status,
              isStoreAdmin: 0,
              courierId,
              courierAssignmentStatus,
            };
          }
          if (sql.includes('FROM "User"')) {
            return { name: 'Cliente', role: 'CLIENT' };
          }
          return null;
        },
        async all() {
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
  };
  return {
    env: { DB: database as unknown as D1Database, JWT_SECRET: 'test-secret' },
    statements,
  };
}

describe('Cloudflare store management routes', () => {
  it('lists all stores for the merchant and sorts the matrix first', async () => {
    const queries: string[] = [];
    const stores = [
      { id: 'matrix', name: 'O Fumaça - Matriz Beira Rio' },
      { id: 'branch', name: 'O Fumaça - Filial Vila Lobão' },
    ];
    const database = {
      prepare(sql: string) {
        queries.push(sql);
        const statement = {
          bind() {
            return statement;
          },
          async first() {
            return null;
          },
          async all() {
            return { results: stores };
          },
        };
        return statement;
      },
    };
    const response = await handleStoreManagementRequest(
      new Request('https://api.example/api/v1/provider/stores'),
      { DB: database as unknown as D1Database, JWT_SECRET: 'test-secret' },
      '/provider/stores',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect((await response!.json()).map((store: { id: string }) => store.id))
      .toEqual(['matrix', 'branch']);
    expect(queries[0]).toContain('WHERE sa."userId"=?');
    expect(queries[0]).toContain('member."role"=\'MATRIX\'');
  });

  it('syncs matrix product content but preserves branch price and availability', async () => {
    const environment = createSharedProductUpdateEnvironment();
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/matrix-1/products/matrix-product',
        {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            name: 'Produto atualizado',
            description: 'Nova descrição',
            priceCents: 1900,
            active: true,
          }),
        },
      ),
      environment.env,
      '/provider/stores/matrix-1/products/matrix-product',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    const branchUpdate = environment.statements.find(
      ({ sql }) =>
        sql.includes('UPDATE "StoreProduct" SET "categoryId"=?,"name"=?') &&
        !sql.includes('"priceCents"=?'),
    );
    expect(branchUpdate).toBeDefined();
    expect(branchUpdate?.sql).not.toContain('"priceCents"=?');
    expect(branchUpdate?.sql).not.toContain('"active"=?');
    expect(branchUpdate?.values).toEqual([
      'branch-category',
      'Produto atualizado',
      'Nova descrição',
      'https://images.example/original.jpg',
      0,
      expect.any(String),
      'branch-product',
      'branch-1',
    ]);
  });

  it('lets a branch set local prices but not change shared product content', async () => {
    const environment = createSharedProductUpdateEnvironment('BRANCH');
    const call = (body: Record<string, unknown>) =>
      handleStoreManagementRequest(
        new Request(
          'https://api.example/api/v1/provider/stores/matrix-1/products/matrix-product',
          {
            method: 'PATCH',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(body),
          },
        ),
        environment.env,
        '/provider/stores/matrix-1/products/matrix-product',
        { id: 'owner-1', role: 'PROVIDER' },
        (responseBody, status = 200) =>
          Response.json(responseBody, { status }),
      );

    const priceResponse = await call({ priceCents: 2200 });
    expect(priceResponse?.status).toBe(200);
    const contentResponse = await call({ name: 'Outro nome' });
    expect(contentResponse?.status).toBe(409);
  });

  it('pauses products without removing them, then archives them out of the list', async () => {
    const environment = createProductArchiveEnvironment();
    const call = (
      method: string,
      path: string,
      body?: Record<string, unknown>,
    ) => handleStoreManagementRequest(
      new Request(`https://api.example/api/v1${path}`, {
        method,
        headers: body ? { 'Content-Type': 'application/json' } : undefined,
        body: body ? JSON.stringify(body) : undefined,
      }),
      environment.env,
      path,
      { id: 'owner-1', role: 'PROVIDER' },
      (responseBody, status = 200) => Response.json(responseBody, { status }),
    );

    const pauseResponse = await call(
      'PATCH',
      '/provider/stores/store-1/products/product-1',
      { active: false },
    );
    expect(pauseResponse?.status).toBe(200);
    expect(await pauseResponse!.json()).toMatchObject({ active: false });

    const pausedProductsResponse = await call(
      'GET',
      '/provider/stores/store-1/products',
    );
    expect(pausedProductsResponse?.status).toBe(200);
    expect(await pausedProductsResponse!.json()).toHaveLength(1);
    expect(environment.statements[0]?.sql).toContain('"archivedAt" IS NULL');

    const archiveResponse = await call(
      'DELETE',
      '/provider/stores/store-1/products/product-1',
    );
    expect(archiveResponse?.status).toBe(200);
    expect(environment.statements.some((statement) =>
      statement.sql.includes('"archivedAt"=?'),
    )).toBe(true);

    const archivedProductsResponse = await call(
      'GET',
      '/provider/stores/store-1/products',
    );
    expect(await archivedProductsResponse!.json()).toEqual([]);
    expect(environment.statements.some((statement) =>
      statement.sql.trimStart().startsWith('DELETE FROM "StoreProduct"'),
    )).toBe(false);
  });

  it('accepts a media upload part only when the received bytes match its length', async () => {
    const environment = createProductMediaPartEnvironment();
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/products/product-1/media/uploads/upload-1/parts/1',
        {
          method: 'PUT',
          headers: { 'Content-Length': '4' },
          body: new Uint8Array([1, 2, 3, 4]),
        },
      ),
      environment.env,
      '/provider/stores/store-1/products/product-1/media/uploads/upload-1/parts/1',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(environment.uploadedParts).toHaveLength(1);
    expect(Array.from(environment.uploadedParts[0]!)).toEqual([1, 2, 3, 4]);
  });

  it('rejects a media upload part larger than its declared length', async () => {
    const environment = createProductMediaPartEnvironment();
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/products/product-1/media/uploads/upload-1/parts/1',
        {
          method: 'PUT',
          headers: { 'Content-Length': '4' },
          body: new Uint8Array([1, 2, 3, 4, 5]),
        },
      ),
      environment.env,
      '/provider/stores/store-1/products/product-1/media/uploads/upload-1/parts/1',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(400);
    expect(environment.uploadedParts).toHaveLength(0);
  });

  it('saves pickup availability in store settings', async () => {
    const environment = createStoreSettingsEnvironment();
    const response = await handleStoreManagementRequest(
      new Request('https://api.example/api/v1/provider/stores/store-1', {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ pickupEnabled: false }),
      }),
      environment.env,
      '/provider/stores/store-1',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({ pickupEnabled: false });
    const update = environment.statements.find((statement) =>
      statement.sql.includes('UPDATE "Store" SET'),
    );
    expect(update?.sql).toContain('"pickupEnabled"=?');
    expect(update?.values[4]).toBe(0);
  });

  it('persists the prepared-food menu setting for mixed stores', async () => {
    const environment = createStoreSettingsEnvironment();
    const response = await handleStoreManagementRequest(
      new Request('https://api.example/api/v1/provider/stores/store-1', {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ hasPreparedFoodMenu: true }),
      }),
      environment.env,
      '/provider/stores/store-1',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      hasPreparedFoodMenu: true,
    });
    const update = environment.statements.find((statement) =>
      statement.sql.includes('UPDATE "Store" SET'),
    );
    expect(update?.sql).toContain('"hasPreparedFoodMenu"=?');
    expect(update?.values).toContain(1);
  });

  it('updates the store address and catalog search settings', async () => {
    const environment = createStoreSettingsEnvironment();
    const response = await handleStoreManagementRequest(
      new Request('https://api.example/api/v1/provider/stores/store-1', {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          address: 'Avenida Central, 25',
          searchHint: 'Buscar no catálogo',
          searchFields: ['name', 'category'],
        }),
      }),
      environment.env,
      '/provider/stores/store-1',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      address: 'Avenida Central, 25',
      searchHint: 'Buscar no catálogo',
      searchFields: ['name', 'category'],
    });
    const storeUpdate = environment.statements.find((statement) =>
      statement.sql.includes('UPDATE "Store" SET'),
    );
    expect(storeUpdate?.sql).toContain('"searchHint"=?');
    expect(storeUpdate?.sql).toContain('"searchFields"=?');
    expect(storeUpdate?.values).toContain('name,category');
    const placeUpdate = environment.statements.find((statement) =>
      statement.sql.includes('UPDATE "ImportedPlace" SET'),
    );
    expect(placeUpdate?.sql).toContain('"address"=?');
    expect(placeUpdate?.values).toContain('Avenida Central, 25');
  });

  it('rejects unknown or empty store search fields', async () => {
    const environment = createStoreSettingsEnvironment();
    const response = await handleStoreManagementRequest(
      new Request('https://api.example/api/v1/provider/stores/store-1', {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ searchFields: ['name', 'unknown'] }),
      }),
      environment.env,
      '/provider/stores/store-1',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(400);
    expect(environment.statements).toHaveLength(0);
  });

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

  function createStoreLinkRequestEnvironment(
    options: {
      existingStoreAdmin?: boolean;
      existingRequest?: Record<string, unknown> | null;
    } = {},
  ) {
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
            if (sql.includes('FROM "StoreAdmin"')) {
              return options.existingStoreAdmin ? { storeId: 'store-1' } : null;
            }
            if (sql.includes('FROM "StoreLinkRequest"')) {
              return options.existingRequest ?? null;
            }
            return null;
          },
          async all() {
            return { results: [] };
          },
          async run() {
            statements.push({ sql, values: statement.values });
            return { meta: { changes: 1 } };
          },
        };
        return statement;
      },
    };
    return {
      env: { DB: database as unknown as D1Database, JWT_SECRET: 'test-secret' },
      statements,
    };
  }

  describe('merchant store-link requests', () => {
    const respond = (body: unknown, status = 200) =>
      Response.json(body, { status });

    it('creates a pending request for the authenticated merchant', async () => {
      const environment = createStoreLinkRequestEnvironment();
      const response = await handleStoreManagementRequest(
        new Request('https://api.example/api/v1/provider/store-link-requests', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            storeName: 'O Fumaça - Beira Rio',
            storeAddress: 'Av. Dorgival Pinheiro de Sousa, 382',
            storePhone: '(99) 99999-9999',
          }),
        }),
        environment.env,
        '/provider/store-link-requests',
        { id: 'merchant-1', role: 'STORE_OWNER' },
        respond,
      );

      expect(response?.status).toBe(201);
      expect(await response!.json()).toMatchObject({
        status: 'PENDING',
        storeName: 'O Fumaça - Beira Rio',
      });
      expect(environment.statements).toHaveLength(1);
      expect(environment.statements[0]?.values).toContain('merchant-1');
    });

    it('rejects clients before querying or mutating store-link data', async () => {
      const environment = createStoreLinkRequestEnvironment();
      const response = await handleStoreManagementRequest(
        new Request('https://api.example/api/v1/provider/store-link-requests', {
          method: 'POST',
          body: JSON.stringify({
            storeName: 'Loja',
            storeAddress: 'Rua 1',
            storePhone: '99999999',
          }),
        }),
        environment.env,
        '/provider/store-link-requests',
        { id: 'client-1', role: 'CLIENT' },
        respond,
      );

      expect(response?.status).toBe(403);
      expect(environment.statements).toHaveLength(0);
    });

    it('rejects a second pending request for the same merchant', async () => {
      const environment = createStoreLinkRequestEnvironment({
        existingRequest: { id: 'request-1', status: 'PENDING' },
      });
      const response = await handleStoreManagementRequest(
        new Request('https://api.example/api/v1/provider/store-link-requests', {
          method: 'POST',
          body: JSON.stringify({
            storeName: 'Outra loja',
            storeAddress: 'Rua 1, Centro',
            storePhone: '99999999',
          }),
        }),
        environment.env,
        '/provider/store-link-requests',
        { id: 'merchant-1', role: 'PROVIDER' },
        respond,
      );

      expect(response?.status).toBe(409);
      expect(environment.statements).toHaveLength(0);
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

  it('imports a reusable Commons image into R2 and stores attribution', async () => {
    const environment = createCategoryImageEnvironment();
    const png = new Uint8Array([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    ]);
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        new Response(
          JSON.stringify({
            query: {
              pages: {
                '123': {
                  pageid: 123,
                  title: 'File:Food.png',
                  imageinfo: [
                    {
                      thumburl: 'https://thumb.wikimedia.org/food.png',
                      descriptionurl:
                        'https://commons.wikimedia.org/wiki/File:Food.png',
                      extmetadata: {
                        LicenseShortName: { value: 'CC BY-SA 4.0' },
                        LicenseUrl: {
                          value:
                            'https://creativecommons.org/licenses/by-sa/4.0/',
                        },
                        Artist: { value: '<a href="/wiki/Author">Author</a>' },
                      },
                    },
                  ],
                },
              },
            },
          }),
          { status: 200 },
        ),
      )
      .mockResolvedValueOnce(
        new Response(png, {
          status: 200,
          headers: {
            'Content-Type': 'image/png',
            'Content-Length': `${png.length}`,
          },
        }),
      );
    vi.stubGlobal('fetch', fetchMock);

    try {
      const request = new Request(
        'https://api.example/api/v1/provider/stores/store-1/categories/category-1/image',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ pageId: 123 }),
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
      expect(await response!.json()).toMatchObject({
        isUploadedImage: true,
        imageCredit: 'Author',
        imageLicense: 'CC BY-SA 4.0',
        imageLicenseUrl: 'https://creativecommons.org/licenses/by-sa/4.0/',
        imageSourceUrl: 'https://commons.wikimedia.org/wiki/File:Food.png',
      });

      expect(environment.objects.size).toBe(1);
      expect(environment.objects.has('store-category-images/old-image')).toBe(
        false,
      );
      const categoryUpdate = environment.writes.find((write) =>
        write.sql.includes('UPDATE "StoreCategory"'),
      );
      expect(categoryUpdate?.values).toEqual([
        expect.stringMatching(
          /^https:\/\/api\.example\/api\/v1\/store-category-images\/[0-9a-f-]{36}$/i,
        ),
        'Author',
        'CC BY-SA 4.0',
        'https://creativecommons.org/licenses/by-sa/4.0/',
        'https://commons.wikimedia.org/wiki/File:Food.png',
        expect.stringMatching(
          /^store-category-images\/[0-9a-f-]{36}$/i,
        ),
        expect.any(String),
        'category-1',
        'store-1',
      ]);
      expect(fetchMock).toHaveBeenCalledTimes(2);
      const commonsUrl = new URL(fetchMock.mock.calls[0]![0] as string);
      expect(commonsUrl.hostname).toBe('commons.wikimedia.org');
      expect(commonsUrl.searchParams.get('pageids')).toBe('123');
      expect(fetchMock.mock.calls[1]![0]).toBe(
        'https://thumb.wikimedia.org/food.png',
      );
      expect(fetchMock.mock.calls[1]![1]).toMatchObject({
        redirect: 'manual',
      });
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it('reorders every category atomically using the submitted list order', async () => {
    const categoryIds = [
      'store-1:category:1',
      'store-1:category:2',
      'store-1:category:3',
    ];
    const environment = createCategoryImageEnvironment(null, categoryIds);
    const orderedIds = [categoryIds[2]!, categoryIds[0]!, categoryIds[1]!];
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/categories/order',
        {
          method: 'PUT',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ categoryIds: orderedIds }),
        },
      ),
      environment.env,
      '/provider/stores/store-1/categories/order',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toEqual({ categoryIds: orderedIds });
    const orderUpdates = environment.writes.filter((write) =>
      write.sql.includes('UPDATE "StoreCategory" SET "order"='),
    );
    expect(orderUpdates.map((write) => write.values[0])).toEqual([0, 1, 2]);
    expect(orderUpdates.map((write) => write.values[2])).toEqual(orderedIds);
  });

  it('rejects category reorder requests that omit existing categories', async () => {
    const environment = createCategoryImageEnvironment(null, [
      'category-1',
      'category-2',
    ]);
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/categories/order',
        {
          method: 'PUT',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ categoryIds: ['category-1'] }),
        },
      ),
      environment.env,
      '/provider/stores/store-1/categories/order',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(409);
    expect(environment.writes).toEqual([]);
  });

  it('updates categories whose IDs contain encoded path separators', async () => {
    const environment = createCategoryImageEnvironment();
    const categoryId = 'store-1:category:1';
    const request = new Request(
      `https://api.example/api/v1/provider/stores/store-1/categories/${encodeURIComponent(categoryId)}`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ active: false }),
      },
    );
    const path = new URL(request.url).pathname.replace(/^\/api\/v1/, '');
    const response = await handleStoreManagementRequest(
      request,
      environment.env,
      path,
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: categoryId,
      active: false,
    });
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

  it('uploads a product image and replaces an unreferenced managed image', async () => {
    const previousKey = 'store-images/11111111-1111-4111-8111-111111111111';
    const previousUrl = `https://api.example/api/v1/${previousKey}`;
    const environment = createCategoryImageEnvironment(
      null,
      ['store-1:category:1'],
      previousUrl,
    );
    environment.objects.set(previousKey, {
      bytes: new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      contentType: 'image/png',
    });
    const png = new Uint8Array([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    ]);
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/products/product-1/image',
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
      '/provider/stores/store-1/products/product-1/image',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(201);
    const body = await response!.json() as { id: string; imageUrl: string };
    expect(body).toMatchObject({ id: 'product-1' });
    expect(body.imageUrl).toMatch(
      /^https:\/\/api\.example\/api\/v1\/store-images\/[0-9a-f-]{36}$/i,
    );
    expect(environment.objects.size).toBe(1);
    expect(environment.objects.has(previousKey)).toBe(false);
    expect(
      environment.queries.some((sql) =>
        sql.includes('UPDATE "StoreProduct" SET "imageUrl"=?')
      ),
    ).toBe(true);
  });

  it('keeps a previous product image while another record still references it', async () => {
    const previousKey = 'store-images/11111111-1111-4111-8111-111111111111';
    const previousUrl = `https://api.example/api/v1/${previousKey}`;
    const environment = createCategoryImageEnvironment(
      null,
      ['store-1:category:1'],
      previousUrl,
      [previousUrl],
    );
    environment.objects.set(previousKey, {
      bytes: new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      contentType: 'image/png',
    });
    const png = new Uint8Array([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    ]);
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/products/product-1/image',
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
      '/provider/stores/store-1/products/product-1/image',
      { id: 'owner-1', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(201);
    expect(environment.objects.has(previousKey)).toBe(true);
    expect(environment.objects.size).toBe(2);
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

  it('lets an order participant send a courier chat message', async () => {
    const environment = createStoreOrderChatEnvironment();
    const notifications: Array<{ userId: string; notification: Record<string, unknown> }> = [];
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/store-orders/order-1/chat/courier/messages',
        {
          method: 'POST',
          body: JSON.stringify({ body: '  Estou chegando.  ' }),
        },
      ),
      environment.env,
      '/store-orders/order-1/chat/courier/messages',
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) => Response.json(body, { status }),
      async (userId, notification) => {
        notifications.push({ userId, notification });
      },
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      orderId: 'order-1',
      channel: 'COURIER',
      senderUserId: 'client-1',
      body: 'Estou chegando.',
      mine: true,
    });
    expect(environment.statements).toHaveLength(1);
    expect(environment.statements[0]?.values).toContain('Estou chegando.');
    expect(notifications).toHaveLength(1);
    expect(notifications[0]).toMatchObject({
      userId: 'courier-1',
      notification: {
        type: 'STORE_ORDER_CHAT_MESSAGE',
        extraData: {
          screen: 'store_order_chat',
          orderId: 'order-1',
          channel: 'COURIER',
          audience: 'DELIVERY_DRIVER',
        },
      },
    });
  });

  it('lets the customer start a store chat while the order is pending', async () => {
    const environment = createStoreOrderChatEnvironment('PENDING');
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/store-orders/order-1/chat/store/messages',
        {
          method: 'POST',
          body: JSON.stringify({ body: 'Tenho uma dúvida sobre o pedido.' }),
        },
      ),
      environment.env,
      '/store-orders/order-1/chat/store/messages',
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      orderId: 'order-1',
      channel: 'STORE',
      senderUserId: 'client-1',
      body: 'Tenho uma dúvida sobre o pedido.',
      mine: true,
    });
    expect(environment.statements).toHaveLength(1);
  });

  it('keeps the store chat readable after cancellation without allowing sends', async () => {
    const environment = createStoreOrderChatEnvironment('CANCELLED');
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/store-orders/order-1/chat/store/messages',
      ),
      environment.env,
      '/store-orders/order-1/chat/store/messages',
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toEqual({ canSend: false, messages: [] });
  });

  it('rejects chat access for a courier not assigned to the order', async () => {
    const environment = createStoreOrderChatEnvironment();
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/store-orders/order-1/chat/courier/messages',
      ),
      environment.env,
      '/store-orders/order-1/chat/courier/messages',
      { id: 'other-courier', role: 'DELIVERY_DRIVER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(403);
    expect(environment.statements).toHaveLength(0);
  });

  it('rejects blank chat messages', async () => {
    const environment = createStoreOrderChatEnvironment();
    const response = await handleStoreManagementRequest(
      new Request(
        'https://api.example/api/v1/store-orders/order-1/chat/courier/messages',
        {
          method: 'POST',
          body: JSON.stringify({ body: '   ' }),
        },
      ),
      environment.env,
      '/store-orders/order-1/chat/courier/messages',
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(400);
    expect(environment.statements).toHaveLength(0);
  });
});
