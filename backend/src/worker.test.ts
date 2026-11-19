import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { webcrypto } from 'node:crypto';
vi.mock('./rideRoom', () => ({ RideRoom: class {} }));
import worker, { type Env } from './worker';

const jwtSecret = 'worker-test-secret';
const places = [
  {
    id: 'near',
    name: 'Lugar próximo',
    address: 'Centro',
    neighborhood: 'Centro',
    city: 'Imperatriz',
    state: 'MA',
    postcode: null,
    lat: -5.53,
    lng: -47.47,
    category: 'restaurant',
    phone: null,
    website: null,
    openingHours: null,
    openNow: null,
    storeImageUrl: 'https://images.example.test/place-near.jpg',
    source: 'test',
  },
  {
    id: 'far',
    name: 'Lugar distante',
    address: 'Outro bairro',
    neighborhood: null,
    city: 'Imperatriz',
    state: 'MA',
    postcode: null,
    lat: -5.6,
    lng: -47.47,
    category: 'restaurant',
    phone: null,
    website: null,
    openingHours: null,
    openNow: null,
    source: 'test',
  },
];

function createDatabase(
  options: {
    role?: string;
    client?: { email: string | null; name?: string };
    mercadoPagoCustomer?: Record<string, unknown> | null;
    paymentTransaction?: Record<string, unknown> | null;
    mercadoPagoCard?: Record<string, unknown> | null;
    pagarmeCustomer?: Record<string, unknown> | null;
    pagarmeRecipient?: Record<string, unknown> | null;
    verification?: Record<string, unknown> | null;
    service?: Record<string, unknown> | null;
    provider?: Record<string, unknown> | null;
    providerUserId?: string;
    deliveryCourierProfile?: Record<string, unknown> | null;
    deliveryAssignment?: Record<string, unknown> | null;
    deliveryDriverEarnings?: Record<string, unknown> | null;
    deliveryInvitations?: Array<Record<string, unknown>>;
    providerLocation?: Record<string, unknown> | null;
    providerServices?: Array<Record<string, unknown>>;
    trustedContacts?: Array<Record<string, unknown>>;
    history?: Array<Record<string, unknown>>;
    earningOffers?: Array<Record<string, unknown>>;
    rideLocations?: Array<Record<string, unknown>>;
    passengerLocation?: Record<string, unknown> | null;
    driverLocation?: Record<string, unknown> | null;
    offer?: Record<string, unknown> | null;
    activeRequests?: Array<Record<string, unknown>>;
    activeStoreOrder?: Record<string, unknown> | null;
    dispatchProviders?: Array<Record<string, unknown>>;
    trackedRide?: Record<string, unknown> | null;
    rideStops?: Array<Record<string, unknown>>;
    layout?: Record<string, unknown> | null;
    homeLayouts?: Array<Record<string, unknown>>;
    homeBlocks?: Array<Record<string, unknown>>;
    appearance?: { config: string; version: number; updatedAt?: string };
    pushRecipients?: Array<{ id: string; role: string }>;
    oauthState?: Record<string, unknown> | null;
    placeProfile?: Record<string, unknown> | null;
    publicStore?: Record<string, unknown> | null;
    lastVisitedRoute?: { route: string; updatedAt: string } | null;
    lastVisitedRouteUserId?: string;
  } = {},
) {
  const statements: string[] = [];
  const runs: Array<{ sql: string; values: unknown[] }> = [];
  const rideShareBindings: unknown[][] = [];
  const role = options.role ?? 'CLIENT';
  let mercadoPagoCustomerState = options.mercadoPagoCustomer
    ? { ...options.mercadoPagoCustomer }
    : null;
  let serviceState = options.service ? { ...options.service } : null;
  let paymentTransactionState = options.paymentTransaction ? { ...options.paymentTransaction } : null;
  let pagarmeCustomerState = options.pagarmeCustomer ? { ...options.pagarmeCustomer } : null;
  let pagarmeRecipientState = options.pagarmeRecipient ? { ...options.pagarmeRecipient } : null;
  let appearanceState = options.appearance ? { ...options.appearance } : null;
  let registeredUser: Record<string, unknown> | null = null;
  const sessions = new Map<
    string,
    {
      userId: string;
      deviceId: string;
      expiresAt: string;
      revokedAt: string | null;
    }
  >();
  let sessionVersion = 0;
  const database = {
    prepare(sql: string) {
      statements.push(sql);
      const statement = {
        boundValues: [] as unknown[],
        bind(...values: unknown[]) {
          statement.boundValues = values;
          return statement;
        },
        async first() {
          if (sql.includes('SELECT 1 FROM "Store" WHERE "logoImage"=?')) {
            return options.publicStore?.logoImage === statement.boundValues[0]
              ? { id: options.publicStore.id ?? 'store-1' }
              : null;
          }
          if (sql.includes('SELECT "id" FROM "StoreOrder"') && sql.includes('"status" NOT IN')) {
            const order = options.activeStoreOrder;
            return order &&
                !['COMPLETED', 'CANCELLED'].includes(String(order.status))
              ? order
              : null;
          }
          if (sql.includes('FROM "ImportedPlace" p')) return options.placeProfile ?? null;
          if (sql.includes('FROM "Store" s') && sql.includes('JOIN "ImportedPlace" p')) {
            return options.publicStore ?? null;
          }
          if (sql.includes('WHERE (? IS NOT NULL AND lower("email")=?)')) return null;
          if (sql.includes('SELECT "name","email","phone" FROM "User" WHERE "id"=?')) {
            if (registeredUser) {
              return {
                name: registeredUser.name,
                email: registeredUser.email,
                phone: registeredUser.phone,
              };
            }
            if (role === 'DELIVERY_DRIVER') {
              return {
                name: options.deliveryCourierProfile?.name ?? 'Entregador',
                email: options.deliveryCourierProfile?.email ?? 'courier@example.test',
                phone: options.deliveryCourierProfile?.phone ?? '+5599999999997',
              };
            }
          }
          if (sql.includes('SELECT "id","email","phone","name","avatarUrl","role","active","createdAt"')) {
            if (!registeredUser) return null;
            return {
              id: registeredUser.id,
              email: registeredUser.email,
              phone: registeredUser.phone,
              name: registeredUser.name,
              avatarUrl: registeredUser.avatarUrl,
              role: registeredUser.role,
              active: registeredUser.active,
              createdAt: registeredUser.createdAt,
              pushNotificationsEnabled: registeredUser.pushNotificationsEnabled,
            };
          }
          if (sql.includes('SELECT "id","name","email","phone","avatarUrl","role","active","createdAt"')) {
            if (!registeredUser) return null;
            return {
              id: registeredUser.id,
              name: registeredUser.name,
              email: registeredUser.email,
              phone: registeredUser.phone,
              avatarUrl: registeredUser.avatarUrl,
              role: registeredUser.role,
              active: registeredUser.active,
              createdAt: registeredUser.createdAt,
              pushNotificationsEnabled: registeredUser.pushNotificationsEnabled,
            };
          }
          if (sql.includes('SELECT "id" FROM "UserSession"')) {
            const session = sessions.get(String(statement.boundValues[0]));
            return session &&
              session.userId === statement.boundValues[1] &&
              session.revokedAt == null &&
              session.expiresAt > String(statement.boundValues[2])
              ? { id: statement.boundValues[0] }
              : null;
          }
          if (sql.includes('SELECT * FROM "User" WHERE lower("email")=? OR "phone"=?')) {
            const identifier = statement.boundValues[0];
            return registeredUser?.email === identifier || registeredUser?.phone === identifier
              ? { ...registeredUser, sessionVersion }
              : null;
          }
          if (sql.includes('SELECT "passwordHash" FROM "User"')) {
            return registeredUser ? { passwordHash: registeredUser.passwordHash } : null;
          }
          if (sql.includes('SELECT "role","active","sessionVersion" FROM "User"')) {
            return { role, active: 1, sessionVersion };
          }
          if (sql.includes('SELECT "role","active" FROM "User"')) return { role, active: 1 };
          if (
            sql.includes('FROM "User" u') &&
            sql.includes('JOIN "StoreDeliveryCourier" c')
          ) {
            return options.deliveryCourierProfile ?? null;
          }
          if (
            sql.includes('SELECT a."id",a."orderId",a."storeId",a."status",o."userId"') &&
            sql.includes('FROM "StoreDeliveryAssignment" a JOIN "StoreOrder" o')
          ) {
            return options.deliveryAssignment ?? null;
          }
          if (
            sql.includes('AS "confirmedCents"') &&
            sql.includes('FROM "StoreDeliveryAssignment" a')
          ) {
            return options.deliveryDriverEarnings ?? {
              confirmedCents: 0,
              confirmedDeliveries: 0,
            };
          }
          if (sql.includes('SELECT "fcmToken","pushNotificationsEnabled" FROM "User"')) {
            return { fcmToken: 'test-fcm-token', pushNotificationsEnabled: 1 };
          }
          if (sql.includes('SELECT "id" FROM "Notification" WHERE "dedupeKey"=?')) {
            return { id: statement.boundValues[0] };
          }
          if (sql.includes('SELECT "email"')) return options.client ?? null;
          if (sql.includes('FROM "PaymentTransaction"')) {
            if (
              sql.includes('"serviceRequestId"=?') &&
              paymentTransactionState?.serviceRequestId != null &&
              paymentTransactionState?.serviceRequestId !== statement.boundValues[0]
            ) {
              return null;
            }
            return paymentTransactionState;
          }
          if (sql.includes('FROM "MercadoPagoCustomer" c') && sql.includes('JOIN "MercadoPagoSavedCard"')) {
            return options.mercadoPagoCard ?? null;
          }
          if (sql.includes('SELECT "userId","externalCustomerId" FROM "MercadoPagoCustomer" WHERE "userId"=?')) {
            return mercadoPagoCustomerState;
          }
          if (sql.includes('SELECT "id" FROM "MercadoPagoCustomer" WHERE "userId"=?')) {
            return mercadoPagoCustomerState
              ? { id: mercadoPagoCustomerState.id }
              : null;
          }
          if (sql.includes('FROM "PagarmeCustomer"')) return pagarmeCustomerState;
          if (sql.includes('FROM "PagarmeRecipient"')) return pagarmeRecipientState;
          if (sql.includes('FROM "RideShareAccess"')) return options.trackedRide ?? null;
          if (sql.includes('FROM "MercadoPagoOAuthState"')) return options.oauthState ?? null;
          if (sql.includes('FROM "AppAppearance"')) {
            return appearanceState
              ? {
                  ...appearanceState,
                  updatedAt: appearanceState.updatedAt ?? '2026-10-28T00:00:00.000Z',
                }
              : null;
          }
          if (sql.includes('FROM "UserLastVisitedRoute"')) {
            return options.lastVisitedRouteUserId === statement.boundValues[0]
              ? options.lastVisitedRoute ?? null
              : null;
          }
          if (sql.includes('SELECT "pendingCancellationFee","pendingCardFareBalance" FROM "User"')) {
            return { pendingCancellationFee: 0, pendingCardFareBalance: 0 };
          }
          if (sql.includes('FROM "HomeLayout"')) {
            if (sql.includes('"key"=?')) {
              return options.homeLayouts?.find((layout) => layout.key === statement.boundValues[0]) ?? options.layout ?? null;
            }
            return options.layout ?? null;
          }
          if (sql.includes('FROM "VerificationCase"')) return options.verification ?? null;
          if (sql.includes('FROM "ServiceOffer" so JOIN "ServiceRequest"')) return options.offer ?? null;
          if (sql.includes('FROM "ServiceOffer" WHERE "id"=?')) return options.offer ?? null;
          if (sql.includes('FROM "Provider" p') && sql.includes('JOIN "User" u')) {
            return options.provider ?? null;
          }
          if (sql.includes('FROM "Provider" WHERE "userId"=?') && sql.includes('"mercadoPagoPointAccountId"')) {
            return options.provider ?? null;
          }
          if (sql.includes('FROM "Provider" WHERE "id"=?') && sql.includes('"mercadoPagoPointDeviceId"')) {
            return options.provider ?? null;
          }
          if (sql.includes('FROM "ProviderLocation"')) return options.providerLocation ?? null;
          if (sql.startsWith('SELECT * FROM "Provider" WHERE "userId"=?')) {
            return options.provider ?? null;
          }
          if (sql.includes('FROM "RideLocation"')) {
            return statement.boundValues[2] === 'CLIENT' ? (options.passengerLocation ?? null) : (options.driverLocation ?? null);
          }
          if (sql.includes('WHERE "id" = ? AND ("clientId" = ? OR "providerId" IN')) {
            const row = serviceState ? { ...serviceState } : null;
            if (!row) return null;
            const isClient = role === 'CLIENT' && row.clientId === statement.boundValues[1];
            const isAssignedProvider =
              role === 'PROVIDER' &&
              row.providerId != null &&
              row.providerId === options.provider?.id &&
              (options.providerUserId ?? options.provider?.userId) === statement.boundValues[2];
            return isClient || isAssignedProvider ? row : null;
          }
          if (sql.includes('FROM "Provider" WHERE "userId"')) {
            return options.provider ? { id: options.provider.id } : { id: 'provider-1' };
          }
          if (sql.includes('FROM "ServiceRequest" s JOIN "User"') || sql.includes('FROM "ServiceRequest" sr JOIN "User"')) {
            return serviceState ? { ...serviceState, clientEmail: options.client?.email ?? null } : null;
          }
          if (sql.includes('FROM "ServiceRequest"')) return serviceState ? { ...serviceState } : null;
          return null;
        },
        async all() {
          if (
            sql.includes('FROM "StoreDeliveryInvitation" i') &&
            sql.includes('JOIN "ImportedPlace" p')
          ) {
            return { results: options.deliveryInvitations ?? [] };
          }
          if (sql.includes('FROM "User"') && sql.includes('"fcmToken" IS NOT NULL')) {
            return { results: options.pushRecipients ?? [] };
          }
          if (sql.includes('FROM "ImportedPlace"')) return { results: places };
          if (sql.includes('SELECT "id","providerId","title"') && sql.includes('FROM "ProviderService"')) {
            return { results: options.providerServices ?? [] };
          }
          if (sql.includes('FROM "ServiceOffer" so') && sql.includes('JOIN "ServiceRequest" sr')) {
            if (sql.includes('clientCompletedTrips')) {
              return { results: options.activeRequests ?? [] };
            }
            return { results: options.earningOffers ?? [] };
          }
          if (sql.includes('FROM "RideLocation" rl')) {
            return { results: options.rideLocations ?? [] };
          }
          if (sql.includes('FROM "ServiceRequest" sr') && sql.includes('_acceptedOfferPrice')) {
            return { results: options.history ?? [] };
          }
          if (sql.includes('FROM "HomeBlock"')) {
            const blocks = options.homeBlocks ?? [];
            return {
              results: sql.includes('"enabled"=1') ? blocks.filter((block) => block.enabled === 1) : blocks,
            };
          }
          if (sql.includes('FROM "VerificationAsset"')) return { results: [] };
          if (sql.includes('FROM "TrustedContact"')) return { results: options.trustedContacts ?? [] };
          if (sql.includes('FROM "RideStop"')) return { results: options.rideStops ?? [] };
          if (sql.includes('SELECT p."id",p."userId"') && sql.includes('FROM "Provider" p')) {
            return {
              results: (options.dispatchProviders ?? []).map((provider) => ({
                name: 'Motorista de teste',
                lat: -5.51,
                lng: -47.45,
                serviceAreaRadiusKm: 20,
                updatedAt: new Date().toISOString(),
                ...provider,
              })),
            };
          }
          if (sql.includes('FROM "ServiceOffer"')) return { results: [{ providerId: 'provider-1' }] };
          if (sql.includes('FROM "Provider" p'))
            return {
              results: [
                {
                  id: 'provider-1',
                  name: 'Motorista',
                  avatarUrl: null,
                  vehicleType: 'carro',
                  vehicleModel: 'Modelo',
                  vehicleColor: 'Azul',
                  vehiclePlate: 'ABC-1234',
                  lat: -5.53,
                  lng: -47.47,
                },
              ],
            };
          return { results: [] };
        },
        async run() {
          runs.push({ sql, values: [...statement.boundValues] });
          if (sql.includes('INSERT INTO "RideShareAccess"')) {
            rideShareBindings.push([...statement.boundValues]);
          }
          if (sql.includes('UPDATE "AppAppearance"')) {
            appearanceState = {
              config: String(statement.boundValues[0]),
              updatedAt: String(statement.boundValues[1]),
              version: (appearanceState?.version ?? 0) + 1,
            };
          }
          if (sql.includes('INSERT INTO "UserLastVisitedRoute"')) {
            options.lastVisitedRouteUserId = String(statement.boundValues[0]);
            options.lastVisitedRoute = {
              route: String(statement.boundValues[1]),
              updatedAt: String(statement.boundValues[2]),
            };
          }
          if (sql.includes('INSERT OR IGNORE INTO "StoreDeliveryCourier"')) {
            options.deliveryCourierProfile ??= {
              name: 'Entregador',
              email: 'courier@example.test',
              phone: '+5599999999997',
              available: 0,
              vehicleType: null,
              vehicleBrand: null,
              vehicleModel: null,
              vehicleColor: null,
              vehicleYear: null,
              vehiclePlate: null,
              vehicleVerificationStatus: 'PENDING',
              identityVerificationStatus: null,
            };
          }
          if (sql.startsWith('INSERT OR IGNORE INTO "PagarmeCustomer"') && !pagarmeCustomerState) {
            pagarmeCustomerState = {
              externalCustomerId: statement.boundValues[1],
              externalCardId: null,
            };
          }
          if (
            sql.startsWith('INSERT OR IGNORE INTO "MercadoPagoCustomer"') &&
            !mercadoPagoCustomerState
          ) {
            mercadoPagoCustomerState = {
              id: statement.boundValues[0],
              userId: statement.boundValues[1],
              externalCustomerId: statement.boundValues[2],
            };
          }
          if (sql.startsWith('UPDATE "PagarmeCustomer" SET "externalCardId"=?') && pagarmeCustomerState) {
            pagarmeCustomerState.externalCardId = statement.boundValues[0];
            pagarmeCustomerState.cardBrand = statement.boundValues[1];
            pagarmeCustomerState.cardLastFour = statement.boundValues[2];
          }
          if (sql.startsWith('UPDATE "PagarmeCustomer" SET "externalCardId"=NULL') && pagarmeCustomerState) {
            pagarmeCustomerState.externalCardId = null;
            pagarmeCustomerState.cardBrand = null;
            pagarmeCustomerState.cardLastFour = null;
          }
          if (sql.startsWith('INSERT INTO "PagarmeRecipient"')) {
            pagarmeRecipientState = {
              externalRecipientId: statement.boundValues[1],
              status: statement.boundValues[2],
            };
          }
          if (sql.startsWith('UPDATE "PagarmeRecipient" SET "status"=?') && pagarmeRecipientState) {
            pagarmeRecipientState.status = statement.boundValues[0];
          }
          if (sql.startsWith('INSERT INTO "User" ("id","email","phone","name","passwordHash","role","active","createdAt","updatedAt")')) {
            const values = statement.boundValues;
            registeredUser = {
              id: values[0],
              email: values[1],
              phone: values[2],
              name: values[3],
              passwordHash: values[4],
              role: values[5],
              active: values[6],
              createdAt: values[7],
              avatarUrl: null,
              pushNotificationsEnabled: 1,
            };
          }
          if (sql.includes('INSERT INTO "UserSession"')) {
            const values = statement.boundValues;
            sessions.set(String(values[0]), {
              userId: String(values[1]),
              deviceId: String(values[2]),
              expiresAt: String(values[5]),
              revokedAt: null,
            });
          }
          if (sql.includes('UPDATE "UserSession" SET "revokedAt"=?')) {
            const values = statement.boundValues;
            for (const [id, session] of sessions) {
              const matchesUser = sql.includes('WHERE "userId"=?') && session.userId === values[1];
              const matchesDevice = sql.includes('"deviceId"=?') && session.deviceId === values[2];
              const matchesId = sql.includes('WHERE "id"=?') && id === values[1] && session.userId === values[2];
              if ((matchesUser && (!sql.includes('"deviceId"=?') || matchesDevice)) || matchesId) {
                session.revokedAt = String(values[0]);
              }
            }
          }
          if (sql.startsWith('UPDATE "User" SET "avatarUrl"=') && registeredUser) {
            registeredUser.avatarUrl = statement.boundValues[0];
          }
          if (sql.includes('"sessionVersion"="sessionVersion"+1')) {
            sessionVersion += 1;
          }
          if (sql.includes('SET "passwordHash"=') && registeredUser) {
            registeredUser.passwordHash = statement.boundValues[0];
          }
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
              idempotencyKey: values[21],
              preferredProviderId: values[22],
              expiresAt: values[23],
              pointTender: values[24],
            });
          }
          if (sql.startsWith('INSERT INTO "PaymentTransaction"')) {
            const values = statement.boundValues;
            paymentTransactionState = {
              id: values[0],
              serviceRequestId: values[1],
              method: values[2],
              status: values[3],
              amount: values[4],
              idempotencyKey: values[5],
              providerPayload: values[6],
              createdAt: values[7],
              updatedAt: values[8],
              externalId: null,
            };
          }
          if (sql.startsWith('UPDATE "PaymentTransaction"')) {
            const values = statement.boundValues;
            if (sql.includes('SET "externalId"=?')) {
              Object.assign(paymentTransactionState ?? {}, {
                externalId: values[0],
                status: values[1],
                providerPayload: values[2],
              });
            } else if (sql.includes('SET "status"=?')) {
              Object.assign(paymentTransactionState ?? {}, {
                status: values[0],
                providerPayload: values[1],
              });
            } else if (sql.includes('SET "providerPayload"=?')) {
              Object.assign(paymentTransactionState ?? {}, { providerPayload: values[0] });
            }
            if (sql.startsWith('DELETE FROM "MercadoPagoSavedCard"')) {
              options.mercadoPagoCard = null;
            }
            if (sql.startsWith('INSERT INTO "MercadoPagoSavedCard"')) {
              const values = statement.boundValues;
              options.mercadoPagoCard = {
                customerId: values[1],
                externalCardId: values[2],
                paymentMethodId: values[3],
                lastFourDigits: values[4],
                expirationMonth: values[5],
                expirationYear: values[6],
              };
            }
            if (sql.startsWith('UPDATE "ServiceRequest" SET "paymentStatus"=?,"paymentGateway"=?')) {
              const values = statement.boundValues;
              if (serviceState) {
                serviceState.paymentStatus = values[0];
                serviceState.paymentGateway = values[1];
                serviceState.paymentExternalId = values[2];
                serviceState.paidAt = values[3];
              }
            }
          }
          if (serviceState && sql.includes('UPDATE "ServiceRequest" SET "status"=?,"paymentStatus"=?')) {
            serviceState.status = statement.boundValues[0];
            serviceState.paymentStatus = statement.boundValues[1];
            serviceState.paymentExternalId = statement.boundValues[2];
          }
          if (serviceState && sql.includes('UPDATE "ServiceRequest" SET "status"=\'OFFERED\'')) {
            serviceState.status = 'OFFERED';
          }
          if (serviceState && sql.includes('UPDATE "ServiceRequest" SET "status"')) {
            if (!sql.includes('SET "status"=\'OFFERED\'')) {
            serviceState.status = statement.boundValues[0];
            }
            if (sql.includes('"providerId" = NULL')) serviceState.providerId = null;
          }
          if (serviceState && sql.includes('UPDATE "ServiceRequest" SET "paymentStatus" = ?')) {
            serviceState.paymentStatus = statement.boundValues[0];
            serviceState.paidAt = statement.boundValues[1];
          }
          return { success: true, meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(batchStatements: Array<{ run: () => Promise<unknown> }>) {
      return Promise.all(batchStatements.map((statement) => statement.run()));
    },
  };
  return {
    DB: database as unknown as D1Database,
    statements,
    runs,
    rideShareBindings,
  };
}

function encode(value: string): string {
  return Buffer.from(value).toString('base64url');
}

async function bearerToken(role = 'CLIENT'): Promise<string> {
  const header = encode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = encode(
    JSON.stringify({
      sub: 'test-user',
      role,
      exp: Math.floor(Date.now() / 1000) + 60,
    }),
  );
  const key = await webcrypto.subtle.importKey('raw', new TextEncoder().encode(jwtSecret), { name: 'HMAC', hash: 'SHA-256' }, false, [
    'sign',
  ]);
  const signature = await webcrypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${header}.${payload}`));
  return `${header}.${payload}.${Buffer.from(signature).toString('base64url')}`;
}

async function encryptPointSecretForTest(value: unknown, keyHex: string): Promise<string> {
  const key = await webcrypto.subtle.importKey('raw', Buffer.from(keyHex, 'hex'), { name: 'AES-GCM' }, false, ['encrypt']);
  const iv = webcrypto.getRandomValues(new Uint8Array(12));
  const encrypted = new Uint8Array(
    await webcrypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(JSON.stringify(value))),
  );
  const ciphertext = encrypted.slice(0, -16);
  const tag = encrypted.slice(-16);
  return [
    'mpv1',
    Buffer.from(iv).toString('base64url'),
    Buffer.from(tag).toString('base64url'),
    Buffer.from(ciphertext).toString('base64url'),
  ].join('.');
}

async function encryptPointCredentials(
  credentials: { accessToken: string; refreshToken: string; expiresAt: string },
  keyHex: string,
): Promise<string> {
  return encryptPointSecretForTest(credentials, keyHex);
}

function makeEnv(database = createDatabase(), roleAi?: Ai): Env {
  return {
    ...database,
    ASSETS_BUCKET: {
      head: vi.fn(async () => null),
      put: vi.fn(),
      delete: vi.fn(),
    } as unknown as R2Bucket,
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

  it('stores the last visited page per authenticated account', async () => {
    const database = createDatabase();
    const env = makeEnv(database);
    const saved = await request('/users/me/last-route', env, {
      method: 'PUT',
      body: JSON.stringify({ route: '/client/explore' }),
    });

    expect(saved.status).toBe(200);
    expect(await saved.json()).toMatchObject({
      route: '/client/explore',
      updatedAt: expect.any(String),
    });

    const restored = await request('/users/me/last-route', env);
    expect(restored.status).toBe(200);
    expect(await restored.json()).toMatchObject({ route: '/client/explore' });
    expect(database.statements.some((sql) => sql.includes('ON CONFLICT("userId")'))).toBe(true);
  });

  it('serves a store logo only while a store references its image URL', async () => {
    const imageId = '11111111-1111-4111-8111-111111111111';
    const logoImage = `https://worker.test/api/v1/store-images/${imageId}`;
    const database = createDatabase({ publicStore: { logoImage } });
    const env = makeEnv(database);
    const png = new Uint8Array([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    ]);
    env.ASSETS_BUCKET = {
      get: vi.fn(async () => ({
        body: new Blob([png]).stream(),
        httpMetadata: { contentType: 'image/png' },
      })),
    } as unknown as Env['ASSETS_BUCKET'];

    const response = await worker.fetch(
      new Request(`https://worker.test/api/v1/store-images/${imageId}`),
      env,
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('Content-Type')).toBe('image/png');
    expect(new Uint8Array(await response.arrayBuffer())).toEqual(png);

    const unreferencedResponse = await worker.fetch(
      new Request(`https://worker.test/api/v1/store-images/${imageId}`),
      makeEnv(createDatabase()),
    );
    expect(unreferencedResponse.status).toBe(404);
  });

  it.each([
    ['absolute external URL', 'https://evil.example/'],
    ['query parameters', '/client/home?rideAddress=private'],
    ['another role', '/provider/profile'],
    ['payment flow', '/client/card-payment/ride-1'],
    ['path traversal', '/client/../provider/profile'],
  ])('rejects unsafe last-route value (%s)', async (_label, route) => {
    const response = await request('/users/me/last-route', makeEnv(), {
      method: 'PUT',
      body: JSON.stringify({ route }),
    });

    expect(response.status).toBe(400);
  });

  it('does not expose another account’s saved page', async () => {
    const database = createDatabase({
      lastVisitedRouteUserId: 'other-user',
      lastVisitedRoute: {
        route: '/provider/profile',
        updatedAt: '2026-11-13T00:00:00.000Z',
      },
    });
    const response = await request(
      '/users/me/last-route',
      makeEnv(database),
      {},
      'CLIENT',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ route: null, updatedAt: null });
    expect(database.runs).toHaveLength(0);
  });

  it('accepts a route within the client route-distance limit', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(JSON.stringify({
        routes: [{
          distance: 14_000,
          duration: 1_000,
          geometry: { coordinates: [[0, 0], [0, 0.02]] },
        }],
      }), { status: 200 })),
    );

    const response = await request(
      '/geo/directions?originLat=0&originLng=0&destLat=0&destLng=0.02',
      makeEnv(),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      distanceM: 14_000,
      provider: 'osrm',
    });
  });

  it.each(['cycling', 'walking'])(
    'rejects unsupported directions profile %s',
    async (profile) => {
      const response = await request(
        `/geo/directions?originLat=0&originLng=0&destLat=0&destLng=0.02&profile=${profile}`,
        makeEnv(),
      );

      expect(response.status).toBe(400);
      await expect(response.json()).resolves.toMatchObject({
        error: 'Perfil de rota inválido',
      });
    },
  );

  it('allows ADMIN users to load the staging dashboard from D1', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request('/admin/dashboard', makeEnv(database), {}, 'ADMIN');

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      users: 0,
      providers: 0,
      services: 0,
      recent: [],
    });
    expect(database.statements.some((sql) => sql.includes('FROM "ServiceRequest"'))).toBe(true);
  });

  it('returns the saved place image with local autocomplete predictions', async () => {
    const database = createDatabase();
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('[]', { status: 200 })),
    );

    const response = await request(
      '/geo/places/autocomplete?input=Lugar',
      makeEnv(database),
    );
    const body = (await response.json()) as {
      predictions: Array<{ place_id: string; meta: Record<string, unknown> }>;
    };

    expect(response.status).toBe(200);
    expect(body.predictions.find(({ place_id }) => place_id === 'catalog:place:near')?.meta)
      .toMatchObject({
        storeImageUrl: 'https://images.example.test/place-near.jpg',
      });
    expect(
      database.statements.some((sql) => sql.includes('AS storeImageUrl') && sql.includes('LEFT JOIN "Store"')),
    ).toBe(true);
  });

  it('uses the Google Maps secret for ride address autocomplete and place details', async () => {
    const database = createDatabase();
    const env = makeEnv(database);
    env.GOOGLE_MAPS_API_KEY = 'test-google-maps-key';
    const googleFetch = vi.fn(async (input: unknown, _init?: RequestInit) => {
      const url = String(input);
      if (url.endsWith('/places:autocomplete')) {
        return new Response(JSON.stringify({
          suggestions: [{
            placePrediction: {
              placeId: 'google-place-id',
              text: { text: 'Rua das Flores, Imperatriz - MA' },
              structuredFormat: {
                mainText: { text: 'Rua das Flores' },
                secondaryText: { text: 'Imperatriz - MA' },
              },
              types: ['route'],
            },
          }],
        }), { status: 200 });
      }
      return new Response(JSON.stringify({
        formattedAddress: 'Rua das Flores, Imperatriz - MA',
        location: { latitude: -5.53, longitude: -47.47 },
      }), { status: 200 });
    });
    vi.stubGlobal('fetch', googleFetch);

    const response = await request(
      '/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address&lat=-5.53&lng=-47.47&sessionToken=ride-session',
      env,
    );
    const body = await response.json() as {
      provider: string;
      predictions: Array<{ place_id: string; meta: Record<string, unknown> }>;
    };

    expect(response.status).toBe(200);
    expect(body.provider).toBe('google');
    expect(body.predictions).toEqual([expect.objectContaining({
      place_id: 'google-place-id',
      meta: { kind: 'address', sessionToken: 'ride-session' },
    })]);
    const autocompleteCall = googleFetch.mock.calls.find(([url]) =>
      String(url).endsWith('/places:autocomplete'),
    );
    expect(autocompleteCall).toBeDefined();
    expect(new Headers(autocompleteCall![1]?.headers).get('X-Goog-Api-Key'))
      .toBe('test-google-maps-key');
    expect(JSON.parse(String(autocompleteCall![1]?.body)))
      .toMatchObject({ sessionToken: 'ride-session' });
    expect(database.statements.some((sql) => sql.includes('FROM "ImportedPlace"')))
      .toBe(false);

    const details = await request(
      '/geo/places/details?placeId=google-place-id&sessionToken=ride-session',
      env,
    );
    expect(details.status).toBe(200);
    const detailsCall = googleFetch.mock.calls.find(([url]) =>
      String(url).includes('/places/google-place-id?'),
    );
    expect(detailsCall).toBeDefined();
    expect(new URL(String(detailsCall![0])).searchParams.get('sessionToken'))
      .toBe('ride-session');
  });

  it('falls back to OpenStreetMap when Google address autocomplete fails', async () => {
    const env = makeEnv();
    env.GOOGLE_MAPS_API_KEY = 'test-google-maps-key';
    const googleFetch = vi.fn(async (input: unknown) => {
      if (String(input).startsWith('https://places.googleapis.com/')) {
        return new Response('{}', { status: 503 });
      }
      return new Response(JSON.stringify([{
        place_id: 17,
        display_name: 'Rua das Flores, Centro, Imperatriz',
        lat: '-5.53',
        lon: '-47.47',
        type: 'road',
      }]), { status: 200 });
    });
    vi.stubGlobal('fetch', googleFetch);
    vi.spyOn(console, 'warn').mockImplementation(() => {});

    const response = await request(
      '/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address',
      env,
    );
    const body = await response.json() as {
      provider: string;
      predictions: Array<{ place_id: string; meta: Record<string, unknown> }>;
    };

    expect(response.status).toBe(200);
    expect(body.provider).toBe('nominatim');
    expect(body.predictions).toEqual([expect.objectContaining({
      place_id: 'nominatim:17',
      meta: { lat: -5.53, lng: -47.47, kind: 'address' },
    })]);
  });

  it('uses OpenStreetMap for ride address autocomplete before the Google secret is configured', async () => {
    const env = makeEnv();
    const nominatimFetch = vi.fn(async () => new Response(JSON.stringify([{
      place_id: 17,
      display_name: 'Rua das Flores, Centro, Imperatriz',
      lat: '-5.53',
      lon: '-47.47',
      type: 'road',
    }]), { status: 200 }));
    vi.stubGlobal('fetch', nominatimFetch);

    const response = await request(
      '/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address',
      env,
    );
    const body = await response.json() as {
      provider: string;
      predictions: Array<{ meta: Record<string, unknown> }>;
    };

    expect(response.status).toBe(200);
    expect(body.provider).toBe('nominatim');
    expect(body.predictions[0]?.meta).toMatchObject({
      lat: -5.53,
      lng: -47.47,
      kind: 'address',
    });
    expect(nominatimFetch).toHaveBeenCalledTimes(1);
  });

  it('serves Street View photos with the Google Maps secret alias', async () => {
    const env = makeEnv();
    env.GOOGLE_MAPS_API_KEY = 'test-google-maps-key';
    const googleFetch = vi.fn(async (input: unknown) => {
      expect(new URL(String(input)).searchParams.get('key'))
        .toBe('test-google-maps-key');
      return new Response(new Uint8Array([0xff, 0xd8, 0xff]), { status: 200 });
    });
    vi.stubGlobal('fetch', googleFetch);

    const response = await request(
      '/geo/streetview/photo?lat=-5.53&lng=-47.47',
      env,
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('content-type')).toContain('image/jpeg');
    expect((await response.arrayBuffer()).byteLength).toBe(3);
  });

  it('rejects non-admin users from administrative Worker routes', async () => {
    const response = await request('/admin/dashboard', makeEnv(createDatabase({ role: 'CLIENT' })));

    expect(response.status).toBe(403);
    await expect(response.json()).resolves.toEqual({ error: 'Acesso negado' });
    });

  it('requires an admin to send general push notifications', async () => {
    const response = await request('/admin/push-notifications', makeEnv(createDatabase({ role: 'CLIENT' })), {
      method: 'POST',
      body: JSON.stringify({
        audience: 'ALL',
        title: 'Aviso importante',
        body: 'Mensagem de teste',
      }),
  });

    expect(response.status).toBe(403);
  });

  it('does not create an announcement when Firebase push credentials are missing', async () => {
    const database = createDatabase({
      role: 'ADMIN',
      pushRecipients: [{ id: 'recipient-1', role: 'CLIENT' }],
    });
    const response = await request(
      '/admin/push-notifications',
      makeEnv(database),
      {
      method: 'POST',
        body: JSON.stringify({
          audience: 'ALL',
          title: 'Aviso importante',
          body: 'Mensagem de teste',
        }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(503);
    await expect(response.json()).resolves.toMatchObject({
      code: 'FCM_NOT_CONFIGURED',
    });
    expect(database.runs.some(({ sql }) => sql.includes('INSERT INTO "Notification"'))).toBe(false);
  });

  it('sends a general push to opted-in users and reports delivery counts', async () => {
    const database = createDatabase({
      role: 'ADMIN',
      pushRecipients: [{ id: 'recipient-1', role: 'CLIENT' }],
    });
    const env = makeEnv(database);
    const keyPair = await webcrypto.subtle.generateKey(
      {
        name: 'RSASSA-PKCS1-v1_5',
        modulusLength: 2048,
        publicExponent: new Uint8Array([1, 0, 1]),
        hash: 'SHA-256',
        },
      true,
      ['sign', 'verify'],
    );
    const privateKey = Buffer.from(await webcrypto.subtle.exportKey('pkcs8', keyPair.privateKey)).toString('base64');
    env.FIREBASE_SERVICE_ACCOUNT_JSON = JSON.stringify({
      project_id: 'firebase-test',
      client_email: 'push-test@example.test',
      private_key: `-----BEGIN PRIVATE KEY-----${privateKey}-----END PRIVATE KEY-----`,
      });
    const fetchMock = vi.fn(async (url: string | URL | Request) => {
      if (String(url).startsWith('https://oauth2.googleapis.com/token')) {
        return new Response(JSON.stringify({ access_token: 'test-access-token' }), {
          status: 200,
      });
      }
      return new Response(JSON.stringify({ name: 'projects/firebase-test/messages/1' }), {
        status: 200,
    });
    });
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/admin/push-notifications',
      env,
      {
      method: 'POST',
      body: JSON.stringify({
          audience: 'ALL',
          title: 'Aviso importante',
          body: 'Mensagem de teste',
      }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(201);
    await expect(response.json()).resolves.toMatchObject({
      targetedCount: 1,
      deliveredCount: 1,
      failedCount: 0,
    });
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(database.runs.some(({ sql }) => sql.includes('INSERT OR IGNORE INTO "Notification"'))).toBe(true);
  });

  it('reports the FCM acceptance result for a test notification', async () => {
    const env = makeEnv(createDatabase());
    const keyPair = await webcrypto.subtle.generateKey(
      {
        name: 'RSASSA-PKCS1-v1_5',
        modulusLength: 2048,
        publicExponent: new Uint8Array([1, 0, 1]),
        hash: 'SHA-256',
      },
      true,
      ['sign', 'verify'],
    );
    const privateKey = Buffer.from(await webcrypto.subtle.exportKey('pkcs8', keyPair.privateKey)).toString('base64');
    env.FIREBASE_SERVICE_ACCOUNT_JSON = JSON.stringify({
      project_id: 'firebase-test',
      client_email: 'push-test@example.test',
      private_key: `-----BEGIN PRIVATE KEY-----${privateKey}-----END PRIVATE KEY-----`,
    });

    let fcmStatus = 403;
    let sentPayload: Record<string, unknown> | null = null;
    const fetchMock = vi.fn(async (url: string | URL | Request, init?: RequestInit) => {
      if (String(url).startsWith('https://oauth2.googleapis.com/token')) {
        return new Response(JSON.stringify({ access_token: 'test-access-token' }), {
          status: 200,
        });
      }
      sentPayload = JSON.parse(String(init?.body)) as Record<string, unknown>;
      return fcmStatus === 403
        ? new Response(
            JSON.stringify({
              error: {
                code: 403,
                status: 'PERMISSION_DENIED',
                message: 'SenderId mismatch',
                details: [
                  {
                    '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError',
                    errorCode: 'SENDER_ID_MISMATCH',
                  },
                ],
      },
            }),
            { status: 403 },
          )
        : new Response(
            JSON.stringify({
              name: 'projects/firebase-test/messages/message-1',
            }),
            { status: 200 },
          );
    });
    vi.stubGlobal('fetch', fetchMock);

    const response = await request('/notifications/test', env, {
      method: 'POST',
    });

    expect(response.status).toBe(502);
    await expect(response.json()).resolves.toMatchObject({
      code: 'FCM_SEND_FAILED',
      fcmStatus: 403,
      fcmErrorCode: 'SENDER_ID_MISMATCH',
    });
    expect(sentPayload).toMatchObject({
      message: {
        android: {
          notification: { channel_id: 'ride_alerts_v4', sound: 'default' },
        },
      },
    });

    fcmStatus = 200;
    const acceptedResponse = await request('/notifications/test', env, {
      method: 'POST',
    });

    expect(acceptedResponse.status).toBe(201);
    await expect(acceptedResponse.json()).resolves.toMatchObject({
      ok: true,
      fcmMessageId: 'projects/firebase-test/messages/message-1',
    });
  });

  it('loads public place profiles using only columns available in Cloudflare D1', async () => {
    const database = createDatabase({
      placeProfile: {
        id: 'near',
        name: 'Lugar próximo',
        address: 'Centro',
        lat: -5.53,
        lng: -47.47,
        category: 'restaurant',
        categoryName: 'Restaurante',
        categoryType: 'restaurant',
        phone: '+55 99 3000-0000',
        website: 'https://restaurant.example',
        openingHours: 'Seg-Sex: 8h-18h',
        openNow: 1,
        active: 1,
        temporarilyClosed: 0,
        description: 'Descrição do local',
        imageUrl: null,
        totalScore: 4.8,
        reviewsCount: 17,
        googleFoodUrl: null,
        menu: null,
        whatsapp: '+55 99 99999-0000',
        storeDescription: null,
        heroImage: null,
        coverImage: null,
      },
    });

    const response = await worker.fetch(
      new Request(
        'https://worker.test/api/v1/geo/places/public-links/lugar-proximo/profile',
      ),
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      placeId: 'near',
      name: 'Lugar próximo',
      rating: 4.8,
      userRatingsTotal: 17,
      category: 'Restaurante',
      social: { whatsapp: '+55 99 99999-0000' },
      source: 'local',
    });
    const profileQuery = database.statements.find((sql) =>
      sql.includes('FROM "ImportedPlace" p'),
    );
    expect(profileQuery).toContain('LEFT JOIN "Store"');
    expect(profileQuery).not.toMatch(/p\."(email|instagram|facebook|whatsapp|social)"/);
  });

  it('serves the public store catalog without requiring a customer session', async () => {
    const database = createDatabase({
      publicStore: {
        id: 'store-1',
        slug: 'smille-foods',
        type: 'food',
        status: 'active',
        name: 'Smille Foods',
        description: 'Comida feita na hora',
        whatsapp: null,
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
        deliveryFeeMode: 'FIXED',
        deliveryFreeDistanceMeters: 0,
        bookingEnabled: 0,
        heroImage: null,
        coverImage: null,
        lat: -5.52,
        lng: -47.48,
        address: 'Rua das Flores, 10',
        neighborhood: 'Centro',
        city: 'Imperatriz',
        state: 'MA',
        phone: null,
        website: null,
        instagram: null,
        facebook: null,
        placeWhatsapp: null,
      },
    });

    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/stores/smille-foods'),
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      id: 'store-1',
      slug: 'smille-foods',
      name: 'Smille Foods',
      deliveryEnabled: true,
      products: [],
    });
  });

  it('serves authenticated place profiles from D1 with a fallback for autocomplete data', async () => {
    const database = createDatabase({
      placeProfile: {
        id: 'near',
        googlePlaceId: 'google-near',
        name: 'Lugar próximo',
        address: 'Centro',
        lat: -5.53,
        lng: -47.47,
        category: 'restaurant',
        categoryName: 'Restaurante',
        categoryType: 'restaurant',
        phone: '+55 99 3000-0000',
        website: 'https://restaurant.example',
        openingHours: 'Seg-Sex: 8h-18h',
        openNow: 1,
        active: 1,
        temporarilyClosed: 0,
        description: 'Descrição do local',
        imageUrl: null,
        totalScore: 4.8,
        reviewsCount: 17,
        googleFoodUrl: null,
        menu: null,
        whatsapp: '+55 99 99999-0000',
        storeDescription: null,
        heroImage: null,
        coverImage: null,
      },
    });

    const response = await request(
      '/geo/places/profile?placeId=catalog%3Aplace%3Anear&name=Outro%20nome&address=Outro%20endereco&lat=-5.53&lng=-47.47',
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      placeId: 'near',
      name: 'Lugar próximo',
      address: 'Centro',
      rating: 4.8,
      userRatingsTotal: 17,
      openNow: true,
      source: 'local',
    });
  });

  it('serves all administrative read endpoints for an authenticated admin', async () => {
    const env = makeEnv(createDatabase({ role: 'ADMIN' }));
    const paths = [
      '/admin/metrics',
      '/admin/ride-operations',
      '/admin/ride-operations/incidents',
      '/admin/users',
      '/admin/providers',
      '/admin/services',
      '/admin/verification/cases',
      '/admin/audit-logs',
    ];

    for (const path of paths) {
      const response = await request(path, env, {}, 'ADMIN');
      expect(response.status, path).toBe(200);
    }
  });

  it('allows browser preflight for ride-share revocation', async () => {
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/services/ride-1/share-link', {
        method: 'OPTIONS',
        headers: {
          Origin: 'https://velodireto-passageiro.pages.dev',
          'Access-Control-Request-Method': 'DELETE',
        },
      }),
      makeEnv(),
    );

    expect(response.status).toBe(204);
    expect(response.headers.get('Access-Control-Allow-Methods')).toContain('DELETE');
  });

  it('allows the assigned provider to confirm arrival within 300 metres', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', name: 'João Teste' },
      providerLocation: {
        lat: -5.508,
        lng: -47.45,
        updatedAt: new Date().toISOString(),
      },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ACCEPTED',
        category: 'moto',
        originLat: -5.51,
        originLng: -47.45,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 20,
      },
    });

    const response = await request(
      '/services/ride-1/status',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({ status: 'ARRIVED' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      id: 'ride-1',
      status: 'ARRIVED',
    });
    const arrivalMessage = database.runs.find(({ sql }) => sql.includes('INSERT OR IGNORE INTO "RideChatMessage"'));
    expect(arrivalMessage?.sql).toContain("'DRIVER_ARRIVED'");
    expect(arrivalMessage?.values).toContain('O motorista João Teste já está lhe aguardando.');
  });

  it('returns private provider readiness checks and requires fresh GPS before availability', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        active: 1,
        userActive: 1,
        vehicleType: 'carro',
        vehicleVerificationStatus: 'APPROVED',
        identityStatus: 'APPROVED',
        locationUpdatedAt: new Date(Date.now() - 3 * 60_000).toISOString(),
      },
    });
    const env = makeEnv(database);

    const readiness = await request('/providers/readiness', env, {}, 'PROVIDER');
    const readinessBody = (await readiness.json()) as {
      ready: boolean;
      checks: Array<{ key: string; ready: boolean }>;
    };
    expect(readiness.status).toBe(200);
    expect(readiness.headers.get('Cache-Control')).toBe('no-store, private');
    expect(readinessBody.ready).toBe(false);
    expect(readinessBody.checks.find((check) => check.key === 'location')?.ready).toBe(false);

    const availability = await request(
      '/providers/availability',
      env,
      {
        method: 'PATCH',
        body: JSON.stringify({ available: true }),
      },
      'PROVIDER',
    );
    expect(availability.status).toBe(409);
    expect(await availability.json()).toMatchObject({
      code: 'PROVIDER_NOT_READY',
    });
  });

  it('returns provider verification assets with a type field', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: {
        status: 'PENDING',
        assets: JSON.stringify([{ type: 'ID_FRONT' }, { type: 'VEHICLE_VIDEO' }]),
      },
    });

    const response = await request('/verification/me', makeEnv(database), {}, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      status: 'PENDING',
      assets: [{ type: 'ID_FRONT' }, { type: 'VEHICLE_VIDEO' }],
    });
    expect(database.statements.some((sql) => sql.includes(`json_object('type',a."type")`))).toBe(true);
  });

  it('returns the Point connection status without exposing stored credentials', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: 'secret-ciphertext',
        mercadoPagoPointConnectedAt: '2026-01-01T00:00:00.000Z',
        mercadoPagoPointDeviceId: 'point-1',
      },
    });

    const response = await request('/payments/mercadopago-point/provider/status', makeEnv(database), {}, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(response.headers.get('Cache-Control')).toBe('no-store, private');
    const body = (await response.json()) as Record<string, unknown>;
    expect(body).toMatchObject({
      connected: true,
      connectedAt: '2026-01-01T00:00:00.000Z',
      pointDeviceId: 'point-1',
      pointReady: true,
    });
    expect(body).not.toHaveProperty('mercadoPagoPointCredentialsEncrypted');
    expect(body).not.toHaveProperty('accessToken');
  });

  it('creates a PKCE-protected OAuth authorization URL for a Point account', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_POINT_CLIENT_ID = 'point-client';
    env.MERCADOPAGO_POINT_CLIENT_SECRET = 'point-secret';
    env.MERCADOPAGO_POINT_REDIRECT_URI = 'https://worker.test/api/v1/payments/mercadopago-point/provider/callback';
    env.MERCADOPAGO_POINT_WEBHOOK_URL = 'https://worker.test/api/v1/payments/webhooks/mercadopago/point';
    env.MERCADOPAGO_POINT_WEBHOOK_SECRET = 'webhook-secret';
    env.MERCADOPAGO_ENCRYPTION_KEY = 'e'.repeat(64);

    const response = await request(
      '/payments/mercadopago-point/provider/connect',
      env,
      { method: 'POST', body: JSON.stringify({}) },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    const payload = (await response.json()) as { authorizationUrl: string };
    const authorizationUrl = new URL(payload.authorizationUrl);
    expect(authorizationUrl.origin).toBe('https://auth.mercadopago.com.br');
    expect(authorizationUrl.searchParams.get('client_id')).toBe('point-client');
    expect(authorizationUrl.searchParams.get('code_challenge_method')).toBe('S256');
    expect(authorizationUrl.searchParams.get('state')).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(authorizationUrl.searchParams.get('code_challenge')).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(
      database.runs.some(
        ({ sql, values }) =>
          sql.includes('INSERT INTO "MercadoPagoOAuthState"') &&
          values[1] === 'provider-1' &&
          values[2] === 'point' &&
          typeof values[4] === 'string' &&
          values[4] !== authorizationUrl.searchParams.get('code_challenge'),
      ),
    ).toBe(true);
  });

  it('exchanges a valid Point OAuth callback and stores encrypted credentials', async () => {
    const encryptionKey = 'e'.repeat(64);
    const state = 's'.repeat(43);
    const database = createDatabase({
      oauthState: {
        id: 'oauth-state-1',
        providerId: 'provider-1',
        integration: 'point',
        state,
        codeVerifierEncrypted: await encryptPointSecretForTest({ verifier: 'pkce-verifier' }, encryptionKey),
        expiresAt: new Date(Date.now() + 5 * 60_000).toISOString(),
        consumedAt: null,
        completedAt: null,
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_POINT_CLIENT_ID = 'point-client';
    env.MERCADOPAGO_POINT_CLIENT_SECRET = 'point-secret';
    env.MERCADOPAGO_POINT_REDIRECT_URI = 'https://worker.test/api/v1/payments/mercadopago-point/provider/callback';
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    vi.stubGlobal(
      'fetch',
      vi.fn(
        async () =>
          new Response(
            JSON.stringify({
              access_token: 'seller-access',
              refresh_token: 'seller-refresh',
              expires_in: 3600,
              user_id: 12345,
            }),
          ),
      ),
    );

    const response = await worker.fetch(
      new Request(`https://worker.test/api/v1/payments/mercadopago-point/provider/callback?state=${state}&code=auth-code`),
      env,
    );

    expect(response.status).toBe(303);
    expect(response.headers.get('Location')).toBe('flowai:///provider/profile?mercadopago=connected');
    const tokenExchange = vi.mocked(fetch).mock.calls[0]?.[1];
    expect(JSON.parse(String(tokenExchange?.body))).toMatchObject({
      grant_type: 'authorization_code',
      client_id: 'point-client',
      code: 'auth-code',
      code_verifier: 'pkce-verifier',
    });
    const providerUpdate = database.runs.find(({ sql }) => sql.includes('UPDATE "Provider" SET "mercadoPagoPointAccountId"=?'));
    expect(providerUpdate?.values.slice(0, 3)).toMatchObject(['12345', expect.stringMatching(/^mpv1\./), expect.any(String)]);
  });

  it('blocks Point disconnection while the driver has an active ride', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
      },
      service: {
        id: 'ride-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
      },
    });

    const response = await request(
      '/payments/mercadopago-point/provider/disconnect',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({}) },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "Provider" SET "mercadoPagoPointAccountId"=NULL'))).toBe(false);
  });

  it('creates a time-limited share link while storing only its token hash', async () => {
    const database = createDatabase({
      role: 'CLIENT',
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        status: 'IN_PROGRESS',
      },
    });

    const response = await request('/services/ride-1/share-link', makeEnv(database), { method: 'POST' });
    const result = (await response.json()) as {
      url: string;
      expiresInSeconds: number;
    };
    const token = new URL(result.url).pathname.split('/').pop() ?? '';
    const hashBytes = await webcrypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
    const tokenHash = Buffer.from(hashBytes).toString('hex');

    expect(response.status).toBe(201);
    expect(result).toMatchObject({
      url: `https://velodireto-passageiro.pages.dev/ride-share/${token}`,
      expiresInSeconds: 86_400,
    });
    expect(token).toMatch(/^[a-f0-9]{64}$/);
    expect(database.rideShareBindings[0][2]).toBe(tokenHash);
    expect(database.rideShareBindings[0][2]).not.toBe(token);
  });

  it('revokes a passenger share link and returns only public trip details to a valid token', async () => {
    const token = 'a'.repeat(64);
    const hashBytes = await webcrypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
    const tokenHash = Buffer.from(hashBytes).toString('hex');
    const database = createDatabase({
      role: 'CLIENT',
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        status: 'IN_PROGRESS',
      },
      trackedRide: {
        id: 'ride-1',
        originAddress: 'Origem',
        originLat: -5.5,
        originLng: -47.4,
        destAddress: 'Destino',
        destLat: -5.6,
        destLng: -47.5,
        status: 'IN_PROGRESS',
        driverId: 'provider-1',
        vehicleModel: 'Argo',
        vehicleColor: 'Branco',
        vehiclePlate: 'ABC1234',
        currentLat: -5.51,
        currentLng: -47.41,
        heading: 90,
      },
      rideStops: [
        {
          address: 'Parada',
          lat: -5.55,
          lng: -47.45,
          completedAt: null,
        },
      ],
    });
    const env = makeEnv(database);

    const trackingResponse = await worker.fetch(new Request(`https://worker.test/api/v1/public/track/${token}`), env);
    const trackingBody = (await trackingResponse.json()) as Record<string, unknown>;
    const revokeResponse = await request('/services/ride-1/share-link', env, {
      method: 'DELETE',
    });

    expect(trackingResponse.status).toBe(200);
    expect(trackingBody).toMatchObject({
      id: 'ride-1',
      status: 'IN_PROGRESS',
      driver: {
        vehicleModel: 'Argo',
        vehicleColor: 'Branco',
        vehiclePlate: 'ABC1234',
        currentLat: -5.51,
        currentLng: -47.41,
        heading: 90,
      },
      stops: [{ address: 'Parada', lat: -5.55, lng: -47.45, completed: false }],
    });
    expect(trackingBody).not.toHaveProperty('clientId');
    expect(revokeResponse.status).toBe(204);
    expect(database.statements.some((sql) => sql.includes('UPDATE "RideShareAccess" SET "revokedAt"=?'))).toBe(true);
    expect(tokenHash).toHaveLength(64);
  });

  it('requires configured SMS before sending a ride SOS', async () => {
    const database = createDatabase({
      role: 'CLIENT',
      service: { id: 'ride-1', clientId: 'test-user', status: 'IN_PROGRESS' },
      trustedContacts: [{ phone: '+5599999999999' }],
    });

    const response = await request('/services/ride-1/sos', makeEnv(database), {
      method: 'POST',
    });

    expect(response.status).toBe(503);
    expect(await response.json()).toMatchObject({ code: 'SMS_NOT_CONFIGURED' });
    expect(database.rideShareBindings).toHaveLength(0);
  });

  it('sends a time-limited tracking link to every trusted contact for SOS', async () => {
    const database = createDatabase({
      role: 'CLIENT',
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        clientName: 'Passageiro',
        status: 'IN_PROGRESS',
      },
      trustedContacts: [{ phone: '+5599999999999' }, { phone: '+5588888888888' }],
    });
    const env = makeEnv(database);
    env.TWILIO_ACCOUNT_SID = 'AC123';
    env.TWILIO_AUTH_TOKEN = 'twilio-secret';
    env.TWILIO_FROM_NUMBER = '+5511111111111';
    const fetchMock = vi.fn(async () => new Response('{}', { status: 201 }));
    vi.stubGlobal('fetch', fetchMock);

    const response = await request('/services/ride-1/sos', env, {
      method: 'POST',
    });

    expect(response.status).toBe(202);
    expect(await response.json()).toMatchObject({
      acceptedByProvider: 2,
      message: expect.stringContaining('serviços de emergência locais'),
    });
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock.mock.calls[0][0]).toContain('https://api.twilio.com/2010-04-01/Accounts/AC123/Messages.json');
    expect(database.rideShareBindings).toHaveLength(1);
  });

  it('reports partial SOS delivery failure instead of returning success', async () => {
    const database = createDatabase({
      role: 'CLIENT',
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        clientName: 'Passageiro',
        status: 'IN_PROGRESS',
      },
      trustedContacts: [{ phone: '+5599999999999' }, { phone: '+5588888888888' }],
    });
    const env = makeEnv(database);
    env.TWILIO_ACCOUNT_SID = 'AC123';
    env.TWILIO_AUTH_TOKEN = 'twilio-secret';
    env.TWILIO_FROM_NUMBER = '+5511111111111';
    vi.stubGlobal(
      'fetch',
      vi
        .fn()
        .mockResolvedValueOnce(new Response('{}', { status: 201 }))
        .mockResolvedValueOnce(new Response('{}', { status: 400 })),
    );

    const response = await request('/services/ride-1/sos', env, {
      method: 'POST',
    });

    expect(response.status).toBe(502);
    expect(await response.json()).toMatchObject({
      code: 'SOS_SMS_PARTIAL_FAILURE',
      acceptedByProvider: 1,
      failedCount: 1,
    });
  });

  it('lists only the connected driver Point devices and selected terminal', async () => {
    const encryptionKey = 'a'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'seller-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const fetchMock = vi.fn(
      async () =>
        new Response(
          JSON.stringify({
            devices: [
              { id: 'point-1', operating_mode: 'PDV', store_id: 'store-1' },
              { id: 'point-2', operating_mode: 'STANDALONE' },
            ],
          }),
        ),
    );
    vi.stubGlobal('fetch', fetchMock);

    const response = await request('/payments/mercadopago-point/provider/devices', env, {}, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(response.headers.get('Cache-Control')).toBe('no-store, private');
    expect(await response.json()).toEqual({
      devices: [
        {
          id: 'point-1',
          operatingMode: 'PDV',
          storeId: 'store-1',
          externalPosId: null,
        },
        {
          id: 'point-2',
          operatingMode: 'STANDALONE',
          storeId: null,
          externalPosId: null,
        },
      ],
      selectedDeviceId: 'point-1',
    });
    expect(fetchMock).toHaveBeenCalledWith(
      'https://api.mercadopago.com/point/integration-api/devices',
      expect.objectContaining({
        headers: { Authorization: 'Bearer seller-access-token' },
      }),
    );
  });

  it('changes the selected Point terminal only after Mercado Pago confirms ownership', async () => {
    const encryptionKey = 'b'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'seller-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
        available: 1,
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    vi.stubGlobal(
      'fetch',
      vi.fn(
        async () =>
          new Response(
            JSON.stringify({
              devices: [{ id: 'point-2' }],
            }),
          ),
      ),
    );

    const response = await request(
      '/payments/mercadopago-point/provider/device/selection',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ deviceId: 'point-2' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ deviceId: 'point-2' });
    expect(database.statements.some((sql) => sql.includes('UPDATE "Provider" SET "available"=0'))).toBe(true);
    expect(database.statements.some((sql) => sql.includes('UPDATE "Provider" SET "mercadoPagoPointDeviceId"=?'))).toBe(true);
  });

  it('activates PDV only after consent, account ownership, and Mercado Pago confirmation', async () => {
    const encryptionKey = 'e'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'seller-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: null,
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(new Response(JSON.stringify({ devices: [{ id: 'point-1' }] })))
      .mockResolvedValueOnce(new Response(JSON.stringify({ operating_mode: 'PDV' })));
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/payments/mercadopago-point/provider/device',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ deviceId: 'point-1', consent: true }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      deviceId: 'point-1',
      operatingMode: 'PDV',
      restartMayBeRequired: true,
    });
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock.mock.calls[1]?.[1]).toMatchObject({ method: 'PATCH' });
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "Provider" SET "mercadoPagoPointDeviceId"=?'))).toBe(true);
  });

  it('takes the provider offline before confirming Point PDV deactivation', async () => {
    const encryptionKey = 'e'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'seller-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(new Response(JSON.stringify({ devices: [{ id: 'point-1' }] })))
      .mockResolvedValueOnce(new Response(JSON.stringify({ operating_mode: 'STANDALONE' })));
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/payments/mercadopago-point/provider/device/deactivate',
      env,
      { method: 'POST', body: JSON.stringify({}) },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      deviceId: 'point-1',
      operatingMode: 'STANDALONE',
      available: false,
    });
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "Provider" SET "available"=0'))).toBe(true);
  });

  it('rejects selecting a Point terminal not owned by the connected account', async () => {
    const encryptionKey = 'c'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'seller-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    vi.stubGlobal(
      'fetch',
      vi.fn(
        async () =>
          new Response(
            JSON.stringify({
              devices: [{ id: 'point-1' }],
            }),
          ),
      ),
    );

    const response = await request(
      '/payments/mercadopago-point/provider/device/selection',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ deviceId: 'somebody-elses-terminal' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(403);
    expect(await response.json()).toMatchObject({
      code: 'POINT_DEVICE_NOT_OWNED',
    });
    expect(database.statements.some((sql) => sql.includes('UPDATE "Provider" SET "mercadoPagoPointDeviceId"=?'))).toBe(false);
  });

  it('renews an expired seller token before listing Point devices', async () => {
    const encryptionKey = 'd'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'expired-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() - 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    env.MERCADOPAGO_POINT_CLIENT_ID = 'point-client';
    env.MERCADOPAGO_POINT_CLIENT_SECRET = 'point-secret';
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        new Response(
          JSON.stringify({
            access_token: 'refreshed-access-token',
            refresh_token: 'refreshed-refresh-token',
            expires_in: 3600,
          }),
        ),
      )
      .mockResolvedValueOnce(
        new Response(
          JSON.stringify({
            devices: [{ id: 'point-1', operating_mode: 'PDV' }],
          }),
        ),
      );
    vi.stubGlobal('fetch', fetchMock);

    const response = await request('/payments/mercadopago-point/provider/devices', env, {}, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(fetchMock.mock.calls[1][1]).toMatchObject({
      headers: { Authorization: 'Bearer refreshed-access-token' },
    });
    expect(database.statements.some((sql) => sql.includes('UPDATE "Provider" SET "mercadoPagoPointCredentialsEncrypted"=?'))).toBe(true);
  });

  it('blocks Point terminal changes while the provider has an active ride', async () => {
    const encryptionKey = 'e'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'seller-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
      service: {
        id: 'ride-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
      },
    });

    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    vi.stubGlobal(
      'fetch',
      vi.fn(
        async () =>
          new Response(
            JSON.stringify({
              devices: [{ id: 'point-2' }],
            }),
          ),
      ),
    );

    const response = await request(
      '/payments/mercadopago-point/provider/device/selection',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ deviceId: 'point-2' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    expect(database.statements.some((sql) => sql.includes('UPDATE "Provider" SET "mercadoPagoPointDeviceId"=?'))).toBe(false);
  });

  it('charges a saved Mercado Pago card through the assigned provider account with split', async () => {
    const encryptionKey = 'a'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'seller-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'CLIENT',
      client: { email: 'passenger@example.test', name: 'Passageiro' },
      service: {
        id: 'ride-card-1',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_CARD',
        paymentStatus: 'PENDING',
        finalAmount: 20,
      },
      provider: {
        id: 'provider-1',
        userId: 'driver-user',
        mercadoPagoPointAccountId: '12345',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
      mercadoPagoCard: {
        customerId: 'customer-1',
        externalCustomerId: 'mp-customer-1',
        externalCardId: 'saved-card-1',
        paymentMethodId: 'visa',
        lastFourDigits: '4242',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    env.MERCADOPAGO_ONLINE_ACCESS_TOKEN = 'platform-access-token';
    env.MERCADOPAGO_SAVED_CARD_ENABLED = 'true';
    const fetchMock = vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
      if (String(input).endsWith('/v1/customers/mp-customer-1')) {
        return new Response(
          JSON.stringify({
            id: 'mp-customer-1',
            identification: { type: 'CPF', number: '52998224725' },
          }),
        );
      }
      expect(String(input)).toBe('https://api.mercadopago.com/v1/payments');
      expect(new Headers(init?.headers).get('X-Idempotency-Key')).toBeTruthy();
      const payload = JSON.parse(String(init?.body)) as Record<string, unknown>;
      expect(payload).toMatchObject({
        transaction_amount: 20,
        payment_method_id: 'visa',
        token: 'payment-token-123',
        application_fee: 0.5,
        payer: {
          id: 'mp-customer-1',
          email: 'passenger@example.test',
          identification: { type: 'CPF', number: '52998224725' },
        },
      });
      return new Response(
        JSON.stringify({
          id: 987,
          status: 'approved',
          status_detail: 'accredited',
          collector_id: 12345,
          transaction_amount: 20,
          currency_id: 'BRL',
          external_reference: payload.external_reference,
        }),
      );
    });
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/payments/mercadopago-card/rides/ride-card-1/payment',
      env,
      {
        method: 'POST',
        headers: { 'Idempotency-Key': 'ride-card-payment-1' },
        body: JSON.stringify({
          cardId: 'saved-card-1',
          cardToken: 'payment-token-123',
          paymentMethodId: 'visa',
        }),
      },
    );

    expect(response.status).toBe(201);
    await expect(response.json()).resolves.toMatchObject({
      paymentId: '987',
      paymentStatus: 'PAID',
      amount: 20,
    });
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it('creates an idempotent Point order at ARRIVED after validating the passenger PIN', async () => {
    const encryptionKey = 'f'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'seller-access-token',
        refreshToken: 'seller-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-point-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        finalAmount: 20,
        category: 'carro',
        startPin: '1234',
        pointTender: 'PIX',
      },
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const fetchMock = vi.fn(async (_url: string | URL | Request, init?: RequestInit) => {
      expect(init?.method).toBe('POST');
      expect(new Headers(init?.headers).get('X-Idempotency-Key')).toBeTruthy();
      expect(JSON.parse(String(init?.body))).toMatchObject({
        type: 'point',
        external_reference: 'ride-point-1',
        transactions: { payments: [{ amount: '20.00' }] },
        config: {
          point: {
            terminal_id: 'point-1',
            print_on_terminal: 'no_ticket',
          },
          payment_method: { default_type: 'qr' },
        },
        marketplace_fee: 0.5,
      });
      return new Response(
        JSON.stringify({
          id: 'order-point-1',
          status: 'created',
          external_reference: 'ride-point-1',
          transactions: { payments: [{ status: 'pending', amount: '20.00' }] },
        }),
      );
    });
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/payments/mercadopago-point/rides/ride-point-1/point-order',
      env,
      { method: 'POST', body: JSON.stringify({ pin: '1234' }) },
      'PROVIDER',
    );

    expect(response.status).toBe(201);
    await expect(response.json()).resolves.toMatchObject({
      serviceId: 'ride-point-1',
      orderId: 'order-point-1',
      amount: 20,
      paymentStatus: 'PENDING',
    });
    expect(fetchMock).toHaveBeenCalledOnce();
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "PaymentTransaction"'))).toBe(true);
  });

  it('rejects a Point order when the passenger PIN is invalid', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-point-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        finalAmount: 20,
        category: 'carro',
        startPin: '1234',
        pointTender: 'PIX',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
    });
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/payments/mercadopago-point/rides/ride-point-1/point-order',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ pin: '9999' }) },
      'PROVIDER',
    );

    expect(response.status).toBe(400);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('does not allow a Point ride to start before the order is paid', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-point-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        startPin: '1234',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
    });

    const response = await request(
      '/services/ride-point-1/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'IN_PROGRESS', pin: '1234' }) },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'POINT_PAYMENT_REQUIRED_BEFORE_START',
    });
    expect(database.statements.some((sql) => sql.includes('SET "status" = ?'))).toBe(false);
  });

  it('returns completed paid rides that still need a provider review', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', active: true },
      activeRequests: [
        {
          offerId: 'offer-1',
          price: 20,
          message: null,
          offerExpiresAt: '2026-11-02T12:00:00.000Z',
          offerStatus: 'ACCEPTED',
          id: 'ride-1',
          clientId: 'client-1',
          providerId: 'provider-1',
          status: 'COMPLETED',
          paymentStatus: 'PAID',
          clientName: 'Mariana Silva',
          clientAvatarUrl: null,
          clientCreatedAt: '2024-03-08T00:00:00.000Z',
          clientCompletedTrips: 12,
          clientRatingAvg: 4.8,
          clientRatingCount: 5,
          hasProviderReview: 0,
        },
      ],
    });

    const response = await request('/providers/active-requests', makeEnv(database), {}, 'PROVIDER');

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        offerExpiresAt: '2026-11-02T12:00:00.000Z',
        status: 'ACCEPTED',
        service: {
          id: 'ride-1',
          status: 'COMPLETED',
          paymentStatus: 'PAID',
          hasProviderReview: false,
          client: {
            name: 'Mariana Silva',
            completedTrips: 12,
            ratingAvg: 4.8,
            ratingCount: 5,
          },
        },
      },
    ]);
    const activeRequestsQuery = database.statements.find((sql) => sql.includes('clientCompletedTrips'));
    expect(activeRequestsQuery).toContain(`sr."status"='COMPLETED'`);
    expect(activeRequestsQuery).toContain(`sr."paymentStatus"='PAID'`);
    expect(activeRequestsQuery).toContain('NOT EXISTS');
  });

  it('returns a paginated provider ride history with the accepted offer price', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      history: [
        {
          id: 'ride-1',
          suggestedPrice: 25,
          _acceptedOfferPrice: 31.5,
          status: 'COMPLETED',
        },
      ],
    });
    const response = await request('/providers/history?before=invalid-date', makeEnv(database), {}, 'PROVIDER');
    expect(response.status).toBe(400);

    const valid = await request('/providers/history', makeEnv(database), {}, 'PROVIDER');
    expect(valid.status).toBe(200);
    expect(await valid.json()).toEqual([
      {
        id: 'ride-1',
        suggestedPrice: 25,
        status: 'COMPLETED',
        agreedPrice: 31.5,
      },
    ]);
  });

  it('calculates provider earnings and tracked work metrics from accepted completed rides', async () => {
    const dayStart = new Date(Date.now() - 10 * 60_000);
    const start = dayStart.toISOString();
    const end = new Date(dayStart.getTime() + 60_000).toISOString();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      earningOffers: [
        {
          offerId: 'offer-1',
          price: 20,
          acceptedOfferId: 'offer-1',
          paymentStatus: 'PAID',
          updatedAt: end,
          finalAmount: 20,
          serviceRequestId: 'ride-1',
        },
      ],
      rideLocations: [
        {
          serviceRequestId: 'ride-1',
          lat: -5.53,
          lng: -47.47,
          capturedAt: start,
        },
        {
          serviceRequestId: 'ride-1',
          lat: -5.53,
          lng: -47.46,
          capturedAt: end,
        },
      ],
    });
    const response = await request(`/providers/earnings?dayStart=${encodeURIComponent(start)}`, makeEnv(database), {}, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      received: 20,
      pending: 0,
      completedTrips: 1,
      todayNet: 19.5,
      todayReceived: 20,
      todayCompletedTrips: 1,
      todayTrackedTrips: 1,
      todayWorkedSeconds: 60,
      method: 'CASH',
    });
  });

  it('stores a validated provider avatar and rejects malformed image data', async () => {
    const database = createDatabase({ role: 'PROVIDER' });
    const env = makeEnv(database);
    const invalid = await request(
      '/providers/me/avatar',
      env,
      {
        method: 'PUT',
        body: JSON.stringify({ avatarUrl: 'data:image/jpeg;base64,AAAA' }),
      },
      'PROVIDER',
    );
    expect(invalid.status).toBe(400);

    const valid = await request(
      '/providers/me/avatar',
      env,
      {
        method: 'PUT',
        body: JSON.stringify({ avatarUrl: 'data:image/jpeg;base64,/9j/2Q==' }),
      },
      'PROVIDER',
    );
    expect(valid.status).toBe(200);
    expect(await valid.json()).toEqual({
      avatarUrl: 'data:image/jpeg;base64,/9j/2Q==',
    });
  });

  it('allows delivery drivers to update their own avatar', async () => {
    const database = createDatabase({ role: 'DELIVERY_DRIVER' });
    const response = await request(
      '/users/me/avatar',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({ avatarUrl: 'data:image/jpeg;base64,/9j/2Q==' }),
      },
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({
      avatarUrl: 'data:image/jpeg;base64,/9j/2Q==',
    });
    expect(
      database.runs.some(({ values }) =>
        values.includes('DELIVERY_DRIVER_AVATAR_UPDATED'),
      ),
    ).toBe(true);
  });

  it('does not allow clients to update a profile avatar through the user route', async () => {
    const response = await request(
      '/users/me/avatar',
      makeEnv(createDatabase()),
      {
        method: 'PUT',
        body: JSON.stringify({ avatarUrl: 'data:image/jpeg;base64,/9j/2Q==' }),
      },
    );

    expect(response.status).toBe(403);
  });

  it('re-verifies a provider when vehicle details change', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        vehicleType: 'carro',
        vehicleBrand: 'Chevrolet',
        vehicleModel: 'Onix',
        vehicleColor: 'Preto',
        vehicleYear: '2023',
        vehiclePlate: 'ABC1234',
        vehicleVerificationStatus: 'APPROVED',
        available: 1,
      },
    });
    const response = await request(
      '/providers/me',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({
          vehicleType: 'carro',
          vehicleBrand: 'Fiat',
          vehicleModel: 'Argo',
          vehicleColor: 'Branco',
          vehicleYear: String(new Date().getFullYear()),
          vehiclePlate: 'ABC1234',
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(
      database.statements.some(
        (sql) =>
          sql.includes('"vehicleBrand"=?') &&
          sql.includes('"vehicleYear"=?') &&
          sql.includes('"vehicleVerificationStatus"=?') &&
          sql.includes('"available"=0'),
      ),
    ).toBe(true);
  });

  it('correlates rejected logins without exposing the rejection cause to clients', async () => {
    const warning = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/auth/login', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          email: 'private@example.com',
          password: 'not-a-real-password',
        }),
      }),
      makeEnv(),
    );
    const payload = (await response.json()) as Record<string, string>;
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

  it('registers a client using only a phone number and returns the public user contract', async () => {
    const database = createDatabase();
    const response = await request('/auth/register', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        name: 'Passageiro',
        phone: '+5599999999999',
        password: 'senha123',
      }),
    });
    const result = (await response.json()) as {
      token: string;
      user: Record<string, unknown>;
    };

    expect(response.status).toBe(201);
    expect(result.token).toEqual(expect.any(String));
    expect(result.user).toMatchObject({
      name: 'Passageiro',
      email: null,
      phone: '+5599999999999',
      role: 'CLIENT',
      active: 1,
    });
    expect(result.user).not.toHaveProperty('passwordHash');

    const login = await request('/auth/login', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        identifier: '+5599999999999',
        password: 'senha123',
      }),
    });
    expect(login.status).toBe(200);
    expect(await login.json()).toMatchObject({
      user: { phone: '+5599999999999', role: 'CLIENT' },
      token: expect.any(String),
    });
  });

  it('registers a provider and persists vehicle details and service in D1', async () => {
    const database = createDatabase();
    const { statements, runs } = database;
    const batch = vi.spyOn(database.DB, 'batch');
    const response = await request('/auth/register/provider', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        name: 'Motorista Teste',
        email: 'driver@example.test',
        phone: '+5599999999999',
        password: 'senha123',
        vehicleType: 'carro',
        vehicleBrand: 'Volkswagen',
        vehicleModel: 'Virtus',
        vehicleColor: 'Azul',
        vehicleYear: '2018',
        vehiclePlate: 'ADE-2763',
      }),
    });

    const result = (await response.json()) as {
      token: string;
      user: Record<string, unknown>;
      provider: { id: string; serviceAreaRadiusKm: number };
    };

    expect(response.status).toBe(201);
    expect(result.token).toEqual(expect.any(String));
    expect(result.user).toMatchObject({
      role: 'PROVIDER',
      email: 'driver@example.test',
    });
    expect(result.provider).toMatchObject({
      id: expect.any(String),
      serviceAreaRadiusKm: 20,
    });
    expect(batch).toHaveBeenCalledTimes(2);
    expect(batch.mock.calls[0][0]).toHaveLength(3);
    expect(batch.mock.calls[1][0]).toHaveLength(2);
    expect(statements.some((sql) => sql.includes('INSERT INTO "UserSession"'))).toBe(true);

    const providerInsert = runs.find((statement) => statement.sql.includes('INSERT INTO "Provider"'));
    expect(providerInsert?.sql).toContain('"vehicleType"');
    expect(providerInsert?.values).toEqual(expect.arrayContaining(['carro', 'Volkswagen', 'Virtus', 'Azul', '2018', 'ADE-2763']));
    expect(runs.some((statement) => statement.sql.includes('INSERT INTO "ProviderService"') && statement.values.includes('carro'))).toBe(
      true,
    );
  });

  it('registers store owners and delivery drivers with separate roles', async () => {
    const ownerDatabase = createDatabase();
    const owner = await request(
      '/auth/register/store-owner',
      makeEnv(ownerDatabase),
      {
        method: 'POST',
        body: JSON.stringify({
          name: 'Comerciante',
          email: 'owner@example.test',
          phone: '+5599999999998',
          password: 'senha123',
        }),
      },
    );
    expect(owner.status).toBe(201);
    expect(await owner.json()).toMatchObject({
      user: { role: 'STORE_OWNER' },
      token: expect.any(String),
    });

    const courierDatabase = createDatabase();
    const courier = await request(
      '/auth/register/delivery-driver',
      makeEnv(courierDatabase),
      {
        method: 'POST',
        body: JSON.stringify({
          name: 'Entregador',
          email: 'courier@example.test',
          phone: '+5599999999997',
          password: 'senha123',
        }),
      },
    );
    expect(courier.status).toBe(201);
    expect(await courier.json()).toMatchObject({
      user: { role: 'DELIVERY_DRIVER' },
      token: expect.any(String),
    });
    expect(
      courierDatabase.statements.some((sql) =>
        sql.includes('INSERT INTO "StoreDeliveryCourier"'),
      ),
    ).toBe(true);
  });

  it('loads the delivery-driver profile through the courier-only route', async () => {
    const database = createDatabase({
      role: 'DELIVERY_DRIVER',
      deliveryCourierProfile: {
        name: 'Entregador',
        email: 'courier@example.test',
        phone: '+5599999999997',
        vehicleType: 'bicicleta',
        vehicleBrand: 'Caloi',
        vehicleModel: 'Urbana',
        vehicleColor: 'Azul',
        vehicleYear: '2024',
        vehiclePlate: null,
        vehicleVerificationStatus: 'IN_REVIEW',
        identityVerificationStatus: 'APPROVED',
      },
    });

    const response = await request(
      '/delivery-driver/profile',
      makeEnv(database),
      {},
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      vehicleType: 'bicicleta',
      vehicleVerificationStatus: 'IN_REVIEW',
      identityVerificationStatus: 'APPROVED',
    });
  });

  it('returns only confirmed delivery settlements for the requested day', async () => {
    const database = createDatabase({
      role: 'DELIVERY_DRIVER',
      deliveryDriverEarnings: {
        confirmedCents: 3750,
        confirmedDeliveries: 2,
      },
    });
    const dayStart = '2026-11-09T03:00:00.000Z';
    const dayEnd = '2026-11-10T03:00:00.000Z';

    const response = await request(
      `/delivery-driver/earnings?dayStart=${dayStart}&dayEnd=${dayEnd}`,
      makeEnv(database),
      {},
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({
      confirmedCents: 3750,
      confirmedDeliveries: 2,
    });
    expect(
      database.statements.some(
        (sql) =>
          sql.includes(`a."settlementStatus"='PAID'`) &&
          sql.includes(`a."status"='DELIVERED'`) &&
          sql.includes('a."courierId"=?'),
      ),
    ).toBe(true);
  });

  it('rejects invalid date ranges for delivery earnings', async () => {
    const response = await request(
      '/delivery-driver/earnings?dayStart=invalid&dayEnd=2026-11-10T03:00:00.000Z',
      makeEnv(createDatabase({ role: 'DELIVERY_DRIVER' })),
      {},
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(400);
    await expect(response.json()).resolves.toMatchObject({
      error: 'Informe um período diário válido.',
    });
  });

  it('includes map data for a courier store invitation', async () => {
    const database = createDatabase({
      role: 'DELIVERY_DRIVER',
      deliveryInvitations: [
        {
          id: 'invitation-1',
          status: 'ACCEPTED',
          storeId: 'store-1',
          storeName: 'Smille Foods',
          storeType: 'food',
          storeStatus: 'active',
          lat: -5.52,
          lng: -47.48,
          openNow: 1,
          openingHours: 'Seg-Sex: 8h-18h',
        },
      ],
    });

    const response = await request(
      '/delivery-driver/invitations',
      makeEnv(database),
      {},
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        storeId: 'store-1',
        storeType: 'food',
        lat: -5.52,
        lng: -47.48,
        openNow: 1,
      },
    ]);
    expect(
      database.statements.some(
        (sql) =>
          sql.includes('p."lat",p."lng"') &&
          sql.includes('p."openNow",p."openingHours"'),
      ),
    ).toBe(true);
  });

  it('creates a missing courier profile when an existing driver opens their profile', async () => {
    const database = createDatabase({ role: 'DELIVERY_DRIVER' });

    const response = await request(
      '/delivery-driver/profile',
      makeEnv(database),
      {},
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      name: 'Entregador',
      available: 0,
      vehicleVerificationStatus: 'PENDING',
    });
    expect(
      database.runs.some(({ sql }) =>
        sql.includes('INSERT OR IGNORE INTO "StoreDeliveryCourier"'),
      ),
    ).toBe(true);
  });

  it('blocks unverified couriers from going online', async () => {
    const database = createDatabase({ role: 'DELIVERY_DRIVER' });
    const response = await request(
      '/delivery-driver/availability',
      makeEnv(database),
      {
        method: 'PATCH',
        body: JSON.stringify({ available: true }),
      },
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      error: 'Aprove sua identidade e seu veículo antes de ficar disponível.',
    });
  });

  it('lets a courier decline an offered delivery without affecting other offers', async () => {
    const database = createDatabase({
      role: 'DELIVERY_DRIVER',
      deliveryAssignment: {
        id: 'assignment-1',
        orderId: 'order-1',
        storeId: 'store-1',
        status: 'OFFERED',
        userId: 'customer-1',
        pickupPinHash: null,
        deliveryPinHash: null,
        orderStatus: 'READY_FOR_PICKUP',
      },
    });

    const response = await request(
      '/delivery-driver/deliveries/assignment-1/decline',
      makeEnv(database),
      { method: 'POST' },
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({ status: 'DECLINED' });
    expect(
      database.runs.some(
        ({ sql, values }) =>
          sql.includes(`SET "status"='EXPIRED'`) &&
          sql.includes('WHERE "id"=? AND "courierId"=? AND "status"=\'OFFERED\'') &&
          values[1] === 'assignment-1',
      ),
    ).toBe(true);
  });

  it('rejects incomplete or invalid vehicle data during provider registration', async () => {
    const database = createDatabase();
    const batch = vi.spyOn(database.DB, 'batch');
    const response = await request('/auth/register/provider', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        name: 'Motorista Teste',
        email: 'driver@example.test',
        phone: '+5599999999999',
        password: 'senha123',
        vehicleType: 'carro',
        vehicleBrand: 'Volkswagen',
        vehicleModel: 'Virtus',
        vehicleColor: 'Azul',
        vehicleYear: '2018',
        vehiclePlate: 'ADE276E3',
      }),
    });

    expect(response.status).toBe(400);
    expect(batch).not.toHaveBeenCalled();
  });

  it('revokes the current session when logging out', async () => {
    const database = createDatabase();
    const env = makeEnv(database);
    const logout = await request('/auth/logout', env, { method: 'POST' });
    const staleSession = await request('/users/me', env);

    expect(logout.status).toBe(204);
    expect(staleSession.status).toBe(401);
  });

  it('changes the password, revokes the old token and allows login with the new password', async () => {
    const database = createDatabase();
    const env = makeEnv(database);
    const registration = await request('/auth/register', env, {
      method: 'POST',
      body: JSON.stringify({
        name: 'Passageiro',
        email: 'user@example.test',
        password: 'senha123',
      }),
    });
    const { token } = (await registration.json()) as { token: string };
    const profile = await worker.fetch(
      new Request('https://worker.test/api/v1/auth/me', {
        headers: { Authorization: `Bearer ${token}` },
      }),
      env,
    );
    const change = await worker.fetch(
      new Request('https://worker.test/api/v1/auth/change-password', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          currentPassword: 'senha123',
          newPassword: 'senhaNova123',
        }),
      }),
      env,
    );
    const staleSession = await worker.fetch(
      new Request('https://worker.test/api/v1/auth/me', {
        headers: { Authorization: `Bearer ${token}` },
      }),
      env,
    );
    const login = await request('/auth/login', env, {
      method: 'POST',
      body: JSON.stringify({
        identifier: 'user@example.test',
        password: 'senhaNova123',
      }),
    });

    expect(profile.status).toBe(200);
    expect(await profile.json()).toMatchObject({
      email: 'user@example.test',
      role: 'CLIENT',
    });
    expect(change.status).toBe(204);
    expect(staleSession.status).toBe(401);
    expect(login.status).toBe(200);
    expect(await login.json()).toMatchObject({ token: expect.any(String) });
  });

  it('rejects an invalid user profile update without writing changes', async () => {
    const database = createDatabase();
    const response = await request('/users/me', makeEnv(database), {
      method: 'PATCH',
      body: JSON.stringify({ name: 'x', fcmToken: 'token with spaces' }),
    });

    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.startsWith('UPDATE "User" SET'))).toBe(false);
  });

  it('reopens courier identity review when personal information changes', async () => {
    const database = createDatabase({
      role: 'DELIVERY_DRIVER',
      deliveryCourierProfile: {
        name: 'Entregador',
        email: 'courier@example.test',
        phone: '+5599999999997',
        available: 1,
        identityVerificationStatus: 'IN_REVIEW',
      },
    });
    const response = await request(
      '/users/me',
      makeEnv(database),
      {
        method: 'PATCH',
        body: JSON.stringify({
          name: 'Novo entregador',
          email: 'novo@example.test',
          phone: '+5599999999998',
        }),
      },
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    expect(
      database.statements.some(
        (sql) =>
          sql.includes('UPDATE "VerificationCase"') &&
          sql.includes(`"status"='PENDING'`) &&
          sql.includes('"reviewedAt"=NULL'),
      ),
    ).toBe(true);
    expect(
      database.statements.some(
        (sql) =>
          sql.includes('UPDATE "StoreDeliveryCourier"') &&
          sql.includes('"available"=0'),
      ),
    ).toBe(true);
    expect(
      database.statements.some(
        (sql) =>
          sql.includes('UPDATE "StoreDeliveryAssignment"') &&
          sql.includes(`"status"='EXPIRED'`),
      ),
    ).toBe(true);
  });

  it('keeps courier identity review when personal information is unchanged', async () => {
    const database = createDatabase({
      role: 'DELIVERY_DRIVER',
      deliveryCourierProfile: {
        name: 'Entregador',
        email: 'courier@example.test',
        phone: '+5599999999997',
        identityVerificationStatus: 'IN_REVIEW',
      },
    });
    const response = await request(
      '/users/me',
      makeEnv(database),
      {
        method: 'PATCH',
        body: JSON.stringify({
          name: 'Entregador',
          email: 'courier@example.test',
          phone: '+5599999999997',
        }),
      },
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    expect(
      database.statements.some((sql) =>
        sql.includes('UPDATE "VerificationCase"'),
      ),
    ).toBe(false);
  });

  it('rejects invalid trusted contacts before writing to D1', async () => {
    const database = createDatabase();
    const response = await request('/users/me/trusted-contacts', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ name: 'A', phone: '555-1234' }),
    });

    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "TrustedContact"'))).toBe(false);
  });

  it('rejects invalid provider conversion settings before creating a provider profile', async () => {
    const database = createDatabase();
    const response = await request('/users/me/provider', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ bio: 'Motorista', serviceAreaRadiusKm: 900 }),
    });

    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "Provider"'))).toBe(false);
  });

  it('returns a correlated service-unavailable error when D1 login reads are quota-limited', async () => {
    const env = makeEnv();
    const originalPrepare = env.DB.prepare.bind(env.DB);
    vi.spyOn(env.DB, 'prepare').mockImplementation((query) => {
      if (query.includes('SELECT * FROM "User"')) {
        throw new Error('D1_ERROR: exceeded daily row read limit');
      }
      return originalPrepare(query);
    });
    const errorLog = vi.spyOn(console, 'error').mockImplementation(() => undefined);
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/auth/login', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          email: 'private@example.com',
          password: 'not-a-real-password',
        }),
      }),
      env,
    );
    const payload = (await response.json()) as Record<string, string>;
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
    const result = (await response.json()) as Array<{
      id: string;
      distanceKm: number;
    }>;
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

  it('does not advertise Point when OAuth is missing even if a platform access token exists', async () => {
    const env = makeEnv();
    env.MERCADOPAGO_ONLINE_ACCESS_TOKEN = 'platform-access-token';

    const response = await request('/services/pricing-config', env);
    const config = (await response.json()) as { availablePaymentMethods: string[] };

    expect(response.status).toBe(200);
    expect(config.availablePaymentMethods).toContain('CASH');
    expect(config.availablePaymentMethods).not.toContain('MERCADOPAGO_CARD');
    expect(config.availablePaymentMethods).not.toContain('MERCADOPAGO_POINT');
  });

  it('uses the FlowaiCarteira online public key without mixing Point credentials', async () => {
    const env = makeEnv();
    env.MERCADOPAGO_ONLINE_ACCESS_TOKEN = 'online-access-token';
    env.MERCADOPAGO_ONLINE_PUBLIC_KEY = 'online-public-key';
    env.MERCADOPAGO_POINT_CLIENT_ID = 'point-client-id';
    env.MERCADOPAGO_POINT_CLIENT_SECRET = 'point-client-secret';

    const response = await request('/payments/public-config', env);

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      publicKey: 'online-public-key',
    });
  });

  it('keeps saved-card payments disabled while preserving Point machine payments', async () => {
    const env = makeEnv();
    Object.assign(env, {
      MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'online-access-token',
      MERCADOPAGO_ONLINE_PUBLIC_KEY: 'online-public-key',
      MERCADOPAGO_POINT_CLIENT_ID: 'point-client-id',
      MERCADOPAGO_POINT_CLIENT_SECRET: 'point-client-secret',
      MERCADOPAGO_POINT_REDIRECT_URI: 'https://worker.test/callback',
      MERCADOPAGO_POINT_WEBHOOK_URL: 'https://worker.test/webhook',
      MERCADOPAGO_POINT_WEBHOOK_SECRET: 'point-webhook-secret',
      MERCADOPAGO_ENCRYPTION_KEY: 'a'.repeat(64),
    });

    const response = await request('/services/pricing-config', env);
    const config = (await response.json()) as {
      availablePaymentMethods: string[];
    };

    expect(config.availablePaymentMethods).toContain('MERCADOPAGO_POINT');
    expect(config.availablePaymentMethods).not.toContain('MERCADOPAGO_CARD');
    expect(config.availablePaymentMethods).toContain('CASH');
  });

  it('saves a Mercado Pago test card with the APRO cardholder when the feature flag is enabled', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test', name: 'Passageiro Teste' },
    });
    let updatedCustomer: Record<string, unknown> | null = null;
    const mercadoPagoFetch = vi.fn(
      async (input: string | URL | Request, init?: RequestInit) => {
        const url = String(input);
        if (url === 'https://api.mercadopago.com/v1/customers') {
          return Response.json({ id: 'mp-customer-1' });
        }
        if (url.endsWith('/v1/customers/mp-customer-1')) {
          updatedCustomer = JSON.parse(String(init?.body)) as Record<
            string,
            unknown
          >;
          return Response.json({ id: 'mp-customer-1' });
        }
        if (url.endsWith('/v1/customers/mp-customer-1/cards')) {
          return Response.json({
            id: 'mp-card-1',
            last_four_digits: '3311',
            payment_method: { id: 'master' },
          });
        }
        throw new Error(`Unexpected Mercado Pago request: ${url}`);
      },
    );
    vi.stubGlobal('fetch', mercadoPagoFetch);
    const env = {
      ...makeEnv(database),
      MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
      MERCADOPAGO_ONLINE_PUBLIC_KEY: 'test-public-key',
      MERCADOPAGO_SAVED_CARD_ENABLED: 'true',
    };

    const response = await request('/payments/mercadopago-card/cards', env, {
      method: 'POST',
      headers: { 'Idempotency-Key': 'apro-card-test-1' },
      body: JSON.stringify({
        token: 'test-card-token-123',
        paymentMethodId: 'master',
        cardholderName: 'APRO',
        identificationNumber: '52998224725',
      }),
    });

    expect(response.status).toBe(201);
    expect(updatedCustomer).toEqual({
      first_name: 'APRO',
      identification: { type: 'CPF', number: '52998224725' },
    });
    expect(mercadoPagoFetch).toHaveBeenCalledTimes(3);
  });

  it('rejects saved-card registration while the feature flag is disabled', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test', name: 'Passageiro Teste' },
    });
    const mercadoPagoFetch = vi.fn();
    vi.stubGlobal('fetch', mercadoPagoFetch);
    const response = await request(
      '/payments/mercadopago-card/cards',
      {
        ...makeEnv(database),
        MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
        MERCADOPAGO_ONLINE_PUBLIC_KEY: 'test-public-key',
      },
      {
        method: 'POST',
        headers: { 'Idempotency-Key': 'disabled-card-test-1' },
        body: JSON.stringify({
          token: 'test-card-token-123',
          paymentMethodId: 'master',
          cardholderName: 'APRO',
          identificationNumber: '52998224725',
        }),
      },
    );

    expect(response.status).toBe(503);
    expect(mercadoPagoFetch).not.toHaveBeenCalled();
  });

  it('logs only safe Mercado Pago customer setup diagnostics when creation is rejected', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test', name: 'Passageiro Teste' },
    });
    vi.stubGlobal(
      'fetch',
      vi.fn(async () =>
        Response.json(
          {
            error: 'invalid_token',
            cause: [{ code: 'invalid_access_token', description: 'do not log this' }],
          },
          { status: 401 },
        ),
      ),
    );
    const logError = vi.spyOn(console, 'error').mockImplementation(() => {});
    try {
      const response = await request(
        '/payments/mercadopago-card/cards',
        {
          ...makeEnv(database),
          MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
          MERCADOPAGO_ONLINE_PUBLIC_KEY: 'test-public-key',
          MERCADOPAGO_SAVED_CARD_ENABLED: 'true',
        },
        {
          method: 'POST',
          headers: { 'Idempotency-Key': 'apro-card-failure-1' },
          body: JSON.stringify({
            token: 'test-card-token-123',
            paymentMethodId: 'master',
            cardholderName: 'APRO',
            identificationNumber: '52998224725',
          }),
        },
      );

      expect(response.status).toBe(502);
      expect(logError).toHaveBeenCalledWith(
        'Falha ao preparar carteira Mercado Pago',
        expect.stringContaining('HTTP 401, invalid_token, invalid_access_token'),
      );
      expect(logError).not.toHaveBeenCalledWith(
        expect.anything(),
        expect.stringContaining('do not log this'),
      );
    } finally {
      logError.mockRestore();
    }
  });

  it('does not use legacy generic OAuth secrets to configure Point', async () => {
    const env = makeEnv();
    Object.assign(env, {
      MERCADOPAGO_CLIENT_ID: 'online-client-id',
      MERCADOPAGO_CLIENT_SECRET: 'online-client-secret',
      MERCADOPAGO_REDIRECT_URI:
        'https://worker.test/api/v1/payments/mercadopago-point/provider/callback',
      MERCADOPAGO_WEBHOOK_URL:
        'https://worker.test/api/v1/payments/webhooks/mercadopago',
      MERCADOPAGO_WEBHOOK_SECRET: 'online-webhook-secret',
      MERCADOPAGO_ENCRYPTION_KEY: 'a'.repeat(64),
    });

    const response = await request('/services/pricing-config', env);
    const config = (await response.json()) as { availablePaymentMethods: string[] };

    expect(config.availablePaymentMethods).not.toContain('MERCADOPAGO_POINT');
  });

  it('rejects a Point webhook signature on the online payment webhook endpoint', async () => {
    const env = makeEnv();
    env.MERCADOPAGO_POINT_WEBHOOK_SECRET = 'point-webhook-secret';
    const dataId = 'point-order-1';
    const requestId = 'point-request-1';
    const timestamp = String(Math.floor(Date.now() / 1000));
    const manifest = `id:${dataId};request-id:${requestId};ts:${timestamp};`;
    const key = await webcrypto.subtle.importKey(
      'raw',
      new TextEncoder().encode(env.MERCADOPAGO_POINT_WEBHOOK_SECRET),
      { name: 'HMAC', hash: 'SHA-256' },
      false,
      ['sign'],
    );
    const signature = Buffer.from(
      await webcrypto.subtle.sign('HMAC', key, new TextEncoder().encode(manifest)),
    ).toString('hex');
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/payments/webhooks/mercadopago', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-request-id': requestId,
          'x-signature': `ts=${timestamp},v1=${signature}`,
        },
        body: JSON.stringify({ data: { id: dataId } }),
      }),
      env,
    );

    expect(response.status).toBe(401);
  });

  it('returns a signed, client-bound fare quote for the Point payment flow', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(
        async () =>
          new Response(
            JSON.stringify({
              code: 'Ok',
              routes: [{ distance: 2_000, duration: 300, geometry: 'encoded-route' }],
            }),
          ),
      ),
    );
    const env = makeEnv();
    env.MERCADOPAGO_POINT_CLIENT_ID = 'point-client';
    env.MERCADOPAGO_POINT_CLIENT_SECRET = 'point-secret';
    env.MERCADOPAGO_POINT_REDIRECT_URI = 'https://worker.test/api/v1/payments/mercadopago-point/provider/callback';
    env.MERCADOPAGO_POINT_WEBHOOK_URL = 'https://worker.test/api/v1/payments/webhooks/mercadopago/point';
    env.MERCADOPAGO_POINT_WEBHOOK_SECRET = 'webhook-secret';
    env.MERCADOPAGO_ENCRYPTION_KEY = 'a'.repeat(64);
    const response = await request(
      '/services/quote',
      env,
      {
        method: 'POST',
        body: JSON.stringify({
          category: 'carro',
          originAddress: 'Origem',
          originLat: -5.53,
          originLng: -47.47,
          destAddress: 'Destino',
          destLat: -5.54,
          destLng: -47.48,
          paymentMethod: 'MERCADOPAGO_POINT',
        }),
      },
    );

    expect(response.status).toBe(200);
    const quote = (await response.json()) as Record<string, unknown>;
    expect(quote).toMatchObject({
      baseFare: expect.any(Number),
      amount: expect.any(Number),
      distanceM: 2_000,
      durationS: 300,
    });
    expect(String(quote.fareQuoteToken).split('.')).toHaveLength(2);
    expect(quote.amount).toBeGreaterThanOrEqual(8);
  });

  it('blocks ride quotes and creation while the client has an active store order', async () => {
    const database = createDatabase({
      activeStoreOrder: { id: 'store-order-active', status: 'PREPARING' },
    });
    const env = makeEnv(database);
    const quoteResponse = await request('/services/quote', env, {
      method: 'POST',
      body: JSON.stringify({
        category: 'carro',
        originAddress: 'Origem',
        originLat: -5.53,
        originLng: -47.47,
        destAddress: 'Destino',
        destLat: -5.54,
        destLng: -47.48,
        paymentMethod: 'CASH',
      }),
    });
    expect(quoteResponse.status).toBe(409);
    expect(await quoteResponse.json()).toMatchObject({
      code: 'ACTIVE_STORE_ORDER',
    });

    const rideResponse = await request('/services', env, {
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
        paymentMethod: 'CASH',
        fareQuoteToken: 'quote-token',
      }),
    });
    expect(rideResponse.status).toBe(409);
    expect(await rideResponse.json()).toMatchObject({
      code: 'ACTIVE_STORE_ORDER',
    });
    expect(
      database.statements.filter((sql) =>
        sql.includes('SELECT "id" FROM "StoreOrder"'),
      ),
    ).toHaveLength(2);
  });

  it.each(['COMPLETED', 'CANCELLED'])(
    'allows a ride after a store order is %s',
    async (status) => {
      const database = createDatabase({
        activeStoreOrder: { id: 'store-order-finished', status },
      });
      const response = await request('/services', makeEnv(database), {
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
          paymentMethod: 'CASH',
          fareQuoteToken: 'quote-token',
        }),
      });

      expect(response.status).toBe(201);
    },
  );

  it('accepts Point as the ride payment method and creates the request for dispatch', async () => {
    const database = createDatabase();
    const env = makeEnv(database);
    env.MERCADOPAGO_POINT_CLIENT_ID = 'point-client';
    env.MERCADOPAGO_POINT_CLIENT_SECRET = 'point-secret';
    env.MERCADOPAGO_POINT_REDIRECT_URI = 'https://worker.test/api/v1/payments/mercadopago-point/provider/callback';
    env.MERCADOPAGO_POINT_WEBHOOK_URL = 'https://worker.test/api/v1/payments/webhooks/mercadopago/point';
    env.MERCADOPAGO_POINT_WEBHOOK_SECRET = 'webhook-secret';
    env.MERCADOPAGO_ENCRYPTION_KEY = 'a'.repeat(64);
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
        paymentMethod: 'MERCADOPAGO_POINT',
        pointTender: 'CREDIT',
        fareQuoteToken: 'quote-token',
      }),
    });

    expect(response.status).toBe(201);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "ServiceRequest"') && sql.includes('"paymentMethod"'))).toBe(true);
    expect(await response.json()).toMatchObject({
      paymentMethod: 'MERCADOPAGO_POINT',
      pointTender: 'CREDIT',
      status: 'PENDING',
    });
  });

  it('pre-authorizes a saved Pagar.me card before querying providers for dispatch', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test', name: 'Passageiro' },
      pagarmeCustomer: {
        externalCustomerId: 'cus_passenger',
        externalCardId: 'card_passenger',
      },
    });
    const pagarmeFetch = vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
      expect(String(input)).toBe('https://sdx-api.pagar.me/core/v5/orders');
      expect(new Headers(init?.headers).get('Idempotency-Key')).toMatch(/:authorization$/);
      const payload = JSON.parse(String(init?.body)) as Record<string, unknown>;
      expect(payload).toMatchObject({
        customer_id: 'cus_passenger',
        closed: true,
        items: [
          {
            amount: expect.any(Number),
            code: expect.any(String),
            quantity: 1,
          },
        ],
        payments: [
          {
            payment_method: 'credit_card',
            credit_card: {
              card_id: 'card_passenger',
              installments: 1,
              operation_type: 'pre_auth',
            },
          },
        ],
      });
      return Response.json({
        id: 'order-auth-1',
        charges: [
          {
            id: 'charge-auth-1',
            status: 'pending',
            last_transaction: { status: 'authorized_pending_capture' },
          },
        ],
      });
    });
    vi.stubGlobal('fetch', pagarmeFetch);
    const env = {
      ...makeEnv(database),
      PAGARME_SECRET_KEY: 'sk_test',
      PAGARME_PUBLIC_KEY: 'pk_test',
      PAGARME_PLATFORM_RECIPIENT_ID: 'rp_platform',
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
      }),
    });
    const result = (await response.json()) as Record<string, unknown>;
    const authorizationIndex = database.statements.findIndex((sql) => sql.startsWith('INSERT INTO "PaymentTransaction"'));
    const dispatchQueryIndex = database.statements.findIndex((sql) => sql.includes('SELECT p."id",p."userId"'));

    expect(response.status).toBe(201);
    expect(result).toMatchObject({
      status: 'PENDING',
      paymentStatus: 'AUTHORIZED',
    });
    expect(pagarmeFetch).toHaveBeenCalledOnce();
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
      }),
    });

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ id: 'ride-existing-1' });
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "ServiceRequest"'))).toBe(false);
  });

  it('does not dispatch a card ride when Pagar.me declines authorization', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test', name: 'Passageiro' },
      pagarmeCustomer: {
        externalCustomerId: 'cus_passenger',
        externalCardId: 'card_passenger',
      },
    });
    vi.stubGlobal(
      'fetch',
      vi.fn(async () =>
        Response.json({
          id: 'order-declined-1',
          charges: [
            {
              id: 'charge-declined-1',
              status: 'failed',
              last_transaction: { status: 'failed' },
            },
          ],
        }),
      ),
    );
    const env = {
      ...makeEnv(database),
      PAGARME_SECRET_KEY: 'sk_test',
      PAGARME_PUBLIC_KEY: 'pk_test',
      PAGARME_PLATFORM_RECIPIENT_ID: 'rp_platform',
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
      }),
    });

    expect(response.status).toBe(402);
    expect(await response.json()).toMatchObject({
      code: 'CARD_PREAUTHORIZATION_FAILED',
    });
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
        transactions: {
          payments: [{ status: 'processed', status_detail: 'accredited' }],
        },
      });
    });
    vi.stubGlobal('fetch', mercadoPagoFetch);
    const env = {
      ...makeEnv(database),
      MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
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
    expect(
      database.statements.some((sql) => sql.includes('deferredCardFareBalancePostedAt') && sql.startsWith('UPDATE "ServiceRequest"')),
    ).toBe(true);
    expect(database.statements.some((sql) => sql.includes('pendingCardFareBalance') && sql.startsWith('UPDATE "User"'))).toBe(true);
  });

  it('captures a Pagar.me authorization at the final fare and splits it between driver and platform', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-pagarme-1',
        clientId: 'test-user',
        providerId: 'provider-1',
        paymentGateway: 'PAGARME',
        status: 'COMPLETED',
        paymentMethod: 'CARD',
        paymentStatus: 'AUTHORIZED',
        finalAmount: 12,
        destLat: -5.54,
        destLng: -47.48,
      },
      paymentTransaction: {
        amount: 10,
        externalId: 'charge-auth-1',
        status: 'AUTHORIZED',
      },
      pagarmeRecipient: {
        externalRecipientId: 'rp_driver',
        status: 'active',
      },
    });
    const pagarmeFetch = vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
      expect(String(input)).toBe('https://sdx-api.pagar.me/core/v5/charges/charge-auth-1/capture');
      const body = JSON.parse(String(init?.body)) as {
        amount: number;
        split: Array<{ amount: number; recipient_id: string }>;
      };
      expect(body.amount).toBe(1_000);
      expect(body.split).toEqual([
        expect.objectContaining({ amount: 975, recipient_id: 'rp_driver' }),
        expect.objectContaining({ amount: 25, recipient_id: 'rp_platform' }),
      ]);
      return Response.json({ id: 'charge-auth-1', status: 'paid' });
    });
    vi.stubGlobal('fetch', pagarmeFetch);
    const env = {
      ...makeEnv(database),
      PAGARME_SECRET_KEY: 'sk_test',
      PAGARME_PLATFORM_RECIPIENT_ID: 'rp_platform',
    };

    const response = await request('/payments/checkout/ride-pagarme-1', env, {
      method: 'POST',
      body: JSON.stringify({}),
    });

    expect(response.status, await response.clone().text()).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      serviceId: 'ride-pagarme-1',
      amount: 10,
      paymentStatus: 'PAID',
    });
    expect(pagarmeFetch).toHaveBeenCalledOnce();
    expect(
      database.statements.some((sql) => sql.includes('deferredCardFareBalancePostedAt') && sql.startsWith('UPDATE "ServiceRequest"')),
    ).toBe(true);
  });

  it('saves only the tokenized Pagar.me card reference in D1', async () => {
    const database = createDatabase({
      client: { email: 'passenger@example.test', name: 'Passageiro' },
    });
    const pagarmeFetch = vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
      if (String(input) === 'https://sdx-api.pagar.me/core/v5/customers') {
        expect(JSON.parse(String(init?.body))).toMatchObject({
          email: 'passenger@example.test',
          name: 'Passageiro',
        });
        return Response.json({ id: 'cus_passenger' });
      }
      expect(String(input)).toBe('https://sdx-api.pagar.me/core/v5/customers/cus_passenger/cards');
      expect(JSON.parse(String(init?.body))).toEqual({ token: 'tok_pagarme_123' });
      return Response.json({
        id: 'card_pagarme_1',
        brand: 'Visa',
        last_four_digits: '4242',
      });
    });
    vi.stubGlobal('fetch', pagarmeFetch);
    const env = {
      ...makeEnv(database),
      PAGARME_SECRET_KEY: 'sk_test',
      PAGARME_PUBLIC_KEY: 'pk_test',
      PAGARME_PLATFORM_RECIPIENT_ID: 'rp_platform',
    };

    const response = await request(
      '/payments/pagarme/cards',
      env,
      {
        method: 'POST',
        headers: { 'Idempotency-Key': 'pagarme-card-test-1' },
        body: JSON.stringify({ token: 'tok_pagarme_123' }),
      },
    );

    expect(response.status).toBe(201);
    await expect(response.json()).resolves.toMatchObject({
      card: { id: 'card_pagarme_1', brand: 'Visa', last4: '4242' },
    });
    expect(pagarmeFetch).toHaveBeenCalledTimes(2);
    expect(JSON.stringify(database.runs)).not.toContain('tok_pagarme_123');
  });

  it('submits provider recipient data to Pagar.me and stores no personal or bank details', async () => {
    const database = createDatabase({ role: 'PROVIDER' });
    const pagarmeFetch = vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
      expect(String(input)).toBe('https://sdx-api.pagar.me/core/v5/recipients');
      const payload = JSON.parse(String(init?.body)) as {
        register_information: { document: string };
        default_bank_account: { account_number: string };
      };
      expect(payload.register_information.document).toBe('12345678901');
      expect(payload.default_bank_account.account_number).toBe('12345');
      return Response.json({ id: 'rp_driver', status: 'active' });
    });
    vi.stubGlobal('fetch', pagarmeFetch);
    const env = {
      ...makeEnv(database, undefined),
      PAGARME_SECRET_KEY: 'sk_test',
      PAGARME_PUBLIC_KEY: 'pk_test',
      PAGARME_PLATFORM_RECIPIENT_ID: 'rp_platform',
    };

    const response = await request(
      '/payments/pagarme/provider/recipient',
      env,
      {
        method: 'POST',
        body: JSON.stringify({
          name: 'Motorista',
          email: 'driver@example.test',
          cpf: '12345678901',
          birthdate: '1990-01-02',
          monthlyIncomeCents: 250000,
          occupation: 'Motorista',
          phoneDdd: '99',
          phoneNumber: '999999999',
          address: {
            street: 'Rua Central',
            number: '10',
            complement: '',
            neighborhood: 'Centro',
            city: 'Imperatriz',
            state: 'MA',
            zipCode: '65900000',
          },
          bankAccount: {
            holderName: 'Motorista',
            bankCode: '001',
            branchNumber: '1234',
            branchCheckDigit: '0',
            accountNumber: '12345',
            accountCheckDigit: '1',
            type: 'checking',
          },
          termsAccepted: true,
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(201);
    await expect(response.json()).resolves.toMatchObject({
      connected: true,
      status: 'active',
      transactable: true,
    });
    expect(pagarmeFetch).toHaveBeenCalledOnce();
    expect(JSON.stringify(database.runs)).not.toContain('12345678901');
    expect(JSON.stringify(database.runs)).not.toContain('12345');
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
      MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
    };

    const response = await request('/services/ride-card-cancelled/status', env, {
      method: 'POST',
      body: JSON.stringify({ status: 'CANCELLED' }),
    });

    expect(response.status).toBe(200);
    expect(mercadoPagoFetch).toHaveBeenCalledOnce();
    expect(
      database.statements.some(
        (sql) =>
      sql.startsWith('UPDATE "ServiceRequest"') &&
      sql.includes('"paymentStatus" IN (?,?)') &&
      sql.includes('"carriedCardFareBalance"=?'),
      ),
    ).toBe(true);
    expect(
      database.statements.some(
        (sql) =>
      sql.startsWith('UPDATE "User"') &&
      sql.includes('"pendingCardFareBalance"="pendingCardFareBalance"+?') &&
      sql.includes('changes()=1'),
      ),
    ).toBe(true);
  });

  it('does not submit provider verification until required assets exist', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
    });
    const response = await request('/verification/provider/submit', makeEnv(database), { method: 'POST' });
    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.startsWith('UPDATE "VerificationCase"'))).toBe(false);
  });

  it('replaces an existing asset when the provider uploads a newer file of the same type', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
    });
    const response = await request('/verification/provider/assets/presign', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        type: 'ID_FRONT',
        contentType: 'image/jpeg',
        sizeBytes: 2048,
      }),
    });
    expect(response.status).toBe(201);
    expect(database.statements.some((sql) => sql.includes('ON CONFLICT("caseId","type") DO UPDATE'))).toBe(true);
  });

  it('uses Workers AI analysis and records the query', async () => {
    const database = createDatabase();
    const ai = {
      run: vi.fn(async () => ({
        response: JSON.stringify({
          correctedQuery: 'farmácia',
          intent: 'busca_farmacia',
          category: 'health',
          suggestions: ['farmácia'],
          confidence: 0.9,
        }),
      })),
    } as unknown as Ai;
    const response = await request('/ai/analyze?q=farmacia', makeEnv(database, ai));
    expect(response.status).toBe(200);
    expect(ai.run).toHaveBeenCalledOnce();
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "SearchQueryLog"'))).toBe(true);
    expect(((await response.json()) as { category: string }).category).toBe('health');
  });

  it('persists learned terms when a search result is selected', async () => {
    const database = createDatabase();
    const response = await request('/learning/select', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        query: 'pizza perto',
        intent: 'busca_comida',
        label: 'Pizzaria Central',
      }),
    });
    expect(response.status).toBe(204);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "SearchIndexEntry"'))).toBe(true);
  });

  it('does not expose plate or exact location before a driver accepts', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        providerId: null,
        status: 'OFFERED',
        startPin: '1234',
      },
    });
    const response = await request('/services/ride-1', makeEnv(database));
    expect(response.status).toBe(200);
    const body = (await response.json()) as {
      notifiedDrivers: Array<Record<string, unknown>>;
    };
    expect(body.notifiedDrivers).toHaveLength(1);
    expect(body.notifiedDrivers[0]).not.toHaveProperty('vehiclePlate');
    expect(body.notifiedDrivers[0]).not.toHaveProperty('lat');
    expect(body.notifiedDrivers[0]).not.toHaveProperty('lng');
  });

  it('returns both live positions to the owning passenger and assigned driver only', async () => {
    const service = {
      id: 'ride-1',
      clientId: 'test-user',
      providerId: 'provider-1',
      status: 'ACCEPTED',
      startPin: '1234',
      originLat: -5.51,
      originLng: -47.45,
    };
    const provider = {
      id: 'provider-1',
      userId: 'driver-user',
      vehicleType: 'carro',
      vehicleModel: 'Onix',
      vehicleColor: 'Azul',
      vehiclePlate: 'ABC-1234',
      name: 'Motorista',
    };
    const database = createDatabase({
      service,
      provider,
      passengerLocation: {
        lat: -5.52,
        lng: -47.46,
        capturedAt: '2026-09-29T12:00:00.000Z',
      },
      driverLocation: {
        lat: -5.5,
        lng: -47.44,
        capturedAt: '2026-09-29T12:00:05.000Z',
      },
    });

    const clientResponse = await request('/services/ride-1', makeEnv(database));
    expect(clientResponse.status).toBe(200);
    const clientRide = (await clientResponse.json()) as Record<string, any>;
    expect(clientRide.assignedDriver).toMatchObject({
      lat: -5.5,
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
        lat: -5.52,
        lng: -47.46,
        capturedAt: '2026-09-29T12:00:00.000Z',
      },
      driverLocation: {
        lat: -5.5,
        lng: -47.44,
        capturedAt: '2026-09-29T12:00:05.000Z',
      },
    });
    const providerResponse = await request('/services/ride-1', makeEnv(providerDatabase), {}, 'PROVIDER');
    expect(providerResponse.status).toBe(200);
    const providerRide = (await providerResponse.json()) as Record<string, any>;
    expect(providerRide.passengerLocation).toMatchObject({
      lat: -5.52,
      lng: -47.46,
    });
    expect(providerRide.assignedDriver).toMatchObject({
      lat: -5.5,
      lng: -47.44,
    });
    expect(providerRide).not.toHaveProperty('startPin');

    const outsiderDatabase = createDatabase({
      role: 'PROVIDER',
      service: {
        ...service,
        clientId: 'client-user',
        providerId: 'another-provider',
      },
      provider: { ...provider, userId: 'someone-else' },
      providerUserId: 'someone-else',
    });
    const outsiderResponse = await request('/services/ride-1', makeEnv(outsiderDatabase), {}, 'PROVIDER');
    expect(outsiderResponse.status).toBe(404);
  });

  it('allows only the assigned provider to decline a pending offer', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      offer: {
        id: 'offer-1',
        serviceRequestId: 'ride-1',
        providerId: 'provider-1',
        status: 'PENDING',
        clientId: 'client-1',
      },
    });
    const response = await request('/services/offers/offer-1/decline', makeEnv(database), {
      method: 'POST',
    });

    expect(response.status).toBe(200);
    expect(database.statements.some((sql) => sql.startsWith('UPDATE "ServiceOffer" SET "status"=?'))).toBe(true);
  });

  it('rejects an expired dispatch offer instead of accepting it', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        status: 'PENDING',
        expiresAt: new Date(Date.now() - 60_000).toISOString(),
      },
      offer: {
        id: 'offer-1',
        serviceRequestId: 'ride-1',
        providerId: 'provider-1',
        status: 'PENDING',
        expiresAt: new Date(Date.now() - 60_000).toISOString(),
      },
    });
    const response = await request('/services/offers/offer-1/accept-provider', makeEnv(database), { method: 'POST' }, 'PROVIDER');

    expect(response.status).toBe(409);
    expect(await response.json()).toMatchObject({ error: 'Oferta expirada' });
    expect(database.statements.some((sql) => sql.startsWith('UPDATE "ServiceOffer" SET "status"=?'))).toBe(true);
    expect(database.statements.some((sql) => sql.includes('UPDATE "ServiceRequest" SET "status"=?,"providerId"=?'))).toBe(false);
  });

  it('requeues a provider-cancelled ride to another matching provider', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ACCEPTED',
        category: 'moto',
        originLat: -5.51,
        originLng: -47.45,
        driverStartLat: -5.52,
        driverStartLng: -47.46,
        driverMovedAt: null,
        driverAcceptedAt: '2026-09-30T10:00:00.000Z',
        suggestedPrice: 20,
        finalAmount: 20,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
      dispatchProviders: [{ id: 'provider-2', userId: 'next-driver', vehicleType: 'moto' }],
    });

    const response = await request(
      '/services/ride-1/status',
      makeEnv(database),
      {
      method: 'POST',
        body: JSON.stringify({
          status: 'CANCELLED',
          reason: 'Problema mecânico',
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      id: 'ride-1',
      status: 'OFFERED',
      providerId: null,
    });
    expect(database.statements.some((sql) => sql.includes('UPDATE "ServiceRequest"') && sql.includes('"providerId" = NULL'))).toBe(true);
    expect(
      database.statements.some(
        (sql) =>
          sql.includes('JOIN "ProviderLocation"') && sql.includes('"vehicleVerificationStatus"') && sql.includes('FROM "VerificationCase"'),
      ),
    ).toBe(true);
    expect(database.statements.some((sql) => sql.includes('SELECT "providerId" FROM "ServiceOffer"'))).toBe(true);
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "ServiceOffer"'))).toBe(true);
  });

  it('allows a provider to cancel before five minutes without charging the passenger', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        category: 'moto',
        originLat: -5.51,
        originLng: -47.45,
        driverStartLat: -5.51,
        driverStartLng: -47.45,
        waitingStartedAt: new Date().toISOString(),
        suggestedPrice: 20,
        finalAmount: 20,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
    });

    const response = await request(
      '/services/ride-1/status',
      makeEnv(database),
      {
      method: 'POST',
        body: JSON.stringify({
          status: 'CANCELLED',
          reason: 'Passageiro ausente',
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      id: 'ride-1',
      providerId: null,
    });
    expect(database.statements.some((sql) => sql.includes('"providerId" = NULL'))).toBe(true);
    expect(database.statements.some((sql) => sql.includes('pendingCancellationFee'))).toBe(false);
  });

  it('allows a provider to cancel after five minutes without charging the passenger', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        category: 'moto',
        originLat: -5.51,
        originLng: -47.45,
        driverStartLat: -5.51,
        driverStartLng: -47.45,
        waitingStartedAt: new Date(Date.now() - 6 * 60_000).toISOString(),
        suggestedPrice: 20,
        finalAmount: 20,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
      dispatchProviders: [{ id: 'provider-2', userId: 'next-driver', vehicleType: 'moto' }],
    });

    const response = await request(
      '/services/ride-1/status',
      makeEnv(database),
      {
      method: 'POST',
        body: JSON.stringify({
          status: 'CANCELLED',
          reason: 'Passageiro ausente',
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      id: 'ride-1',
      status: 'OFFERED',
      providerId: null,
    });
    expect(database.statements.some((sql) => sql.includes('pendingCancellationFee'))).toBe(false);
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "ServiceOffer"'))).toBe(true);
  });

  it('returns disabled blocks to admins only', async () => {
    const options = {
      layout: {
        id: 'layout-1',
        key: 'client_home',
        title: 'Home',
        version: 2,
        updatedAt: '2026-09-27',
      },
      homeBlocks: [
        {
          id: 'active',
          type: 'banner',
          order: 10,
          enabled: 1,
          title: 'Ativo',
          props: '{}',
          visibleWhen: '{}',
        },
        {
          id: 'disabled',
          type: 'banner',
          order: 20,
          enabled: 0,
          title: 'Desativado',
          props: '{}',
          visibleWhen: '{}',
        },
      ],
    };
    const adminDatabase = createDatabase({ ...options, role: 'ADMIN' });
    const adminResponse = await request('/layout/home?audience=CLIENT&includeDisabled=true', makeEnv(adminDatabase), {}, 'ADMIN');
    const adminLayout = (await adminResponse.json()) as {
      blocks: Array<{ id: string; enabled: boolean }>;
    };
    expect(adminLayout.blocks.map((block) => block.id)).toEqual(['active', 'disabled']);
    expect(adminLayout.blocks[1].enabled).toBe(false);

    const clientDatabase = createDatabase({ ...options, role: 'CLIENT' });
    const clientResponse = await request('/layout/home?audience=CLIENT&includeDisabled=true', makeEnv(clientDatabase));
    const clientLayout = (await clientResponse.json()) as {
      blocks: Array<{ id: string }>;
    };
    expect(clientLayout.blocks.map((block) => block.id)).toEqual(['active']);
  });

  it('allows visitors to load the published home layout without authentication', async () => {
    const database = createDatabase({
      homeLayouts: [
        {
          id: 'layout-client-home',
          key: 'client_home',
          title: 'Home do passageiro',
          version: 1,
          updatedAt: '2026-09-27T18:00:00.000Z',
        },
      ],
      homeBlocks: [
        {
          id: 'destination',
          type: 'destination',
          order: 10,
          enabled: 1,
          title: 'Para onde vamos?',
          props: '{}',
          visibleWhen: '{}',
        },
      ],
    });

    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/layout/home?audience=CLIENT'),
      makeEnv(database),
    );
    const layout = (await response.json()) as {
      key: string;
      blocks: Array<{ type: string }>;
    };

    expect(response.status).toBe(200);
    expect(layout.key).toBe('client_home');
    expect(layout.blocks.map((block) => block.type)).toEqual(['destination']);
  });

  it('selects the home layout by key instead of a newer screen layout for the same audience', async () => {
    const database = createDatabase({
      layout: {
        id: 'screen-notifications',
        key: 'client_notifications',
        title: 'Notificações',
        version: 1,
        updatedAt: '2026-09-27T19:36:17.000Z',
      },
      homeLayouts: [
        {
          id: 'layout-client-home',
          key: 'client_home',
          title: 'Home do passageiro',
          version: 1,
          updatedAt: '2026-09-27T18:00:00.000Z',
        },
      ],
      homeBlocks: [
        {
          id: 'destination',
          type: 'destination',
          order: 10,
          enabled: 1,
          title: 'Para onde vamos?',
          props: '{}',
          visibleWhen: '{}',
        },
        {
          id: 'route',
          type: 'route_summary',
          order: 20,
          enabled: 1,
          title: 'Resumo da rota',
          props: '{}',
          visibleWhen: '{}',
        },
      ],
    });
    const response = await request('/layout/home?audience=CLIENT', makeEnv(database));
    const layout = (await response.json()) as {
      key: string;
      blocks: Array<{ type: string }>;
    };

    expect(response.status).toBe(200);
    expect(layout.key).toBe('client_home');
    expect(layout.blocks.map((block) => block.type)).toEqual(['destination', 'route_summary']);
  });

  it('serves a complete passenger layout document stored in D1', async () => {
    const requiredSlots = [
      'map',
      'destination',
      'destination_search',
      'route_summary',
      'ride_options',
      'payment_selector',
      'ride_preferences',
      'ride_actions',
      'destination_panel',
      'notifications',
      'bottom_navigation',
    ];
    const document = {
      type: 'scroll_view',
      props: { padding: { bottom: 24 } },
      children: [{
        type: 'column',
        children: requiredSlots.map((name) => ({
          type: 'native_slot',
          props: { name },
        })),
      }],
    };
    const database = createDatabase({
      layout: {
        id: 'layout-client-home',
        key: 'client_home',
        title: 'Home do passageiro',
        version: 3,
        updatedAt: '2026-10-30T12:00:00.000Z',
        document: JSON.stringify(document),
      },
    });

    const response = await request(
      '/layout/home?audience=CLIENT',
      makeEnv(database),
    );
    const layout = (await response.json()) as {
      source: string;
      document: { type: string };
    };

    expect(response.status).toBe(200);
    expect(layout.source).toBe('db');
    expect(layout.document).toEqual(document);
  });

  it('serves the passenger ride chat layout document from D1', async () => {
    const document = {
      type: 'column',
      children: [
        'ride_chat_header',
        'ride_chat_messages',
        'ride_chat_composer',
      ].map((name) => ({
        type: 'native_slot',
        props: { name },
      })),
    };
    const database = createDatabase({
      role: 'CLIENT',
      layout: {
        id: 'sdui-screen-client_ride_chat',
        key: 'client_ride_chat',
        title: 'Chat da corrida',
        version: 1,
        updatedAt: '2026-11-07T00:00:00.000Z',
        document: JSON.stringify(document),
      },
    });

    const response = await request(
      '/layout/screen?key=client_ride_chat',
      makeEnv(database),
      undefined,
      'CLIENT',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      key: 'client_ride_chat',
      source: 'db',
      document,
    });
  });

  it('rejects invalid passenger layout JSON so the app can use its cache', async () => {
    const database = createDatabase({
      layout: {
        id: 'layout-client-home',
        key: 'client_home',
        title: 'Home do passageiro',
        version: 3,
        updatedAt: '2026-10-30T12:00:00.000Z',
        document: '{invalid',
      },
    });

    const response = await request(
      '/layout/home?audience=CLIENT',
      makeEnv(database),
    );

    expect(response.status).toBe(503);
    expect(await response.json()).toMatchObject({
      error: 'Layout temporariamente indisponível',
    });
  });

  it('rejects unknown native slots in passenger layout documents', async () => {
    const document = {
      type: 'native_slot',
      props: { name: 'execute_remote_code' },
    };
    const database = createDatabase({
      layout: {
        id: 'layout-client-home',
        key: 'client_home',
        title: 'Home do passageiro',
        version: 3,
        updatedAt: '2026-10-30T12:00:00.000Z',
        document: JSON.stringify(document),
      },
    });

    const response = await request(
      '/layout/home?audience=CLIENT',
      makeEnv(database),
    );

    expect(response.status).toBe(503);
  });

  it('allows admins to publish a generic screen layout', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request(
      '/layout/screen',
      makeEnv(database),
      {
      method: 'PUT',
      body: JSON.stringify({
          key: 'client_history',
          title: 'Histórico do passageiro',
          blocks: [
            {
              type: 'screen_title',
              order: 10,
              title: 'Perfil e veículo',
              enabled: true,
              props: {},
              visibleWhen: {},
            },
            {
              type: 'key_value',
              order: 20,
              title: 'Viagens',
              enabled: true,
              props: { value: '0', binding: 'history.count' },
              visibleWhen: {},
            },
          ],
      }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(200);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(true);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeBlock"'))).toBe(true);
  });

  it('serves a generic screen document stored in D1', async () => {
    const document = {
      type: 'column',
      children: [
        { type: 'text', props: { text: 'Perfil no D1' } },
        { type: 'native_slot', props: { name: 'native_content' } },
      ],
    };
    const database = createDatabase({
      layout: {
        id: 'layout-client-profile',
        key: 'client_profile',
        title: 'Perfil',
        version: 3,
        updatedAt: '2026-11-01T00:00:00.000Z',
        document: JSON.stringify(document),
      },
    });

    const response = await request(
      '/layout/screen?key=client_profile',
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      key: 'client_profile',
      source: 'db',
      document,
      blocks: [],
    });
  });

  it('publishes a generic screen document without legacy blocks', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request(
      '/layout/screen',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({
          key: 'client_profile',
          title: 'Perfil do passageiro',
          blocks: [],
          document: {
            type: 'column',
            children: [
              { type: 'text', props: { text: 'Perfil do passageiro' } },
              { type: 'native_slot', props: { name: 'native_content' } },
            ],
          },
        }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(200);
    expect(database.statements.some(
      (sql) => sql.includes('INSERT INTO "HomeLayout"') && sql.includes('"document"'),
    )).toBe(true);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeBlock"'))).toBe(false);
  });

  it('serves and publishes the registered native slots for passenger ride tracking', async () => {
    const document = {
      type: 'stack',
      props: { fit: 'expand' },
      children: [
        {
          type: 'positioned',
          props: { fill: true },
          visibleWhen: { trackingChatOpen: false },
          children: [
            {
              type: 'column',
              children: [
                {
                  type: 'expanded',
                  props: { flex: 3 },
                  children: [
                    { type: 'native_slot', props: { name: 'ride_map' } },
                  ],
                },
                {
                  type: 'expanded',
                  props: { flex: 7 },
                  children: [
                    {
                      type: 'scroll_view',
                      children: [
                        {
                          type: 'column',
                          children: [
                            {
                              type: 'native_slot',
                              props: { name: 'ride_pickup_photo' },
                              visibleWhen: { pickupPhotoVisible: true },
                            },
                            {
                              type: 'native_slot',
                              props: { name: 'ride_status_panel' },
                            },
                          ],
                        },
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        },
        {
          type: 'positioned',
          props: { fill: true },
          visibleWhen: { trackingChatOpen: true },
          children: [
            { type: 'native_slot', props: { name: 'ride_chat' } },
          ],
        },
      ],
    };
    const database = createDatabase({
      role: 'ADMIN',
      layout: {
        id: 'layout-client-ride-status',
        key: 'client_ride_status',
        title: 'Acompanhar corrida',
        version: 3,
        updatedAt: '2026-11-01T00:00:00.000Z',
        document: JSON.stringify(document),
      },
    });

    const response = await request(
      '/layout/screen?key=client_ride_status',
      makeEnv(database),
      undefined,
      'ADMIN',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      key: 'client_ride_status',
      source: 'db',
      document,
    });

    const publish = await request(
      '/layout/screen',
      makeEnv(createDatabase({ role: 'ADMIN' })),
      {
        method: 'PUT',
        body: JSON.stringify({
          key: 'client_ride_status',
          title: 'Acompanhar corrida',
          blocks: [],
          document,
        }),
      },
      'ADMIN',
    );
    expect(publish.status).toBe(200);
  });

  it('publishes a generic screen document for passenger rating', async () => {
    const document = {
      type: 'column',
      children: [{ type: 'native_slot', props: { name: 'native_content' } }],
    };
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request(
      '/layout/screen',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({
          key: 'client_rating',
          title: 'Avaliar corrida',
          blocks: [],
          document,
        }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(200);
    expect(
      database.statements.some(
        (sql) =>
          sql.startsWith('INSERT INTO "HomeLayout"') &&
          sql.includes('"document"'),
      ),
    ).toBe(true);
  });

  it('rejects unregistered ride tracking slots and missing required slots', async () => {
    const invalidDocuments = [
      {
        type: 'column',
        children: [
          { type: 'native_slot', props: { name: 'ride_map' } },
          { type: 'native_slot', props: { name: 'unknown_slot' } },
        ],
      },
      {
        type: 'native_slot',
        props: { name: 'ride_map' },
      },
    ];

    for (const document of invalidDocuments) {
      const database = createDatabase({ role: 'ADMIN' });
      const response = await request(
        '/layout/screen',
        makeEnv(database),
        {
          method: 'PUT',
          body: JSON.stringify({
            key: 'client_ride_status',
            title: 'Acompanhar corrida',
            blocks: [],
            document,
          }),
        },
        'ADMIN',
      );

      expect(response.status).toBe(400);
      expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
    }
  });

  it('rejects generic screen documents that omit or replace native content', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request(
      '/layout/screen',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({
          key: 'client_profile',
          title: 'Perfil do passageiro',
          blocks: [],
          document: {
            type: 'native_slot',
            props: { name: 'map' },
          },
        }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
  });

  it('allows store-specific blocks in the storefront layout', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request(
      '/layout/screen',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({
          key: 'storefront',
          title: 'Loja',
          blocks: [
            {
              type: 'store_hero',
              order: 10,
              title: 'Smille Foods',
              enabled: true,
              props: {},
              visibleWhen: {},
            },
          ],
        }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(200);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeBlock"'))).toBe(true);
  });

  it('rejects unregistered or malformed screen data bindings', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request(
      '/layout/screen',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({
          key: 'provider_profile',
          title: 'Perfil do motorista',
          blocks: [
            {
              type: 'text_block',
              order: 10,
              title: null,
              props: { text: 'Nome', binding: 'provider.name;evil()' },
              visibleWhen: {},
            },
          ],
        }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
  });

  it('rejects generic screen writes from non-admin users', async () => {
    const database = createDatabase({ role: 'CLIENT' });
    const response = await request('/layout/screen', makeEnv(database), {
      method: 'PUT',
      body: JSON.stringify({
        key: 'provider_profile',
        title: 'Perfil',
        blocks: [],
      }),
    });

    expect(response.status).toBe(403);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
  });

  it('rejects provider-only blocks in the passenger home layout', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const response = await request(
      '/layout/home',
      makeEnv(database),
      {
      method: 'PUT',
      body: JSON.stringify({
        key: 'client_home',
        title: 'Home do passageiro',
        audience: 'CLIENT',
        blocks: [{ type: 'offer_modal', order: 10, props: {}, visibleWhen: {} }],
      }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(400);
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
  });

  it('rejects unregistered screen keys and preserves secure native content', async () => {
    const unknownDatabase = createDatabase({ role: 'ADMIN' });
    const unknown = await request(
      '/layout/screen',
      makeEnv(unknownDatabase),
      {
      method: 'PUT',
        body: JSON.stringify({
          key: 'not_a_screen',
          title: 'Unknown',
          blocks: [{ type: 'screen_title', order: 10, props: {} }],
        }),
      },
      'ADMIN',
    );
    expect(unknown.status).toBe(400);

    const secureDatabase = createDatabase({ role: 'ADMIN' });
    const secure = await request(
      '/layout/screen',
      makeEnv(secureDatabase),
      {
      method: 'PUT',
        body: JSON.stringify({
          key: 'client_card_registration',
          title: 'Cartão',
          blocks: [{ type: 'screen_title', order: 10, props: {} }],
        }),
      },
      'ADMIN',
    );
    expect(secure.status).toBe(400);
    expect(secureDatabase.statements.some((sql) => sql.startsWith('INSERT INTO "HomeLayout"'))).toBe(false);
  });

  it('allows anonymous layout reads only for login and registration', async () => {
    const env = makeEnv();
    const publicResponse = await worker.fetch(new Request('https://worker.test/api/v1/layout/screen?key=login'), env);
    const privateResponse = await worker.fetch(new Request('https://worker.test/api/v1/layout/screen?key=client_profile'), env);

    expect(publicResponse.status).toBe(200);
    expect(await publicResponse.json()).toMatchObject({
      schemaVersion: 2,
      minAppVersion: '1.1.0',
      blocks: [{ type: 'screen_title' }, { type: 'native_content' }],
    });
    expect(privateResponse.status).toBe(401);
  });

  it('serves default app appearance publicly and validates audience', async () => {
    const env = makeEnv();
    const response = await worker.fetch(new Request('https://worker.test/api/v1/layout/appearance?audience=CLIENT'), env);
    const provider = await worker.fetch(new Request('https://worker.test/api/v1/layout/appearance?audience=PROVIDER'), env);
    const invalid = await worker.fetch(new Request('https://worker.test/api/v1/layout/appearance?audience=UNKNOWN'), env);

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      audience: 'CLIENT',
      version: 0,
      primary: '#4B67CA',
      background: '#FFFFFF',
      surface: '#FFFFFF',
      border: '#FFFFFF',
      cardRadius: 22,
    });
    await expect(provider.json()).resolves.toMatchObject({
      audience: 'PROVIDER',
      primary: '#000000',
      background: '#FFFFFF',
      surface: '#FFFFFF',
      border: '#FFFFFF',
    });
    expect(invalid.status).toBe(400);
  });

  it('normalizes legacy appearance palette colors from stored settings', async () => {
    const legacyConfig = {
      primary: '#6C06A3',
      background: '#F8F4F0',
      surface: '#DEDBD7',
      text: '#111111',
      muted: '#6B6B6B',
      border: '#DEDBD7',
      buttonRadius: 14,
      cardRadius: 22,
      inputRadius: 14,
      buttonHeight: 52,
    };
    const env = makeEnv(
      createDatabase({
        appearance: {
          config: JSON.stringify(legacyConfig),
          version: 4,
        },
      }),
    );
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/layout/appearance?audience=CLIENT'),
      env,
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      version: 4,
      primary: '#4B67CA',
      background: '#FFFFFF',
      surface: '#FFFFFF',
      border: '#FFFFFF',
    });
  });

  it('publishes validated appearance changes only for administrators', async () => {
    const initialConfig = {
      primary: '#000000',
      background: '#FFFFFF',
      surface: '#FFFFFF',
      text: '#111111',
      muted: '#6B6B6B',
      border: '#E2E2E2',
      buttonRadius: 14,
      cardRadius: 22,
      inputRadius: 14,
      buttonHeight: 52,
    };
    const database = createDatabase({
      role: 'ADMIN',
      appearance: {
        config: JSON.stringify(initialConfig),
        version: 1,
      },
    });
    const env = makeEnv(database);
    const invalid = await request(
      '/layout/appearance',
      env,
      {
        method: 'PUT',
        body: JSON.stringify({
          audience: 'CLIENT',
          version: 1,
          ...initialConfig,
          primary: 'not-a-color',
        }),
      },
      'ADMIN',
    );
    const published = await request(
      '/layout/appearance',
      env,
      {
        method: 'PUT',
        body: JSON.stringify({
          audience: 'CLIENT',
          version: 1,
          ...initialConfig,
          primary: '#000000',
          buttonHeight: 60,
        }),
      },
      'ADMIN',
    );
    const forbidden = await request(
      '/layout/appearance',
      makeEnv(
        createDatabase({
          role: 'CLIENT',
          appearance: {
            config: JSON.stringify(initialConfig),
            version: 1,
          },
        }),
      ),
      {
        method: 'PUT',
        body: JSON.stringify({
          audience: 'CLIENT',
          version: 2,
          ...initialConfig,
        }),
      },
      'CLIENT',
    );

    expect(invalid.status).toBe(400);
    expect(published.status).toBe(200);
    await expect(published.json()).resolves.toMatchObject({
      audience: 'CLIENT',
      version: 2,
      primary: '#000000',
      buttonHeight: 60,
    });
    expect(forbidden.status).toBe(403);
  });

  it('serves published public-screen layouts anonymously and exposes disabled blocks only to admins', async () => {
    const database = createDatabase({
      role: 'ADMIN',
      layout: {
        id: 'layout-login',
        key: 'login',
        title: 'Login personalizado',
        version: 4,
        updatedAt: '2026-09-27T00:00:00.000Z',
      },
      homeBlocks: [
        {
          id: 'active',
          type: 'screen_title',
          order: 10,
          enabled: 1,
          title: 'Entrar',
          props: '{}',
          visibleWhen: '{}',
        },
        {
          id: 'disabled',
          type: 'banner',
          order: 20,
          enabled: 0,
          title: 'Aviso oculto',
          props: '{}',
          visibleWhen: '{}',
        },
      ],
    });
    const env = makeEnv(database);
    const clientEnv = makeEnv(
      createDatabase({
      role: 'CLIENT',
      layout: {
          id: 'layout-login',
          key: 'login',
          title: 'Login personalizado',
          version: 4,
        updatedAt: '2026-09-27T00:00:00.000Z',
      },
      homeBlocks: [
          {
            id: 'active',
            type: 'screen_title',
            order: 10,
            enabled: 1,
            title: 'Entrar',
            props: '{}',
            visibleWhen: '{}',
          },
          {
            id: 'disabled',
            type: 'banner',
            order: 20,
            enabled: 0,
            title: 'Aviso oculto',
            props: '{}',
            visibleWhen: '{}',
          },
      ],
      }),
    );
    const anonymous = await worker.fetch(new Request('https://worker.test/api/v1/layout/screen?key=login'), env);
    const admin = await request('/layout/screen?key=login&includeDisabled=true', env, {}, 'ADMIN');
    const client = await request('/layout/screen?key=login&includeDisabled=true', clientEnv, {}, 'CLIENT');

    expect(anonymous.status).toBe(200);
    expect(await anonymous.json()).toMatchObject({
      key: 'login',
      title: 'Login personalizado',
      version: 4,
      source: 'db',
      blocks: [{ id: 'active', title: 'Entrar' }],
    });
    expect(
      (
        (await admin.json()) as {
          blocks: Array<{ id: string; enabled: boolean }>;
        }
      ).blocks,
    ).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ id: 'active', enabled: true }),
        expect.objectContaining({ id: 'disabled', enabled: false }),
      ]),
    );
    expect(((await client.json()) as { blocks: Array<{ id: string }> }).blocks.map(({ id }) => id)).toEqual(['active']);
  });

  it('lets only the assigned driver confirm a cash payment during an active ride', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 10,
      },
    });

    const env = makeEnv(database);
    const response = await request(
      '/services/ride-1/payment',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ method: 'CASH', cashTendered: 20 }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      serviceId: 'ride-1',
      paymentStatus: 'PAID',
      cashTendered: 20,
      changeDue: 10,
    });
    expect(
      database.runs.some(
        ({ sql }) =>
          sql.includes('UPDATE "ServiceRequest"') &&
          sql.includes('"paymentStatus" = ?') &&
          sql.includes('"status" IN (?,?)') &&
          sql.includes('"paymentStatus" = ?'),
      ),
    ).toBe(true);

    const completed = await request(
      '/services/ride-1/status',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ status: 'COMPLETED' }),
      },
      'PROVIDER',
    );

    expect(completed.status).toBe(200);
    await expect(completed.json()).resolves.toMatchObject({
      status: 'COMPLETED',
      paymentStatus: 'PAID',
    });
  });

  it('does not complete a cash ride until the driver confirms payment', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 10,
      },
    });

    const response = await request(
      '/services/ride-1/status',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({ status: 'COMPLETED' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'PAYMENT_REQUIRED_BEFORE_COMPLETE',
    });
    expect(database.runs).toHaveLength(0);
  });

  it('rejects cash payments that do not cover the ride fare', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 10,
      },
    });

    const response = await request(
      '/services/ride-1/payment',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({ method: 'CASH', cashTendered: 9 }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(400);
    await expect(response.json()).resolves.toMatchObject({
      error: 'O valor recebido não cobre o preço da corrida',
    });
    expect(database.runs).toHaveLength(0);
  });

  it('does not allow an unassigned driver to confirm another driver cash payment', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-2', userId: 'test-user' },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 10,
      },
    });

    const response = await request(
      '/services/ride-1/payment',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({ method: 'CASH', cashTendered: 10 }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(403);
    expect(database.runs).toHaveLength(0);
  });
});
import { isD1QuotaError } from './worker';

describe('isD1QuotaError', () => {
  it('reconhece o limite diario de row reads do D1 free tier', () => {
    expect(
      isD1QuotaError("Cloudflare recusou a query: HTTP 400 [7500] Your account has exceeded D1's free tier daily row read limit."),
    ).toBe(true);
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
