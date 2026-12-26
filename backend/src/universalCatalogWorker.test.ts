import { describe, expect, it, vi } from 'vitest';
import {
  handleUniversalCatalogPublicRequest,
  handleUniversalCatalogRequest,
} from './universalCatalogWorker';

function dbMock(firstResult: unknown = null, allResults: unknown[] = []) {
  const statement = {
    bind: vi.fn(() => statement),
    first: vi.fn(async () => firstResult),
    all: vi.fn(async () => ({ results: allResults })),
    run: vi.fn(async () => ({})),
  };
  return { prepare: vi.fn(() => statement), batch: vi.fn(async () => ({})) };
}

function movementDb(quantity: number, reservedQuantity: number) {
  const statements = [
    { bind: vi.fn(() => statements[0]), first: vi.fn(async () => ({ storeId: 'store-1' })) },
    { bind: vi.fn(() => statements[1]), first: vi.fn(async () => ({ quantity, reservedQuantity })) },
  ];
  return {
    prepare: vi.fn((sql: string) => sql.includes('CatalogInventoryBalance') ? statements[1] : statements[0]),
    batch: vi.fn(async (batch: unknown[]) => batch),
  };
}

describe('universal catalog public surface', () => {
  it('requires a seller context', async () => {
    const response = await handleUniversalCatalogPublicRequest(
      new Request('https://api.test/api/v1/catalog/public'),
      { DB: dbMock() } as never,
    );
    expect(response?.status).toBe(404);
  });

  it('returns only the query result already filtered by active offer and stock', async () => {
    const db = dbMock(
      { id: 'seller-1' },
      [{ offerId: 'offer-1', priceCents: 1990, availableQuantity: 3 }],
    );
    const response = await handleUniversalCatalogPublicRequest(
      new Request('https://api.test/api/v1/catalog/public?sellerId=seller-1'),
      { DB: db } as never,
    );
    expect(response?.status).toBe(200);
    await expect(response?.json()).resolves.toMatchObject({ items: [{ offerId: 'offer-1', availableQuantity: 3 }] });
    expect(db.prepare.mock.calls[1]?.[0]).toContain(`o.status = 'ACTIVE'`);
    expect(db.prepare.mock.calls[1]?.[0]).toContain(`p.status = 'ACTIVE'`);
  });

  it.each([
    ['/catalog/public?sellerId=seller-1', 50],
    ['/catalog/offers?sellerId=seller-1', 100],
  ])('preserves the documented pagination default for %s', async (path, defaultLimit) => {
    const response = await handleUniversalCatalogPublicRequest(
      new Request(`https://api.test/api/v1${path}`),
      { DB: dbMock({ id: 'seller-1' }) } as never,
    );

    expect(response?.status).toBe(200);
    await expect(response?.json()).resolves.toMatchObject({ limit: defaultLimit, offset: 0 });
  });

  it.each([
    ['/catalog/public', 'limit=0'],
    ['/catalog/public', 'limit=201'],
    ['/catalog/public', 'limit=1.5'],
    ['/catalog/public', 'limit=1&limit=2'],
    ['/catalog/offers', 'limit=abc'],
    ['/catalog/offers', 'offset=-1'],
    ['/catalog/offers', 'offset=100001'],
    ['/catalog/offers', 'offset=1e3'],
  ])('rejects invalid pagination on %s with %s', async (path, query) => {
    const db = dbMock({ id: 'seller-1' });
    const response = await handleUniversalCatalogPublicRequest(
      new Request(`https://api.test/api/v1${path}?sellerId=seller-1&${query}`),
      { DB: db } as never,
    );

    expect(response?.status).toBe(400);
    expect(db.prepare).not.toHaveBeenCalled();
  });

  it.each([
    ['/catalog/public', 1, 100_000],
    ['/catalog/offers', 200, 100_000],
  ])('accepts inclusive pagination bounds on %s', async (path, limit, offset) => {
    const response = await handleUniversalCatalogPublicRequest(
      new Request(`https://api.test/api/v1${path}?sellerId=seller-1&limit=${limit}&offset=${offset}`),
      { DB: dbMock({ id: 'seller-1' }) } as never,
    );

    expect(response?.status).toBe(200);
    await expect(response?.json()).resolves.toMatchObject({ limit, offset });
  });
});

describe('universal catalog authorization', () => {
  it('rejects users without an administrative role', async () => {
    const response = await handleUniversalCatalogRequest(
      new Request('https://api.test/api/v1/catalog/products', { method: 'GET' }),
      { DB: dbMock() } as never,
      { id: 'client-1', role: 'CLIENT' },
    );
    expect(response?.status).toBe(403);
  });
});

describe('universal catalog inventory movements', () => {
  it('rejects a sale that would make stock negative', async () => {
    const response = await handleUniversalCatalogRequest(
      new Request('https://api.test/api/v1/catalog/offers/offer-1/inventory/movements', {
        method: 'POST',
        body: JSON.stringify({ movementType: 'SALE', quantity: 4 }),
      }),
      { DB: movementDb(3, 0) } as never,
      { id: 'admin-1', role: 'ADMIN' },
    );
    expect(response?.status).toBe(409);
  });

  it('rejects a reservation above available quantity', async () => {
    const response = await handleUniversalCatalogRequest(
      new Request('https://api.test/api/v1/catalog/offers/offer-1/inventory/movements', {
        method: 'POST',
        body: JSON.stringify({ movementType: 'RESERVE', quantity: 4 }),
      }),
      { DB: movementDb(3, 0) } as never,
      { id: 'admin-1', role: 'ADMIN' },
    );
    expect(response?.status).toBe(409);
  });

  it('writes a valid receipt movement atomically', async () => {
    const db = movementDb(3, 0);
    const response = await handleUniversalCatalogRequest(
      new Request('https://api.test/api/v1/catalog/offers/offer-1/inventory/movements', {
        method: 'POST',
        body: JSON.stringify({ movementType: 'RECEIPT', quantity: 2, reason: 'Compra do fornecedor' }),
      }),
      { DB: db } as never,
      { id: 'admin-1', role: 'ADMIN' },
    );
    expect(response?.status).toBe(201);
    expect(db.batch).toHaveBeenCalledTimes(1);
  });
});
