import { describe, expect, it } from 'vitest';
import type { D1Database } from '@cloudflare/workers-types';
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
});
