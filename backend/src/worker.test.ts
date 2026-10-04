import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { webcrypto } from 'node:crypto';
vi.mock('./rideRoom', () => ({ RideRoom: class {} }));
import worker, { type Env } from './worker';

const jwtSecret = 'worker-test-secret';
const places = [
  { id: 'near', name: 'Lugar próximo', address: 'Centro', neighborhood: 'Centro', city: 'Imperatriz', state: 'MA', postcode: null, lat: -5.53, lng: -47.47, category: 'restaurant', phone: null, website: null, openingHours: null, openNow: null, source: 'test' },
  { id: 'far', name: 'Lugar distante', address: 'Outro bairro', neighborhood: null, city: 'Imperatriz', state: 'MA', postcode: null, lat: -5.6, lng: -47.47, category: 'restaurant', phone: null, website: null, openingHours: null, openNow: null, source: 'test' },
];

  function createDatabase(options: {
    role?: string;
    client?: { email: string | null; name?: string };
    paymentTransaction?: Record<string, unknown> | null;
    verification?: { id: string } | null;
    service?: Record<string, unknown> | null;
    provider?: Record<string, unknown> | null;
    providerUserId?: string;
    providerLocation?: Record<string, unknown> | null;
    passengerLocation?: Record<string, unknown> | null;
    driverLocation?: Record<string, unknown> | null;
    offer?: Record<string, unknown> | null;
    dispatchProviders?: Array<Record<string, unknown>>;
    layout?: Record<string, unknown> | null;
    homeLayouts?: Array<Record<string, unknown>>;
    homeBlocks?: Array<Record<string, unknown>>;
  } = {}) {
  const statements: string[] = [];
  const role = options.role ?? 'CLIENT';
  let serviceState = options.service ? { ...options.service } : null;
  const database = {
    prepare(sql: string) {
      statements.push(sql);
      const statement = {
        boundValues: [] as unknown[],
        bind(...values: unknown[]) { statement.boundValues = values; return statement; },
        async first() {
          if (sql.includes('SELECT "role","active" FROM "User"')) return { role, active: 1 };
          if (sql.includes('SELECT "email"')) return options.client ?? null;
          if (sql.includes('FROM "PaymentTransaction"')) return options.paymentTransaction ?? null;
          if (sql.includes('FROM "HomeLayout"')) {
            if (sql.includes('"key"=?')) {
              return options.homeLayouts?.find((layout) => layout.key === statement.boundValues[0])
                ?? options.layout
                ?? null;
            }
            return options.layout ?? null;
          }
          if (sql.includes('FROM "VerificationCase"')) return options.verification ?? null;
          if (sql.includes('FROM "ServiceOffer" so JOIN "ServiceRequest"')) return options.offer ?? null;
          if (sql.includes('FROM "Provider" p JOIN "User" u')) return options.provider ?? null;
          if (sql.includes('FROM "ProviderLocation"')) return options.providerLocation ?? null;
          if (sql.includes('FROM "RideLocation"')) {
            return statement.boundValues[2] === 'CLIENT'
              ? options.passengerLocation ?? null
              : options.driverLocation ?? null;
          }
          if (sql.includes('WHERE "id" = ? AND ("clientId" = ? OR "providerId" IN')) {
            const row = serviceState ? { ...serviceState } : null;
            if (!row) return null;
            const isClient = role === 'CLIENT' && row.clientId === statement.boundValues[1];
            const isAssignedProvider = role === 'PROVIDER' &&
              row.providerId != null &&
              row.providerId === options.provider?.id &&
              (options.providerUserId ?? options.provider?.userId) === statement.boundValues[2];
            return isClient || isAssignedProvider ? row : null;
          }
          if (sql.includes('FROM "Provider" WHERE "userId"')) {
            return options.provider ? { id: options.provider.id } : { id: 'provider-1' };
          }
          if (sql.includes('FROM "ServiceRequest" s JOIN "User"')) {
            return serviceState ? { ...serviceState, clientEmail: options.client?.email ?? null } : null;
          }
          if (sql.includes('FROM "ServiceRequest"')) return serviceState ? { ...serviceState } : null;
          return null;
        },
        async all() {
          if (sql.includes('FROM "ImportedPlace"')) return { results: places };
          if (sql.includes('FROM "HomeBlock"')) {
            const blocks = options.homeBlocks ?? [];
            return { results: sql.includes('"enabled"=1') ? blocks.filter((block) => block.enabled === 1) : blocks };
          }
          if (sql.includes('FROM "VerificationAsset"')) return { results: [] };
          if (sql.includes('SELECT p."id",p."userId"') && sql.includes('FROM "Provider" p')) {
            return { results: options.dispatchProviders ?? [] };
          }
          if (sql.includes('FROM "ServiceOffer"')) return { results: [{ providerId: 'provider-1' }] };
          if (sql.includes('FROM "Provider" p')) return { results: [{
            id: 'provider-1', name: 'Motorista', avatarUrl: null, vehicleType: 'carro',
            vehicleModel: 'Modelo', vehicleColor: 'Azul', vehiclePlate: 'ABC-1234', lat: -5.53, lng: -47.47,
          }] };
          return { results: [] };
        },
        async run() {
          if (sql.startsWith('INSERT INTO "ServiceRequest"')) {
            if (!serviceState) serviceState = {};
            const values = statement.boundValues;
            Object.assign(serviceState, {
              id: values[0],
              clientId: values[1],
              title: values[2],
              category: values[3],
              originAddress: values[4],
              originLat: values[5],
              originLng: values[6],
              destAddress: values[7],
              destLat: values[8],
              destLng: values[9],
              suggestedPrice: values[10],
              baseFare: values[11],
              finalAmount: values[12],
              routeDistanceM: values[13],
              paymentMethod: values[14],
              startPin: values[15],
              createdAt: values[16],
              updatedAt: values[17],
              status: values[18],
              paymentStatus: values[19],
              carriedCardFareBalance: values[20],
            });
          }
          if (serviceState && sql.includes('UPDATE "ServiceRequest" SET "status"=?,"paymentStatus"=?')) {
            serviceState.status = statement.boundValues[0];
            serviceState.paymentStatus = statement.boundValues[1];
            serviceState.paymentExternalId = statement.boundValues[2];
          }
          if (serviceState && sql.includes('UPDATE "ServiceRequest" SET "status"')) {
            serviceState.status = statement.boundValues[0];
            if (sql.includes('"providerId" = NULL')) serviceState.providerId = null;
          }
          return { success: true, meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch() { return []; },
  };
  return { DB: database as unknown as D1Database, statements };
}

function encode(value: string): string {
  return Buffer.from(value).toString('base64url');
}

async function bearerToken(role = 'CLIENT'): Promise<string> {
  const header = encode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = encode(JSON.stringify({ sub: 'test-user', role, exp: Math.floor(Date.now() / 1000) + 60 }));
  const key = await webcrypto.subtle.importKey('raw', new TextEncoder().encode(jwtSecret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const signature = await webcrypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${header}.${payload}`));
  return `${header}.${payload}.${Buffer.from(signature).toString('base64url')}`;
}

function makeEnv(database = createDatabase(), roleAi?: Ai): Env {
  return {
    ...database,
    ASSETS_BUCKET: { head: vi.fn(async () => null), put: vi.fn(), delete: vi.fn() } as unknown as R2Bucket,
    AI: roleAi as Ai,
    RIDE_ROOMS: {} as DurableObjectNamespace,
    JWT_SECRET: jwtSecret,
  };
}

async function request(path: string, env: Env, init: RequestInit = {}, role = 'CLIENT'): Promise<Response> {
  const token = await bearerToken(role);
  const headers = new Headers(init.headers);
  headers.set('Authorization', `Bearer ${token}`);
  if (init.body) headers.set('Content-Type', 'application/json');
  return worker.fetch(new Request(`https://worker.test/api/v1${path}`, { ...init, headers }), env);
}

describe('Cloudflare Worker routes', () => {
  beforeEach(() => {
    vi.stubGlobal('crypto', webcrypto);
    vi.stubGlobal('atob', (value: string) => Buffer.from(value, 'base64').toString('binary'));
    vi.stubGlobal('btoa', (value: string) => Buffer.from(value, 'binary').toString('base64'));
  });

  afterEach(() => vi.unstubAllGlobals());

  it('correlates rejected logins without exposing the rejection cause to clients', async () => {
    const warning = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    const response = await worker.fetch(new Request('https://worker.test/api/v1/auth/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 'private@example.com', password: 'not-a-real-password' }),
    }), makeEnv());
    const payload = await response.json() as Record<string, string>;
    const loggedEvent = warning.mock.calls[0][0] as Record<string, string>;

    expect(response.status).toBe(401);
    expect(payload).toMatchObject({
      error: 'Credenciais inválidas',
      code: 'AUTH_INVALID_CREDENTIALS',
      requestId: expect.any(String),
    });
    expect(JSON.stringify(payload)).not.toContain('user_not_found');
    expect(loggedEvent).toMatchObject({
      event: 'auth.login.rejected',
      requestId: payload.requestId,
      reason: 'user_not_found',
    });
    expect(loggedEvent).not.toHaveProperty('email');
    expect(loggedEvent).not.toHaveProperty('password');
    warning.mockRestore();
  });

  it('returns a correlated service-unavailable error when D1 login reads are quota-limited', async () => {
    const env = makeEnv();
    const originalPrepare = env.DB.prepare.bind(env.DB);
    vi.spyOn(env.DB, 'prepare').mockImplementation((query) => {
      if (query.includes('SELECT * FROM "User"')) {
        throw new Error("D1_ERROR: exceeded daily row read limit");
      }
      return originalPrepare(query);
    });
    const errorLog = vi.spyOn(console, 'error').mockImplementation(() => undefined);
    const response = await worker.fetch(new Request('https://worker.test/api/v1/auth/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 'private@example.com', password: 'not-a-real-password' }),
    }), env);
    const payload = await response.json() as Record<string, string>;
    const loggedEvent = errorLog.mock.calls[0][0] as Record<string, string>;

    expect(response.status).toBe(503);
    expect(payload).toMatchObject({
      code: 'AUTH_D1_QUOTA',
      requestId: expect.any(String),
    });
    expect(loggedEvent).toMatchObject({
      event: 'auth.login.database_unavailable',
      requestId: payload.requestId,
      category: 'd1_quota',
    });
    expect(loggedEvent.message).toContain('row read limit');
    errorLog.mockRestore();
  });

  it('filters food results by radius and returns the nearest catalog place', async () => {
    const env = makeEnv();
    const response = await request('/food/nearby?lat=-5.53&lng=-47.47&radiusKm=0.5', env);
    expect(response.status).toBe(200);
    const result = await response.json() as Array<{ id: string; distanceKm: number }>;
    expect(result.map((place) => place.id)).toEqual(['near']);
    expect(result[0].distanceKm).toBe(0);
  });

  it('rejects incomplete service requests before inserting a ride', async () => {
    const database = createDatabase();
    const response = await request('/services', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ title: 'R', category: 'carro' }),
    });
    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "ServiceRequest"'))).toBe(false);
  });

  it('authorizes a card before querying providers for dispatch', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test', name: 'Passageiro' },
    });
    const mercadoPagoFetch = vi.fn(async (_input: string | URL | Request, init?: RequestInit) => {
      const payload = JSON.parse(String(init?.body)) as Record<string, unknown>;
      expect(payload).toMatchObject({
        capture_mode: 'manual',
        description: 'Corrida carro: Origem → Destino',
        items: [{
          title: 'Corrida carro: Origem → Destino',
          external_code: expect.any(String),
        }],
        payer: {
          email: 'passenger@example.test',
          first_name: 'Passageiro',
          identification: { type: 'CPF', number: '12345678909' },
        },
        transactions: {
          payments: [{
            payment_method: {
              id: 'visa',
              type: 'credit_card',
              token: 'tokenized-card',
              installments: 1,
            },
          }],
        },
      });
      return Response.json({
        id: 'order-auth-1',
        status: 'action_required',
        status_detail: 'waiting_capture',
        transactions: {
          payments: [{ status: 'action_required', status_detail: 'waiting_capture' }],
        },
      });
    });
    vi.stubGlobal('fetch', mercadoPagoFetch);
    const env = {
      ...makeEnv(database),
      MERCADO_PAGO_ACCESS_TOKEN: 'test-access-token',
    };

    const response = await request('/services', env, {
      method: 'POST',
      body: JSON.stringify({
        title: 'Corrida de teste',
        category: 'carro',
        originAddress: 'Origem',
        originLat: -5.53,
        originLng: -47.47,
        destAddress: 'Destino',
        destLat: -5.54,
        destLng: -47.48,
        paymentMethod: 'CARD',
        cardToken: 'tokenized-card',
        paymentMethodId: 'visa',
        paymentMethodType: 'credit_card',
        installments: 1,
        identificationNumber: '12345678909',
      }),
    });
    const result = await response.json() as Record<string, unknown>;
    const authorizationIndex = database.statements.findIndex((sql) =>
      sql.startsWith('INSERT INTO "PaymentTransaction"'),
    );
    const dispatchQueryIndex = database.statements.findIndex((sql) =>
      sql.includes('SELECT p."id",p."userId"'),
    );

    expect(response.status).toBe(201);
    expect(result).toMatchObject({ status: 'PENDING', paymentStatus: 'AUTHORIZED' });
    expect(mercadoPagoFetch).toHaveBeenCalledOnce();
    expect(authorizationIndex).toBeGreaterThan(-1);
    expect(dispatchQueryIndex).toBeGreaterThan(authorizationIndex);
  });

  it('returns the existing ride when a create request is retried with its idempotency key', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test' },
      service: {
        id: 'ride-existing-1',
        clientId: 'test-user',
        title: 'Corrida de teste',
        category: 'carro',
        originAddress: 'Origem',
        originLat: -5.53,
        originLng: -47.47,
        destAddress: 'Destino',
        destLat: -5.54,
        destLng: -47.48,
        paymentMethod: 'CARD',
        status: 'OFFERED',
        paymentStatus: 'AUTHORIZED',
        idempotencyKey: 'ride:test-retry',
      },
    });

    const response = await request('/services', makeEnv(database), {
      method: 'POST',
      headers: { 'Idempotency-Key': 'ride:test-retry' },
      body: JSON.stringify({
        title: 'Corrida de teste',
        category: 'carro',
        originAddress: 'Origem',
        originLat: -5.53,
        originLng: -47.47,
        destAddress: 'Destino',
        destLat: -5.54,
        destLng: -47.48,
        paymentMethod: 'CARD',
        cardToken: 'tokenized-card',
        paymentMethodId: 'visa',
        paymentMethodType: 'credit_card',
        installments: 1,
        identificationNumber: '12345678909',
      }),
    });

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ id: 'ride-existing-1' });
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "ServiceRequest"'))).toBe(false);
  });

  it('does not dispatch a card ride when Mercado Pago declines authorization', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test', name: 'Passageiro' },
    });
    vi.stubGlobal('fetch', vi.fn(async () => Response.json({
      id: 'order-declined-1',
      status: 'failed',
      transactions: { payments: [{ status: 'rejected', status_detail: 'cc_rejected_other_reason' }] },
    })));
    const env = {
      ...makeEnv(database),
      MERCADO_PAGO_ACCESS_TOKEN: 'test-access-token',
    };

    const response = await request('/services', env, {
      method: 'POST',
      body: JSON.stringify({
        title: 'Corrida de teste',
        category: 'carro',
        originAddress: 'Origem',
        originLat: -5.53,
        originLng: -47.47,
        destAddress: 'Destino',
        destLat: -5.54,
        destLng: -47.48,
        paymentMethod: 'CARD',
        cardToken: 'tokenized-card',
        paymentMethodId: 'visa',
        paymentMethodType: 'credit_card',
        installments: 1,
        identificationNumber: '12345678909',
      }),
    });

    expect(response.status).toBe(402);
    expect(await response.json()).toMatchObject({ code: 'CARD_PREAUTHORIZATION_FAILED' });
    expect(database.statements.some((sql) => sql.includes('SELECT p."id",p."userId"'))).toBe(false);
  });

  it('captures the existing authorization instead of creating a second card order', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test' },
      service: {
        id: 'ride-card-1',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'COMPLETED',
        paymentMethod: 'CARD',
        paymentStatus: 'AUTHORIZED',
        paymentExternalId: 'order-auth-1',
        finalAmount: 12,
        destLat: -5.54,
        destLng: -47.48,
      },
      paymentTransaction: {
        amount: 10,
        externalId: 'order-auth-1',
        status: 'AUTHORIZED',
      },
    });
    const mercadoPagoFetch = vi.fn(async (input: string | URL | Request) => {
      expect(String(input)).toBe('https://api.mercadopago.com/v1/orders/order-auth-1/capture');
      return Response.json({
        id: 'order-auth-1',
        status: 'processed',
        status_detail: 'accredited',
        transactions: { payments: [{ status: 'processed', status_detail: 'accredited' }] },
      });
    });
    vi.stubGlobal('fetch', mercadoPagoFetch);
    const env = {
      ...makeEnv(database),
      MERCADO_PAGO_ACCESS_TOKEN: 'test-access-token',
    };

    const response = await request('/payments/checkout/ride-card-1', env, {
      method: 'POST',
      body: JSON.stringify({}),
    });

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      serviceId: 'ride-card-1',
      amount: 12,
      paymentStatus: 'PAID',
    });
    expect(mercadoPagoFetch).toHaveBeenCalledOnce();
    expect(database.statements.some((sql) =>
      sql.includes('deferredCardFareBalancePostedAt') &&
      sql.startsWith('UPDATE "ServiceRequest"'),
    )).toBe(true);
    expect(database.statements.some((sql) =>
      sql.includes('pendingCardFareBalance') && sql.startsWith('UPDATE "User"'),
    )).toBe(true);
  });

  it('restores a carried card balance when a preauthorized ride is cancelled', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-card-cancelled',
        clientId: 'test-user',
        providerId: null,
        status: 'ACCEPTED',
        paymentMethod: 'CARD',
        paymentStatus: 'AUTHORIZED',
        carriedCardFareBalance: 2.5,
        finalAmount: 12.5,
      },
      paymentTransaction: {
        externalId: 'order-auth-cancelled',
        status: 'AUTHORIZED',
      },
    });
    const mercadoPagoFetch = vi.fn(async () => Response.json({ id: 'order-auth-cancelled', status: 'cancelled' }));
    vi.stubGlobal('fetch', mercadoPagoFetch);
    const env = {
      ...makeEnv(database),
      MERCADO_PAGO_ACCESS_TOKEN: 'test-access-token',
    };

    const response = await request('/services/ride-card-cancelled/status', env, {
      method: 'POST',
      body: JSON.stringify({ status: 'CANCELLED' }),
    });

    expect(response.status).toBe(200);
    expect(mercadoPagoFetch).toHaveBeenCalledOnce();
    expect(database.statements.some((sql) =>
      sql.startsWith('UPDATE "ServiceRequest"') &&
      sql.includes('"paymentStatus" IN (?,?)') &&
      sql.includes('"carriedCardFareBalance"=?'),
    )).toBe(true);
    expect(database.statements.some((sql) =>
      sql.startsWith('UPDATE "User"') &&
      sql.includes('"pendingCardFareBalance"="pendingCardFareBalance"+?') &&
      sql.includes('changes()=1'),
    )).toBe(true);
  });

  it('does not submit provider verification until required assets exist', async () => {
    const database = createDatabase({ role: 'PROVIDER', verification: { id: 'case-1' } });
    const response = await request('/verification/provider/submit', makeEnv(database), { method: 'POST' });
    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.startsWith('UPDATE "VerificationCase"'))).toBe(false);
  });

  it('replaces an existing asset when the provider uploads a newer file of the same type', async () => {
    const database = createDatabase({ role: 'PROVIDER', verification: { id: 'case-1' } });
    const response = await request('/verification/provider/assets/presign', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ type: 'ID_FRONT', contentType: 'image/jpeg', sizeBytes: 2048 }),
    });
    expect(response.status).toBe(201);
    expect(database.statements.some((sql) => sql.includes('ON CONFLICT("caseId","type") DO UPDATE'))).toBe(true);
  });

  it('uses Workers AI analysis and records the query', async () => {
    const database = createDatabase();
    const ai = { run: vi.fn(async () => ({ response: JSON.stringify({
      correctedQuery: 'farmácia', intent: 'busca_farmacia', category: 'health', suggestions: ['farmácia'], confidence: 0.9,
    }) })) } as unknown as Ai;
    const response = await request('/ai/analyze?q=farmacia', makeEnv(database, ai));
    expect(response.status).toBe(200);
    expect(ai.run).toHaveBeenCalledOnce();
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "SearchQueryLog"'))).toBe(true);
    expect((await response.json() as { category: string }).category).toBe('health');
  });

  it('persists learned terms when a search result is selected', async () => {
    const database = createDatabase();
    const response = await request('/learning/select', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ query: 'pizza perto', intent: 'busca_comida', label: 'Pizzaria Central' }),
    });
    expect(response.status).toBe(204);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "SearchIndexEntry"'))).toBe(true);
  });

  it('does not expose plate or exact location before a driver accepts', async () => {
    const database = createDatabase({ service: {
      id: 'ride-1', clientId: 'test-user', providerId: null, status: 'OFFERED', startPin: '1234',
    } });
    const response = await request('/services/ride-1', makeEnv(database));
    expect(response.status).toBe(200);
    const body = await response.json() as { notifiedDrivers: Array<Record<string, unknown>> };
    expect(body.notifiedDrivers).toHaveLength(1);
    expect(body.notifiedDrivers[0]).not.toHaveProperty('vehiclePlate');
    expect(body.notifiedDrivers[0]).not.toHaveProperty('lat');
    expect(body.notifiedDrivers[0]).not.toHaveProperty('lng');
  });

  it('returns both live positions to the owning passenger and assigned driver only', async () => {
    const service = {
      id: 'ride-1', clientId: 'test-user', providerId: 'provider-1',
      status: 'ACCEPTED', startPin: '1234', originLat: -5.51, originLng: -47.45,
    };
    const provider = {
      id: 'provider-1', userId: 'driver-user', vehicleType: 'carro',
      vehicleModel: 'Onix', vehicleColor: 'Azul', vehiclePlate: 'ABC-1234',
      name: 'Motorista',
    };
    const database = createDatabase({
      service,
      provider,
      passengerLocation: {
        lat: -5.52, lng: -47.46, capturedAt: '2026-09-29T12:00:00.000Z',
      },
      driverLocation: {
        lat: -5.50, lng: -47.44, capturedAt: '2026-09-29T12:00:05.000Z',
      },
    });

    const clientResponse = await request('/services/ride-1', makeEnv(database));
    expect(clientResponse.status).toBe(200);
    const clientRide = await clientResponse.json() as Record<string, any>;
    expect(clientRide.assignedDriver).toMatchObject({
      lat: -5.50,
      lng: -47.44,
      locationUpdatedAt: '2026-09-29T12:00:05.000Z',
    });
    expect(clientRide.passengerLocation).toEqual({
      lat: -5.52,
      lng: -47.46,
      updatedAt: '2026-09-29T12:00:00.000Z',
    });
    expect(clientRide.startPin).toBe('1234');

    const providerDatabase = createDatabase({
      role: 'PROVIDER',
      service: { ...service, clientId: 'client-user', startPin: '5678' },
      provider: { ...provider, userId: 'test-user' },
      passengerLocation: {
        lat: -5.52, lng: -47.46, capturedAt: '2026-09-29T12:00:00.000Z',
      },
      driverLocation: {
        lat: -5.50, lng: -47.44, capturedAt: '2026-09-29T12:00:05.000Z',
      },
    });
    const providerResponse = await request(
      '/services/ride-1',
      makeEnv(providerDatabase),
      {},
      'PROVIDER',
    );
    expect(providerResponse.status).toBe(200);
    const providerRide = await providerResponse.json() as Record<string, any>;
    expect(providerRide.passengerLocation).toMatchObject({ lat: -5.52, lng: -47.46 });
    expect(providerRide.assignedDriver).toMatchObject({ lat: -5.50, lng: -47.44 });
    expect(providerRide).not.toHaveProperty('startPin');

    const outsiderDatabase = createDatabase({
      role: 'PROVIDER',
      service: { ...service, clientId: 'client-user', providerId: 'another-provider' },
      provider: { ...provider, userId: 'someone-else' },
      providerUserId: 'someone-else',
    });
    const outsiderResponse = await request(
      '/services/ride-1',
      makeEnv(outsiderDatabase),
      {},
      'PROVIDER',
    );
    expect(outsiderResponse.status).toBe(404);
  });

  it('allows only the assigned provider to decline a pending offer', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      offer: {
        id: 'offer-1', serviceRequestId: 'ride-1', providerId: 'provider-1',
        status: 'PENDING', clientId: 'client-1',
      },
    });
    const response = await request('/services/offers/offer-1/decline', makeEnv(database), {
      method: 'POST',
    });

    expect(response.status).toBe(200);
    expect(database.statements.some((sql) => sql.startsWith('UPDATE "ServiceOffer" SET "status"=?'))).toBe(true);
  });

  it('requeues a provider-cancelled ride to another matching provider', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-1', clientId: 'client-1', providerId: 'provider-1',
        status: 'ACCEPTED', category: 'moto', originLat: -5.51, originLng: -47.45,
        driverStartLat: -5.52, driverStartLng: -47.46, driverMovedAt: null,
        driverAcceptedAt: '2026-09-30T10:00:00.000Z', suggestedPrice: 20,
        finalAmount: 20, paymentMethod: 'CASH', paymentStatus: 'PENDING',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
      dispatchProviders: [{ id: 'provider-2', userId: 'next-driver', vehicleType: 'moto' }],
    });

    const response = await request('/services/ride-1/status', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ status: 'CANCELLED', reason: 'Problema mecânico' }),
    }, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ id: 'ride-1', status: 'OFFERED', providerId: null });
    expect(database.statements.some((sql) =>
      sql.includes('UPDATE "ServiceRequest"') && sql.includes('"providerId" = NULL'),
    )).toBe(true);
    expect(database.statements.some((sql) => sql.includes('LOWER(COALESCE(p."vehicleType"'))).toBe(true);
    expect(database.statements.some((sql) => sql.includes('previous."serviceRequestId"=?'))).toBe(true);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "ServiceOffer"'))).toBe(true);
  });

  it('allows a provider to cancel before five minutes without charging the passenger', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-1', clientId: 'client-1', providerId: 'provider-1',
        status: 'ARRIVED', category: 'moto', originLat: -5.51, originLng: -47.45,
        driverStartLat: -5.51, driverStartLng: -47.45,
        waitingStartedAt: new Date().toISOString(), suggestedPrice: 20,
        finalAmount: 20, paymentMethod: 'CASH', paymentStatus: 'PENDING',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
    });

    const response = await request('/services/ride-1/status', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ status: 'CANCELLED', reason: 'Passageiro ausente' }),
    }, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ id: 'ride-1', providerId: null });
    expect(database.statements.some((sql) => sql.includes('"providerId" = NULL'))).toBe(true);
    expect(database.statements.some((sql) => sql.includes('pendingCancellationFee'))).toBe(false);
  });

  it('allows a provider to cancel after five minutes without charging the passenger', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-1', clientId: 'client-1', providerId: 'provider-1',
        status: 'ARRIVED', category: 'moto', originLat: -5.51, originLng: -47.45,
        driverStartLat: -5.51, driverStartLng: -47.45,
        waitingStartedAt: new Date(Date.now() - 6 * 60_000).toISOString(),
        suggestedPrice: 20, finalAmount: 20, paymentMethod: 'CASH', paymentStatus: 'PENDING',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
      dispatchProviders: [{ id: 'provider-2', userId: 'next-driver', vehicleType: 'moto' }],
    });

    const response = await request('/services/ride-1/status', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ status: 'CANCELLED', reason: 'Passageiro ausente' }),
    }, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ id: 'ride-1', status: 'OFFERED', providerId: null });
    expect(database.statements.some((sql) => sql.includes('pendingCancellationFee'))).toBe(false);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "ServiceOffer"'))).toBe(true);
  });

  it('returns disabled blocks to admins only', async () => {
    const options = {
      layout: { id: 'layout-1', key: 'client_home', title: 'Home', version: 2, updatedAt: '2026-09-27' },
      homeBlocks: [
        { id: 'active', type: 'banner', order: 10, enabled: 1, title: 'Ativo', props: '{}', visibleWhen: '{}' },
        { id: 'disabled', type: 'banner', order: 20, enabled: 0, title: 'Desativado', props: '{}', visibleWhen: '{}' },
      ],
    };
    const adminDatabase = createDatabase({ ...options, role: 'ADMIN' });
    const adminResponse = await request(
      '/layout/home?audience=CLIENT&includeDisabled=true',
      makeEnv(adminDatabase),
      {},
      'ADMIN',
    );
    const adminLayout = await adminResponse.json() as { blocks: Array<{ id: string; enabled: boolean }> };
    expect(adminLayout.blocks.map((block) => block.id)).toEqual(['active', 'disabled']);
    expect(adminLayout.blocks[1].enabled).toBe(false);

    const clientDatabase = createDatabase({ ...options, role: 'CLIENT' });
    const clientResponse = await request(
      '/layout/home?audience=CLIENT&includeDisabled=true',
      makeEnv(clientDatabase),
    );
    const clientLayout = await clientResponse.json() as { blocks: Array<{ id: string }> };
    expect(clientLayout.blocks.map((block) => block.id)).toEqual(['active']);
  });

  it('selects the home layout by key instead of a newer screen layout for the same audience', async () => {
    const database = createDatabase({
      layout: {
        id: 'screen-notifications', key: 'client_notifications', title: 'Notificações',
        version: 1, updatedAt: '2026-09-27T19:36:17.000Z',
      },
      homeLayouts: [
        {
          id: 'layout-client-home', key: 'client_home', title: 'Home do passageiro',
          version: 1, updatedAt: '2026-09-27T18:00:00.000Z',
        },
      ],
      homeBlocks: [
        { id: 'destination', type: 'destination', order: 10, enabled: 1, title: 'Para onde vamos?', props: '{}', visibleWhen: '{}' },
        { id: 'route', type: 'route_summary', order: 20, enabled: 1, title: 'Resumo da rota', props: '{}', visibleWhen: '{}' },
      ],
    });
    const response = await request('/layout/home?audience=CLIENT', makeEnv(database));
    const layout = await response.json() as { key: string; blocks: Array<{ type: string }> };

    expect(response.status).toBe(200);
    expect(layout.key).toBe('client_home');
    expect(layout.blocks.map((block) => block.type)).toEqual(['destination', 'route_summary']);
  });

  it('allows admins to publish a generic screen layout', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request('/layout/screen', makeEnv(database), {
      method: 'PUT',
      body: JSON.stringify({
        key: 'provider_profile',
        title: 'Perfil do motorista',
        blocks: [{
          type: 'screen_title', order: 10, title: 'Perfil e veículo', enabled: true,
          props: {}, visibleWhen: {},
        }],
      }),
    }, 'ADMIN');

    expect(response.status).toBe(200);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(true);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeBlock"'))).toBe(true);
  });

  it('rejects generic screen writes from non-admin users', async () => {
    const database = createDatabase({ role: 'CLIENT' });
    const response = await request('/layout/screen', makeEnv(database), {
      method: 'PUT',
      body: JSON.stringify({ key: 'provider_profile', title: 'Perfil', blocks: [] }),
    });

    expect(response.status).toBe(403);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
  });

  it('rejects provider-only blocks in the passenger home layout', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request('/layout/home', makeEnv(database), {
      method: 'PUT',
      body: JSON.stringify({
        key: 'client_home',
        title: 'Home do passageiro',
        audience: 'CLIENT',
        blocks: [{ type: 'offer_modal', order: 10, props: {}, visibleWhen: {} }],
      }),
    }, 'ADMIN');

    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
  });

  it('rejects unregistered screen keys and preserves secure native content', async () => {
    const unknownDatabase = createDatabase({ role: 'ADMIN' });
    const unknown = await request('/layout/screen', makeEnv(unknownDatabase), {
      method: 'PUT',
      body: JSON.stringify({ key: 'not_a_screen', title: 'Unknown', blocks: [
        { type: 'screen_title', order: 10, props: {} },
      ] }),
    }, 'ADMIN');
    expect(unknown.status).toBe(400);

    const secureDatabase = createDatabase({ role: 'ADMIN' });
    const secure = await request('/layout/screen', makeEnv(secureDatabase), {
      method: 'PUT',
      body: JSON.stringify({ key: 'client_card_registration', title: 'Cartão', blocks: [
        { type: 'screen_title', order: 10, props: {} },
      ] }),
    }, 'ADMIN');
    expect(secure.status).toBe(400);
    expect(secureDatabase.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
  });

  it('allows anonymous layout reads only for login and registration', async () => {
    const env = makeEnv();
    const publicResponse = await worker.fetch(
      new Request('https://worker.test/api/v1/layout/screen?key=login'),
      env,
    );
    const privateResponse = await worker.fetch(
      new Request('https://worker.test/api/v1/layout/screen?key=client_profile'),
      env,
    );

    expect(publicResponse.status).toBe(200);
    expect((await publicResponse.json() as { blocks: unknown[] }).blocks).toHaveLength(2);
    expect(privateResponse.status).toBe(401);
  });

  it('serves published public-screen layouts anonymously and exposes disabled blocks only to admins', async () => {
    const database = createDatabase({
      role: 'ADMIN',
      layout: {
        id: 'layout-login', key: 'login', title: 'Login personalizado', version: 4,
        updatedAt: '2026-09-27T00:00:00.000Z',
      },
      homeBlocks: [
        { id: 'active', type: 'screen_title', order: 10, enabled: 1, title: 'Entrar', props: '{}', visibleWhen: '{}' },
        { id: 'disabled', type: 'banner', order: 20, enabled: 0, title: 'Aviso oculto', props: '{}', visibleWhen: '{}' },
      ],
    });
    const env = makeEnv(database);
    const clientEnv = makeEnv(createDatabase({
      role: 'CLIENT',
      layout: {
        id: 'layout-login', key: 'login', title: 'Login personalizado', version: 4,
        updatedAt: '2026-09-27T00:00:00.000Z',
      },
      homeBlocks: [
        { id: 'active', type: 'screen_title', order: 10, enabled: 1, title: 'Entrar', props: '{}', visibleWhen: '{}' },
        { id: 'disabled', type: 'banner', order: 20, enabled: 0, title: 'Aviso oculto', props: '{}', visibleWhen: '{}' },
      ],
    }));
    const anonymous = await worker.fetch(
      new Request('https://worker.test/api/v1/layout/screen?key=login'),
      env,
    );
    const admin = await request('/layout/screen?key=login&includeDisabled=true', env, {}, 'ADMIN');
    const client = await request('/layout/screen?key=login&includeDisabled=true', clientEnv, {}, 'CLIENT');

    expect(anonymous.status).toBe(200);
    expect(await anonymous.json()).toMatchObject({
      key: 'login', title: 'Login personalizado', version: 4, source: 'db',
      blocks: [{ id: 'active', title: 'Entrar' }],
    });
    expect((await admin.json() as { blocks: Array<{ id: string; enabled: boolean }> }).blocks)
      .toEqual(expect.arrayContaining([
        expect.objectContaining({ id: 'active', enabled: true }),
        expect.objectContaining({ id: 'disabled', enabled: false }),
      ]));
    expect((await client.json() as { blocks: Array<{ id: string }> }).blocks.map(({ id }) => id))
      .toEqual(['active']);
  });
});
import { isD1QuotaError } from './worker';

describe('isD1QuotaError', () => {
  it('reconhece o limite diario de row reads do D1 free tier', () => {
    expect(isD1QuotaError("Cloudflare recusou a query: HTTP 400 [7500] Your account has exceeded D1's free tier daily row read limit.")).toBe(true);
  });
  it('reconhece rate limit e cota', () => {
    expect(isD1QuotaError('HTTP 429 Too Many Requests')).toBe(true);
  });
  it('nao confunde erro de logica com cota', () => {
    expect(isD1QuotaError('JWT_SECRET não configurado')).toBe(false);
    expect(isD1QuotaError('UNIQUE constraint failed: User.email')).toBe(false);
    expect(isD1QuotaError('')).toBe(false);
  });
});
