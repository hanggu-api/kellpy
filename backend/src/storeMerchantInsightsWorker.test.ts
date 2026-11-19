import type { D1Database } from '@cloudflare/workers-types';
import { describe, expect, it } from 'vitest';
import { handleStoreMerchantInsightsRequest } from './storeMerchantInsightsWorker';

function createEnvironment(
  options: {
    promotionRows?: Array<Record<string, unknown>>;
    promotionSummary?: Record<string, unknown>;
  } = {},
) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const queries: string[] = [];
  const bindings: Array<{ sql: string; values: unknown[] }> = [];
  const database = {
    prepare(sql: string) {
      queries.push(sql);
      const statement = {
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          bindings.push({ sql, values });
          return statement;
        },
        async first() {
          if (sql.includes('FROM "Store" s')) {
            return {
              id: 'store-1',
              placeId: 'place-1',
              name: 'Smille Foods',
            };
          }
          if (sql.includes('FROM "StoreProduct"')) {
            return { priceCents: 2500 };
          }
          if (sql.includes('SELECT "id" FROM "StorePromotion"')) {
            return { id: 'promotion-1' };
          }
          if (sql.includes('SELECT p."id" FROM "StorePromotion" p')) {
            return { id: 'promotion-1' };
          }
          if (sql.includes('WITH event_summary')) {
            return options.promotionSummary ?? null;
          }
          if (sql.includes('FROM "StorePromotion"')) return null;
          return null;
        },
        async all() {
          if (sql.includes('WITH event_metrics')) {
            return { results: options.promotionRows ?? [] };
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
  };
  return {
    env: { DB: database as unknown as D1Database },
    statements,
    queries,
    bindings,
  };
}

const json = (body: unknown, status = 200) => Response.json(body, { status });

describe('Cloudflare store merchant insights routes', () => {
  it('creates a promotion for an owned product with a bounded discount', async () => {
    const environment = createEnvironment();
    const response = await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/promotions',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            productId: 'product-1',
            name: 'Semana especial',
            discountType: 'PERCENT',
            discountValue: 15,
            startsAt: '2026-11-12T00:00:00.000Z',
            endsAt: '2026-11-20T00:00:00.000Z',
            active: true,
          }),
        },
      ),
      environment.env,
      '/provider/stores/store-1/promotions',
      { id: 'provider-1', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      productId: 'product-1',
      name: 'Semana especial',
      discountType: 'PERCENT',
      discountValue: 15,
      active: true,
    });
    expect(environment.statements).toHaveLength(1);
    expect(environment.statements[0]?.sql).toContain(
      'INSERT INTO "StorePromotion"',
    );
  });

  it('saves a whitelisted artwork layout and validated palette on an owned promotion', async () => {
    const environment = createEnvironment();
    const design = {
      artworkTemplateId: 'split-editorial',
      artworkBackgroundColor: '#FFFFFF',
      artworkTextColor: '#241B31',
      artworkAccentColor: '#6426D6',
      artworkDiscountColor: '#188038',
      artworkButtonColor: '#D93025',
      artworkOfferColor: '#FFD54F',
    };
    const response = await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/promotions/promotion-1/artwork',
        {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(design),
        },
      ),
      environment.env,
      '/provider/stores/store-1/promotions/promotion-1/artwork',
      { id: 'provider-1', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: 'promotion-1',
      ...design,
    });
    expect(environment.statements).toHaveLength(1);
    expect(environment.statements[0]?.sql).toContain('"artworkTemplateId"=?');
    expect(environment.statements[0]?.values).toContain('split-editorial');
  });

  it('rejects unknown artwork layouts and invalid color values', async () => {
    const environment = createEnvironment();
    const response = await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/promotions/promotion-1/artwork',
        {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            artworkTemplateId: 'custom-script',
            artworkBackgroundColor: 'red',
            artworkTextColor: '#241B31',
            artworkAccentColor: '#6426D6',
            artworkDiscountColor: '#188038',
            artworkButtonColor: '#D93025',
            artworkOfferColor: '#FFD54F',
          }),
        },
      ),
      environment.env,
      '/provider/stores/store-1/promotions/promotion-1/artwork',
      { id: 'provider-1', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(400);
    expect(environment.statements).toHaveLength(0);
  });

  it('rejects reports for an invalid period before reading analytics', async () => {
    const environment = createEnvironment();
    const response = await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/analytics?period=2d',
      ),
      environment.env,
      '/provider/stores/store-1/analytics',
      { id: 'provider-1', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(400);
    expect(environment.queries).toHaveLength(1);
    expect(environment.statements).toHaveLength(0);
  });

  it('rejects insights access for clients before querying the store', async () => {
    const environment = createEnvironment();
    const response = await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/analytics',
      ),
      environment.env,
      '/provider/stores/store-1/analytics',
      { id: 'client-1', role: 'CLIENT' },
      json,
    );

    expect(response?.status).toBe(403);
    expect(environment.queries).toHaveLength(0);
  });

  it('records and reports store views using the ImportedPlace key', async () => {
    const environment = createEnvironment();
    const response = await handleStoreMerchantInsightsRequest(
      new Request('https://api.example/api/v1/stores/smille-foods/views', {
        method: 'POST',
      }),
      environment.env,
      '/stores/smille-foods/views',
      { id: 'client-1', role: 'CLIENT' },
      json,
    );

    expect(response?.status).toBe(201);
    expect(environment.statements[0]?.values[1]).toBe('place-1');

    await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/analytics',
      ),
      environment.env,
      '/provider/stores/store-1/analytics',
      { id: 'provider-1', role: 'PROVIDER' },
      json,
    );
    const viewQueries = environment.bindings.filter((binding) =>
      binding.sql.includes('FROM "StoreAnalyticsEvent"'),
    );
    expect(viewQueries).toHaveLength(2);
    expect(viewQueries.map(({ values }) => values[0])).toEqual([
      'place-1',
      'place-1',
    ]);
  });

  it('records client promotion views and clicks only for active promotions', async () => {
    const environment = createEnvironment();
    const response = await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/stores/smille-foods/promotions/promotion-1/events',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ eventType: 'CLICK' }),
        },
      ),
      environment.env,
      '/stores/smille-foods/promotions/promotion-1/events',
      { id: 'client-1', role: 'CLIENT' },
      json,
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toEqual({
      recorded: true,
      deduplicated: false,
    });
    expect(environment.queries[0]).toContain('p."deletedAt" IS NULL');
    expect(environment.statements[0]?.sql).toContain(
      'INSERT INTO "StorePromotionAnalyticsEvent"',
    );
    expect(environment.statements[0]?.values).toContain('promotion-1');
    expect(environment.statements[0]?.values).toContain('client-1');
    expect(environment.statements[0]?.values).toContain('CLICK');
    expect(environment.statements[0]?.sql).toContain('WHERE NOT EXISTS');
    expect(environment.statements[0]?.sql).toContain("date(?,'-3 hours')");
  });

  it('rejects invalid promotion event types without writing analytics', async () => {
    const environment = createEnvironment();
    const response = await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/stores/smille-foods/promotions/promotion-1/events',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ eventType: 'PURCHASE' }),
        },
      ),
      environment.env,
      '/stores/smille-foods/promotions/promotion-1/events',
      { id: 'client-1', role: 'CLIENT' },
      json,
    );

    expect(response?.status).toBe(400);
    expect(environment.statements).toHaveLength(0);
  });

  it('returns period totals and retains archived promotion metrics', async () => {
    const environment = createEnvironment({
      promotionSummary: {
        views: 12,
        clicks: 5,
        orders: 2,
        redemptions: 3,
        revenueCents: 5100,
      },
      promotionRows: [
        {
          id: 'promotion-1',
          name: 'Oferta arquivada',
          productId: 'product-1',
          productName: 'Hambúrguer',
          discountType: 'PERCENT',
          discountValue: 15,
          active: 0,
          deletedAt: '2026-11-16T12:00:00.000Z',
          views: 8,
          clicks: 3,
          orders: 1,
          redemptions: 2,
          revenueCents: 3400,
        },
      ],
    });
    const response = await handleStoreMerchantInsightsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/promotion-analytics?period=30d',
      ),
      environment.env,
      '/provider/stores/store-1/promotion-analytics',
      { id: 'provider-1', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      period: '30d',
      summary: {
        views: 12,
        clicks: 5,
        orders: 2,
        redemptions: 3,
        revenueCents: 5100,
      },
      promotions: [
        {
          id: 'promotion-1',
          archived: true,
          views: 8,
          clicks: 3,
          orders: 1,
          redemptions: 2,
          revenueCents: 3400,
        },
      ],
    });
    const metricsQuery = environment.queries.find((sql) =>
      sql.includes('WITH event_metrics'),
    );
    expect(metricsQuery).toContain('o."paymentStatus"=\'PAID\'');
  });
});
