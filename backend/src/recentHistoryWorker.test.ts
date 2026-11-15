import { describe, expect, it } from 'vitest';
import type { D1Database } from '@cloudflare/workers-types';
import { handleRecentHistoryRequest } from './recentHistoryWorker';

type DatabaseCall = {
  sql: string;
  values: unknown[];
};

function createDatabase(
  options: {
    searches?: Array<Record<string, unknown>>;
    stores?: Array<Record<string, unknown>>;
  } = {},
) {
  const calls: DatabaseCall[] = [];
  const database = {
    prepare(sql: string) {
      let values: unknown[] = [];
      const statement = {
        bind(...bindings: unknown[]) {
          values = bindings;
          return statement;
        },
        async all<T>() {
          calls.push({ sql, values });
          const results = sql.includes('"ClientRecentSearch"')
            ? (options.searches ?? [])
            : (options.stores ?? []);
          return { results: results as T[] };
        },
        async run() {
          calls.push({ sql, values });
          return { success: true };
        },
      };
      return statement;
    },
  };
  return {
    database: database as unknown as D1Database,
    calls,
  };
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

const client = { id: 'client-1', role: 'CLIENT' };

describe('handleRecentHistoryRequest', () => {
  it('returns only the authenticated user’s latest searches and stores', async () => {
    const { database, calls } = createDatabase({
      searches: [{ query: 'farmácia', selectedName: 'Drogaria Central' }],
      stores: [
        {
          placeId: 'place-1',
          name: 'Drogaria Central',
          address: 'Centro, Imperatriz',
          group: 'pharmacy',
          typesJson: '["pharmacy"]',
          lat: -5.53,
          lng: -47.47,
          storeSlug: null,
        },
      ],
    });

    const response = await handleRecentHistoryRequest(
      new Request('https://api.example/search/history'),
      { DB: database },
      '/search/history',
      client,
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(response?.headers.get('Cache-Control')).toBe('private, no-store');
    await expect(response?.json()).resolves.toEqual({
      recentSearches: [
        { query: 'farmácia', selectedName: 'Drogaria Central' },
      ],
      recentStores: [
        {
          placeId: 'place-1',
          name: 'Drogaria Central',
          address: 'Centro, Imperatriz',
          group: 'pharmacy',
          types: ['pharmacy'],
          lat: -5.53,
          lng: -47.47,
          storeSlug: null,
        },
      ],
    });
    expect(calls).toHaveLength(2);
    expect(calls.every((call) => call.values[0] === client.id)).toBe(true);
  });

  it('records a selected search and the opened store for that user', async () => {
    const { database, calls } = createDatabase();
    const response = await handleRecentHistoryRequest(
      new Request('https://api.example/search/history/selection', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          query: 'farmácia',
          placeId: 'place-1',
          name: 'Drogaria Central',
          address: 'Centro, Imperatriz',
          group: 'pharmacy',
          types: ['pharmacy'],
          lat: -5.53,
          lng: -47.47,
          storeSlug: null,
        }),
      }),
      { DB: database },
      '/search/history/selection',
      client,
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toEqual({ saved: true });
    expect(calls).toHaveLength(4);
    expect(calls[0]?.sql).toContain('INSERT INTO "ClientRecentSearch"');
    expect(calls[0]?.values.slice(0, 4)).toEqual([
      client.id,
      'farmácia',
      'farmácia',
      'Drogaria Central',
    ]);
    expect(calls[1]?.sql).toContain('DELETE FROM "ClientRecentSearch"');
    expect(calls[2]?.sql).toContain('INSERT INTO "ClientRecentStore"');
    expect(calls[2]?.values.slice(0, 5)).toEqual([
      client.id,
      'place-1',
      'Drogaria Central',
      'Centro, Imperatriz',
      'pharmacy',
    ]);
    expect(calls[3]?.sql).toContain('DELETE FROM "ClientRecentStore"');
  });

  it('rejects invalid selection metadata before accessing D1', async () => {
    const { database, calls } = createDatabase();
    const response = await handleRecentHistoryRequest(
      new Request('https://api.example/search/history/selection', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          placeId: 'place-1',
          name: 'Drogaria Central',
          address: 'Centro, Imperatriz',
          group: 'unknown',
          types: [],
        }),
      }),
      { DB: database },
      '/search/history/selection',
      client,
      jsonResponse,
    );

    expect(response?.status).toBe(400);
    expect(calls).toHaveLength(0);
  });

  it.each([{ query: 42 }, { storeSlug: 42 }])(
    'rejects malformed optional selection fields',
    async (overrides) => {
      const { database, calls } = createDatabase();
      const response = await handleRecentHistoryRequest(
        new Request('https://api.example/search/history/selection', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            placeId: 'place-1',
            name: 'Drogaria Central',
            address: 'Centro, Imperatriz',
            group: 'pharmacy',
            types: [],
            ...overrides,
          }),
        }),
        { DB: database },
        '/search/history/selection',
        client,
        jsonResponse,
      );

      expect(response?.status).toBe(400);
      expect(calls).toHaveLength(0);
    },
  );

  it('restricts history to client accounts', async () => {
    const { database, calls } = createDatabase();
    const response = await handleRecentHistoryRequest(
      new Request('https://api.example/search/history'),
      { DB: database },
      '/search/history',
      { id: 'driver-1', role: 'PROVIDER' },
      jsonResponse,
    );

    expect(response?.status).toBe(403);
    expect(calls).toHaveLength(0);
  });
});
