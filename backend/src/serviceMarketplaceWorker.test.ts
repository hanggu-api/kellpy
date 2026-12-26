import { describe, expect, it } from 'vitest';
import type { D1Database, R2Bucket } from '@cloudflare/workers-types';
import { handleServiceMarketplaceRequest } from './serviceMarketplaceWorker';

describe('service marketplace Worker routes', () => {
  it('handles versioned API requests and validates before querying D1', async () => {
    const response = await handleServiceMarketplaceRequest(
      new Request(
        'https://api.example/api/v1/service-marketplace/requests',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({}),
        },
      ),
      { DB: {} as D1Database },
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) =>
        Response.json(body, { status }),
    );

    expect(response?.status).toBe(400);
    await expect(response?.json()).resolves.toEqual({
      error: 'Confira os dados da solicitação.',
    });
  });

  it('does not claim unrelated Worker routes', async () => {
    const response = await handleServiceMarketplaceRequest(
      new Request('https://api.example/api/v1/services'),
      { DB: {} as D1Database },
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) =>
        Response.json(body, { status }),
    );

    expect(response).toBeNull();
  });

  it('matches regional city pricing without depending on letter case', async () => {
    const queries: Array<{ sql: string; values: unknown[] }> = [];
    const database = {
      prepare(sql: string) {
        const statement = {
          values: [] as unknown[],
          bind(...values: unknown[]) {
            statement.values = values;
            queries.push({ sql, values });
            return statement;
          },
          async first() {
            return { basePriceCents: 15000, multiplier: 1.25 };
          },
        };
        return statement;
      },
    } as unknown as D1Database;
    const response = await handleServiceMarketplaceRequest(
      new Request(
        'https://api.example/api/v1/service-marketplace/price?serviceOfferingId=moto-service&state=MA&city=imperatriz',
      ),
      { DB: database },
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    await expect(response?.json()).resolves.toEqual({
      basePriceCents: 15000,
      multiplier: 1.25,
    });
    expect(queries[0]?.sql).toContain('lower(trim("city")) = lower(trim(?))');
    expect(queries[0]?.values).toEqual(['moto-service', 'MA', 'imperatriz']);
  });

  it('stores a valid prescription privately for a pharmacy', async () => {
    const statements: string[] = [];
    const storedObjects: Array<{
      key: string;
      options: R2PutOptions;
    }> = [];
    const database = {
      prepare(sql: string) {
        const statement = {
          bind() {
            return statement;
          },
          async first() {
            return { id: 'pharmacy-1' };
          },
          async run() {
            statements.push(sql);
            return { success: true };
          },
        };
        return statement;
      },
    } as unknown as D1Database;
    const bucket = {
      async put(
        key: string,
        _value: ArrayBuffer | ArrayBufferView | ReadableStream,
        options: R2PutOptions,
      ) {
        storedObjects.push({ key, options });
      },
      async delete() {},
    } as unknown as R2Bucket;
    const response = await handleServiceMarketplaceRequest(
      new Request(
        'https://api.example/api/v1/service-marketplace/pharmacy-prescriptions?storeId=pharmacy-1',
        {
          method: 'POST',
          headers: {
            'Content-Type': 'image/jpeg',
          },
          body: new Uint8Array([0xff, 0xd8, 0xff, 0x00]),
        },
      ),
      { DB: database, ASSETS_BUCKET: bucket },
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(201);
    expect(storedObjects).toHaveLength(1);
    expect(storedObjects[0]?.options.httpMetadata?.cacheControl).toBe(
      'private, no-store',
    );
    expect(statements[0]).toContain(
      'INSERT INTO "PharmacyPrescriptionRequest"',
    );
  });

  it('rejects prescription bytes that do not match the declared format', async () => {
    let stored = false;
    const database = {
      prepare() {
        const statement = {
          bind() {
            return statement;
          },
          async first() {
            return { id: 'pharmacy-1' };
          },
        };
        return statement;
      },
    } as unknown as D1Database;
    const bucket = {
      async put() {
        stored = true;
      },
    } as unknown as R2Bucket;
    const response = await handleServiceMarketplaceRequest(
      new Request(
        'https://api.example/api/v1/service-marketplace/pharmacy-prescriptions?storeId=pharmacy-1',
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/pdf',
          },
          body: new Uint8Array([0x00, 0x01, 0x02]),
        },
      ),
      { DB: database, ASSETS_BUCKET: bucket },
      { id: 'client-1', role: 'CLIENT' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(400);
    expect(stored).toBe(false);
  });

  it('does not expose prescription files to non-store staff', async () => {
    let fileRead = false;
    const database = {
      prepare(sql: string) {
        const statement = {
          bind() {
            return statement;
          },
          async first() {
            return sql.includes('JOIN "StoreAdmin"') ? null : null;
          },
        };
        return statement;
      },
    } as unknown as D1Database;
    const bucket = {
      async get() {
        fileRead = true;
        return null;
      },
    } as unknown as R2Bucket;
    const response = await handleServiceMarketplaceRequest(
      new Request(
        'https://api.example/api/v1/service-marketplace/provider/stores/'
          + 'pharmacy-1/pharmacy-prescriptions/request-1/file',
      ),
      { DB: database, ASSETS_BUCKET: bucket },
      { id: 'other-provider', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(404);
    expect(fileRead).toBe(false);
  });

  it('deletes the private file after an authorized review', async () => {
    const executedSql: string[] = [];
    const deletedKeys: string[] = [];
    const database = {
      prepare(sql: string) {
        const statement = {
          bind() {
            return statement;
          },
          async first() {
            if (sql.includes('JOIN "StoreAdmin"')) {
              return { id: 'pharmacy-1' };
            }
            if (sql.includes('"objectKey","fileDeletedAt"')) {
              return {
                id: 'request-1',
                objectKey: 'pharmacy-prescriptions/request-1',
                fileDeletedAt: null,
              };
            }
            return null;
          },
          async run() {
            executedSql.push(sql);
            return { success: true };
          },
        };
        return statement;
      },
    } as unknown as D1Database;
    const bucket = {
      async delete(key: string) {
        deletedKeys.push(key);
      },
    } as unknown as R2Bucket;
    const response = await handleServiceMarketplaceRequest(
      new Request(
        'https://api.example/api/v1/service-marketplace/provider/stores/'
          + 'pharmacy-1/pharmacy-prescriptions/request-1/review',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ note: 'Entre em contato com a farmácia.' }),
        },
      ),
      { DB: database, ASSETS_BUCKET: bucket },
      { id: 'pharmacy-staff', role: 'PROVIDER' },
      (body, status = 200) => Response.json(body, { status }),
    );

    expect(response?.status).toBe(200);
    expect(deletedKeys).toEqual(['pharmacy-prescriptions/request-1']);
    expect(
      executedSql.some((sql) => sql.includes('"fileDeletedAt"=?')),
    ).toBe(true);
  });
});
