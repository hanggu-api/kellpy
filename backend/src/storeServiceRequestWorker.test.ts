import { describe, expect, it, vi } from 'vitest';
import { handleStoreServiceRequest } from './storeServiceRequestWorker';

type Candidate = {
  storeId: string;
  placeId: string;
  name: string;
  profileJson: string | null;
  latitude: number;
  longitude: number;
};

function createEnvironment(options: {
  category?: Record<string, unknown> | null;
  quoteStore?: Candidate | null;
  candidates?: Candidate[];
  managedStore?: Record<string, unknown> | null;
  offer?: Record<string, unknown> | null;
  profession?: Record<string, unknown> | null;
  serviceOffering?: Record<string, unknown> | null;
  batchChanges?: number[];
} = {}) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const batches: string[][] = [];
  const env = {
    DB: {
      prepare(sql: string) {
        const statement = {
          sql,
          values: [] as unknown[],
          bind(...values: unknown[]) {
            statement.values = values;
            statements.push({ sql, values });
            return statement;
          },
          async first() {
            if (sql.includes('FROM "StoreBusinessCategory"')) {
              return options.category ?? { id: 'bricklayer' };
            }
            if (sql.includes('FROM "ServiceOffering"')) {
              return options.serviceOffering ?? null;
            }
            if (sql.includes('FROM "ServiceProfession"')) {
              return options.profession ?? null;
            }
            if (sql.includes('JOIN "ImportedPlace"')) {
              return options.quoteStore ?? null;
            }
            if (
              sql.includes('FROM "StoreAdmin"') ||
              sql.includes('JOIN "StoreAdmin"')
            ) {
              return options.managedStore === null
                ? null
                : options.managedStore ?? { id: 'store-1' };
            }
            if (sql.includes('FROM "StoreServiceRequestOffer" o')) {
              return options.offer ?? {
                offerStatus: 'SENT',
                status: 'OPEN',
                requestType: 'EMERGENCY',
                customerId: 'client-1',
              };
            }
            return null;
          },
          async all() {
            if (sql.includes('SELECT "userId" FROM "StoreAdmin"')) {
              return { results: [{ userId: 'owner-1' }] };
            }
            return { results: options.candidates ?? [] };
          },
        };
        return statement;
      },
      async batch(batchStatements: Array<{ sql: string }>) {
        batches.push(batchStatements.map((statement) => statement.sql));
        return batchStatements.map((_, index) => ({
          meta: { changes: options.batchChanges?.[index] ?? 1 },
        }));
      },
    },
  } as never;
  return { env, statements, batches };
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function request(
  path: string,
  body?: Record<string, unknown>,
  method = body ? 'POST' : 'GET',
) {
  return new Request(`https://api.example/api/v1${path}`, {
    method,
    headers: body ? { 'Content-Type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
  });
}

describe('store service request routes', () => {
  it('creates a quote request without payment and targets its selected store', async () => {
    const environment = createEnvironment({
      quoteStore: {
        storeId: 'store-1',
        placeId: 'place-1',
        name: 'Reformas do João',
        profileJson: null,
        latitude: -5.52,
        longitude: -47.48,
      },
    });
    const response = await handleStoreServiceRequest(
      request('/client/store-service-requests', {
        requestType: 'QUOTE',
        businessCategoryId: 'bricklayer',
        storeId: 'store-1',
        description: 'Preciso rebocar uma parede da sala.',
        serviceAddress: 'Rua Principal, 10',
        serviceCity: 'Imperatriz',
        latitude: -5.52,
        longitude: -47.48,
      }),
      environment.env,
      '/client/store-service-requests',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      requestType: 'QUOTE',
      status: 'OPEN',
      providerCount: 1,
      paymentRequired: false,
    });
    expect(environment.batches[0]).toHaveLength(2);
    expect(environment.batches[0]![0]).toContain(
      'INSERT INTO "StoreServiceRequest"',
    );
    expect(environment.batches[0]![1]).toContain(
      'INSERT INTO "StoreServiceRequestOffer"',
    );
  });

  it('broadcasts profession requests to matching providers in the same city without disclosing the address', async () => {
    const notifyUser = vi.fn(
      async (_userId: string, _notification: unknown) => {},
    );
    const environment = createEnvironment({
      profession: { cboCode: '715210' },
      candidates: [
        {
          storeId: 'provider-1',
          placeId: 'place-1',
          name: 'Pedreiro A',
          profileJson: null,
          latitude: 0,
          longitude: 0,
        },
        {
          storeId: 'provider-2',
          placeId: 'place-2',
          name: 'Pedreiro B',
          profileJson: null,
          latitude: 0,
          longitude: 0,
        },
      ],
    });
    const response = await handleStoreServiceRequest(
      request('/client/store-service-requests', {
        requestType: 'QUOTE',
        businessCategoryId: 'service_professional',
        professionCode: '715210',
        description: 'Preciso levantar uma parede no quintal.',
        serviceAddress: 'Rua Secreta, 123',
        serviceCity: 'Imperatriz',
        serviceNeighborhood: 'Centro',
        latitude: -5.52,
        longitude: -47.48,
      }),
      environment.env,
      '/client/store-service-requests',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
      notifyUser,
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      providerCount: 2,
      paymentRequired: false,
    });
    expect(environment.batches[0]).toHaveLength(3);
    expect(environment.batches[0]![0]).toContain('"professionCode"');
    expect(notifyUser).toHaveBeenCalledTimes(2);
    expect(JSON.stringify(notifyUser.mock.calls)).not.toContain('Rua Secreta');
    const requestInsert = environment.statements.find((statement) =>
      statement.sql.includes('INSERT INTO "StoreServiceRequest"'),
    );
    expect(requestInsert?.values).toContain('Imperatriz');
    expect(requestInsert?.values).toContain('Centro');
  });

  it('stores the selected service only when it belongs to the chosen profession', async () => {
    const environment = createEnvironment({
      profession: { cboCode: '911205' },
      serviceOffering: {
        id: 'refrigeracao-instalacao-split',
        professionCode: '911205',
      },
      candidates: [{
        storeId: 'provider-1',
        placeId: 'place-1',
        name: 'Refrigeração do João',
        profileJson: null,
        latitude: 0,
        longitude: 0,
      }],
    });
    const response = await handleStoreServiceRequest(
      request('/client/store-service-requests', {
        requestType: 'QUOTE',
        businessCategoryId: 'service_professional',
        professionCode: '911205',
        serviceOfferingId: 'refrigeracao-instalacao-split',
        description: 'Preciso instalar um ar-condicionado split.',
        serviceAddress: 'Rua Principal, 10',
        serviceCity: 'Imperatriz',
        latitude: -5.52,
        longitude: -47.48,
      }),
      environment.env,
      '/client/store-service-requests',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
    const requestInsert = environment.statements.find((statement) =>
      statement.sql.includes('INSERT INTO "StoreServiceRequest"'),
    );
    expect(requestInsert?.values).toContain('refrigeracao-instalacao-split');
  });

  it('rejects a service offering that belongs to a different profession', async () => {
    const environment = createEnvironment({
      profession: { cboCode: '715210' },
      serviceOffering: {
        id: 'refrigeracao-instalacao-split',
        professionCode: '911205',
      },
    });
    const response = await handleStoreServiceRequest(
      request('/client/store-service-requests', {
        requestType: 'QUOTE',
        businessCategoryId: 'service_professional',
        professionCode: '715210',
        serviceOfferingId: 'refrigeracao-instalacao-split',
        description: 'Preciso instalar um ar-condicionado split.',
        serviceAddress: 'Rua Principal, 10',
        serviceCity: 'Imperatriz',
        latitude: -5.52,
        longitude: -47.48,
      }),
      environment.env,
      '/client/store-service-requests',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(400);
    expect(environment.batches).toHaveLength(0);
  });

  it('dispatches urgent requests only to providers inside their configured radius', async () => {
    const notifyUser = vi.fn(
      async (_userId: string, _notification: unknown) => {},
    );
    const environment = createEnvironment({
      candidates: [
        {
          storeId: 'near',
          placeId: 'near-place',
          name: 'Chaveiro perto',
          profileJson: '{"service_radius_km":10,"emergency_available":true}',
          latitude: -5.521,
          longitude: -47.481,
        },
        {
          storeId: 'far',
          placeId: 'far-place',
          name: 'Chaveiro longe',
          profileJson: '{"service_radius_km":1,"emergency_available":true}',
          latitude: -5.7,
          longitude: -47.7,
        },
        {
          storeId: 'disabled',
          placeId: 'disabled-place',
          name: 'Indisponível',
          profileJson: '{"service_radius_km":10,"emergency_available":false}',
          latitude: -5.521,
          longitude: -47.481,
        },
      ],
    });
    const response = await handleStoreServiceRequest(
      request('/client/store-service-requests', {
        requestType: 'EMERGENCY',
        businessCategoryId: 'bricklayer',
        description: 'Vazamento grande no banheiro agora.',
        serviceAddress: 'Rua Principal, 10',
        serviceCity: 'Imperatriz',
        latitude: -5.52,
        longitude: -47.48,
      }),
      environment.env,
      '/client/store-service-requests',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
      notifyUser,
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      requestType: 'EMERGENCY',
      providerCount: 1,
      paymentRequired: false,
    });
    expect(environment.batches[0]).toHaveLength(2);
    expect(notifyUser).toHaveBeenCalledTimes(1);
    expect(notifyUser.mock.calls[0]?.[0]).toBe('owner-1');
  });

  it('requires store ownership before listing provider requests', async () => {
    const environment = createEnvironment({ managedStore: null });
    const response = await handleStoreServiceRequest(
      request('/provider/stores/store-1/service-requests'),
      environment.env,
      '/provider/stores/store-1/service-requests',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );

    expect(response?.status).toBe(404);
    expect(environment.batches).toHaveLength(0);
  });

  it('does not coerce missing coordinates to a valid zero coordinate', async () => {
    const environment = createEnvironment();
    const response = await handleStoreServiceRequest(
      request('/client/store-service-requests', {
        requestType: 'EMERGENCY',
        businessCategoryId: 'bricklayer',
        description: 'Vazamento grande no banheiro agora.',
        serviceAddress: 'Rua Principal, 10',
        serviceCity: 'Imperatriz',
        latitude: null,
        longitude: -47.48,
      }),
      environment.env,
      '/client/store-service-requests',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(400);
    expect(environment.batches).toHaveLength(0);
  });

  it('limits offer cancellation updates to the owning customer', async () => {
    const environment = createEnvironment();
    const response = await handleStoreServiceRequest(
      request(
        '/client/store-service-requests/request-1/cancel',
        {},
        'POST',
      ),
      environment.env,
      '/client/store-service-requests/request-1/cancel',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(environment.batches[0]?.[1]).toContain('"customerId"=?');
    expect(environment.statements.at(-1)?.values).toContain('client-1');
  });

  it('accepts one urgent offer and closes competing offers atomically', async () => {
    const environment = createEnvironment();
    const response = await handleStoreServiceRequest(
      request(
        '/provider/stores/store-1/service-requests/request-1/respond',
        { decision: 'ACCEPT' },
      ),
      environment.env,
      '/provider/stores/store-1/service-requests/request-1/respond',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: 'request-1',
      status: 'ASSIGNED',
    });
    expect(environment.batches[0]).toHaveLength(3);
    expect(environment.batches[0]![0]).toContain('"assignedStoreId" IS NULL');
    expect(environment.batches[0]![2]).toContain('"storeId"<>?');
  });

  it('stores quote responses per offer without assigning the request early', async () => {
    const environment = createEnvironment({
      offer: {
        offerStatus: 'SENT',
        status: 'OPEN',
        requestType: 'QUOTE',
        customerId: 'client-1',
      },
    });
    const response = await handleStoreServiceRequest(
      request(
        '/provider/stores/store-1/service-requests/request-1/respond',
        { decision: 'QUOTE', quotedAmountCents: 12500, note: 'Inclui material.' },
      ),
      environment.env,
      '/provider/stores/store-1/service-requests/request-1/respond',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: 'request-1',
      status: 'QUOTED',
      quotedAmountCents: 12500,
    });
    expect(environment.batches[0]).toHaveLength(1);
    expect(environment.batches[0]![0]).toContain(
      'UPDATE "StoreServiceRequestOffer"',
    );
    expect(environment.batches[0]![0]).toContain('"quotedAmountCents"=?');
    expect(environment.batches[0]![0]).not.toContain(
      'UPDATE "StoreServiceRequest"',
    );
  });

  it('selects one quoted offer and closes competitors atomically', async () => {
    const environment = createEnvironment();
    const response = await handleStoreServiceRequest(
      request(
        '/client/store-service-requests/request-1/offers/store-1/select',
        {},
      ),
      environment.env,
      '/client/store-service-requests/request-1/offers/store-1/select',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: 'request-1',
      storeId: 'store-1',
      status: 'ASSIGNED',
    });
    expect(environment.batches[0]).toHaveLength(3);
    expect(environment.batches[0]![0]).toContain('"customerId"=?');
    expect(environment.batches[0]![1]).toContain('"status"=\'ACCEPTED\'');
    expect(environment.batches[0]![2]).toContain('"storeId"<>?');
  });

  it('rejects malformed encoded route identifiers without throwing', async () => {
    const response = await handleStoreServiceRequest(
      request(
        '/client/store-service-requests/%E0%A4%A/cancel',
        undefined,
        'POST',
      ),
      createEnvironment().env,
      '/client/store-service-requests/%E0%A4%A/cancel',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );
    expect(response?.status).toBe(400);
  });
});
