import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { webcrypto } from 'node:crypto';
import bcrypt from 'bcryptjs';
vi.mock('./rideRoom', () => ({ RideRoom: class {} }));
const awsLivenessMocks = vi.hoisted(() => ({
  livenessConfigured: vi.fn(),
  livenessCredentialsConfigured: vi.fn(),
  createLivenessSession: vi.fn(),
  getLivenessResult: vi.fn(),
  getTemporaryLivenessCredentials: vi.fn(),
}));
vi.mock('./awsLivenessWorker', () => awsLivenessMocks);
import worker, { type Env } from './worker';
import { mercadoPagoSignatureManifest } from './lib/mercadoPagoSignature';
import { DEFAULT_RIDE_CANCELLATION_POLICY } from './lib/rideCancellationPolicy';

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
    userRoles?: Record<string, string>;
    client?: { email: string | null; name?: string };
    mercadoPagoCustomer?: Record<string, unknown> | null;
    paymentTransaction?: Record<string, unknown> | null;
    mercadoPagoCard?: Record<string, unknown> | null;
    pagarmeCustomer?: Record<string, unknown> | null;
    pagarmeRecipient?: Record<string, unknown> | null;
    verification?: Record<string, unknown> | null;
    verificationAssets?: Array<Record<string, unknown>>;
    service?: Record<string, unknown> | null;
    cancellationProposal?: Record<string, unknown> | null;
    provider?: Record<string, unknown> | null;
    providerUserId?: string;
    deliveryCourierProfile?: Record<string, unknown> | null;
    deliveryAssignment?: Record<string, unknown> | null;
    deliveryDriverEarnings?: Record<string, unknown> | null;
    deliveryInvitations?: Array<Record<string, unknown>>;
    providerLocation?: Record<string, unknown> | null;
    providerServices?: Array<Record<string, unknown>>;
    trustedContacts?: Array<Record<string, unknown>>;
    clientServices?: Array<Record<string, unknown>>;
    history?: Array<Record<string, unknown>>;
    historyDetail?: Record<string, unknown> | null;
    earningOffers?: Array<Record<string, unknown>>;
    earningSummary?: Record<string, number>;
    rideLocations?: Array<Record<string, unknown>>;
    rideChatMessages?: Array<Record<string, unknown>>;
    rideDebtAmountCents?: number;
    rideCancellationPolicyScopes?: Array<Record<string, unknown>>;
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
    foodPlace?: Record<string, unknown> | null;
    publicStore?: Record<string, unknown> | null;
    publicDiningTable?: Record<string, unknown> | null;
    publicProductImageUrl?: string;
    publicProductMediaUrl?: string;
    publicProductMediaObjectKey?: string;
    importedPlaces?: Array<Record<string, unknown>>;
    medicine?: Record<string, unknown> | null;
    pharmacies?: Array<Record<string, unknown>>;
    pharmacyStocks?: Array<Record<string, unknown>>;
    importedPlaceCount?: number;
    importedPlaceCategories?: Array<{ category: string; count: number }>;
    searchIndexEntries?: Array<{ term: string; intent: string; weight: number; hits: number }>;
    appAsset?: { objectKey: string; contentType: string } | null;
    appRouteLinks?: Array<Record<string, unknown>>;
    accountDeletionUser?: { passwordHash: string; providerId: string | null } | null;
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
  let cancellationProposalState = options.cancellationProposal
    ? { ...options.cancellationProposal }
    : null;
  let paymentTransactionState = options.paymentTransaction ? { ...options.paymentTransaction } : null;
  let canonicalPointPayment: Record<string, unknown> | null = null;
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
          if (
            sql.includes('COUNT(*) AS "completedTrips"') &&
            sql.includes('FROM "ServiceOffer" so')
          ) {
            return options.earningSummary ?? {
              completedTrips: 0,
              paidCents: 0,
              pendingCents: 0,
              todayCompletedTrips: 0,
              todayNetCents: 0,
              todayReceivedCents: 0,
            };
          }
          if (sql.includes('FROM "User" u LEFT JOIN "Provider" p')) {
            return options.accountDeletionUser ?? null;
          }
          if (sql.includes('FROM "AppRouteLink" WHERE "key"=?')) {
            return options.appRouteLinks?.find(
              (link) => link.key === statement.boundValues[0],
            ) ?? null;
          }
          if (sql.includes('COUNT(*) AS total FROM "ImportedPlace"')) {
            return { total: options.importedPlaceCount ?? places.length };
          }
          if (sql.includes('FROM "AppAsset"') && sql.includes('WHERE "key"=?')) {
            return options.appAsset ?? null;
          }
          if (sql.includes('FROM "PointPayment"')) return canonicalPointPayment;
          if (sql.includes('FROM "RideCancellationPolicy"')) return { ...DEFAULT_RIDE_CANCELLATION_POLICY };
          if (sql.includes('FROM "RideCancellationProposal"')) {
            const requiredStatus = sql.match(/"status"='([^']+)'/)?.[1];
            if (
              requiredStatus &&
              cancellationProposalState?.status !== requiredStatus
            ) {
              return null;
            }
            if (
              sql.includes(`"requestType"='EARLY_DROPOFF'`) &&
              cancellationProposalState?.requestType !== 'EARLY_DROPOFF'
            ) {
              return null;
            }
            if (
              sql.includes(`"status"='REFUND_PENDING'`) &&
              cancellationProposalState?.status !== 'REFUND_PENDING'
            ) {
              return null;
            }
            if (
              sql.includes('"status" IN') &&
              ![
                'PENDING',
                'ACCEPTING',
                'REFUND_REQUESTING',
                'REFUND_PENDING',
                'CASH_RETURN_PENDING',
                'CASH_RETURNED',
                'PROVIDER_APPROVAL_PENDING',
                'FARE_CONFIRMATION_PENDING',
                'DRIVER_RECEIPT_PENDING',
                'GATEWAY_PAYMENT_PENDING',
              ].includes(String(cancellationProposalState?.status))
            ) {
              return null;
            }
            return cancellationProposalState;
          }
          if (
            sql.includes('FROM "RideFinancialLedger" l') &&
            sql.includes('AS "amountCents"')
          ) {
            return { amountCents: options.rideDebtAmountCents ?? 0 };
          }
          if (sql.includes('FROM "RideFinancialLedger"') && sql.includes('SUM("amountCents")')) return { amountCents: 0 };
          if (sql.includes('FROM "ServiceRequest" s JOIN "Provider" p') && sql.includes('providerUserId')) {
            return serviceState
              ? {
                  ...serviceState,
                  providerId: serviceState.providerId ?? 'provider-1',
                  providerUserId: options.providerUserId ?? options.provider?.userId ?? 'provider-user-1',
                  cancellationPolicySnapshot: serviceState.cancellationPolicySnapshot ?? null,
                }
              : null;
          }
          if (sql.includes('SELECT 1 FROM "Store" WHERE "logoImage"=?')) {
            return options.publicStore?.logoImage === statement.boundValues[0] ||
                options.publicProductImageUrl === statement.boundValues[0]
              ? { id: options.publicStore?.id ?? 'store-1' }
              : null;
          }
          if (sql.includes('SELECT "objectKey" FROM "StoreProductMedia" WHERE "url"=?')) {
            return options.publicProductMediaUrl === statement.boundValues[0]
              ? {
                  objectKey:
                    options.publicProductMediaObjectKey ??
                    'store-media/public-media',
                }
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
          if (
            sql.includes('FROM "ImportedPlace" WHERE "id"=?') &&
            sql.includes('"active"=1')
          ) {
            const place = options.foodPlace;
            return place
              ? {
                  id: place.id,
                  name: place.name,
                  address: place.address,
                  neighborhood: place.neighborhood,
                  zipCode: place.postcode,
                  category: place.category,
                  phone: place.phone,
                  whatsapp: place.whatsapp,
                  website: place.website,
                  instagram: place.instagram,
                  openingHours: place.openingHours,
                  sourceUrl: place.source,
                  active: place.active,
                }
              : null;
          }
          if (sql.includes('FROM "Medicine"') && sql.includes('"id"=?')) {
            return options.medicine ?? null;
          }
          if (sql.includes('FROM "Pharmacy"') && sql.includes('"id"=?')) {
            return options.pharmacies?.find(
              (pharmacy) => pharmacy.id === statement.boundValues[0],
            ) ?? null;
          }
          if (sql.includes('FROM "StoreDiningTable" t')) {
            return options.publicDiningTable ?? null;
          }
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
            return {
              role: options.userRoles?.[String(statement.boundValues[0])] ?? role,
              active: 1,
              sessionVersion,
            };
          }
          if (sql.includes('SELECT "role","active" FROM "User"')) {
            return {
              role: options.userRoles?.[String(statement.boundValues[0])] ?? role,
              active: 1,
            };
          }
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
          if (
            (sql.includes('FROM "VerificationAsset" a') &&
              sql.includes('JOIN "VerificationCase" c')) ||
            (sql.includes('SELECT a."id","s3Key"') &&
              sql.includes('JOIN "VerificationAsset" a'))
          ) {
            const assetId = String(
              sql.includes('FROM "VerificationAsset" a')
                ? statement.boundValues[0]
                : statement.boundValues[1],
            );
            return options.verificationAssets?.find(
              (asset) => asset.id === assetId || asset.type === assetId,
            ) ?? null;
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
          if (sql.includes('FROM "Provider" WHERE "id"=?')) {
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
          if (sql.includes('FROM "RideChatMessage"')) {
            const senderIds = statement.boundValues.slice(1, -1);
            const automatedEvent = sql.includes('"automatedEvent"=?')
              ? statement.boundValues[2]
              : null;
            return options.rideChatMessages?.find(
              (message) =>
                senderIds.includes(message.senderUserId) &&
                (automatedEvent === null ||
                  message.automatedEvent === automatedEvent) &&
                String(message.createdAt) > String(statement.boundValues.at(-1)),
            ) ?? null;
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
          if (
            sql.includes('FROM "ServiceRequest"') &&
            sql.includes('WHERE "clientId"=? AND "idempotencyKey"=?')
          ) {
            return serviceState?.clientId === statement.boundValues[0] &&
                serviceState?.idempotencyKey === statement.boundValues[1]
              ? { ...serviceState }
              : null;
          }
          if (sql.includes('FROM "ServiceRequest" sr') && sql.includes('"providerUserId"')) {
            return serviceState
              ? {
                  ...serviceState,
                  providerUserId: options.providerUserId ?? options.provider?.userId ?? null,
                  providerName: options.provider?.name ?? null,
                }
              : null;
          }
          if (sql.includes('FROM "Provider" WHERE "userId"')) {
            return options.provider ? { id: options.provider.id } : { id: 'provider-1' };
          }
          if (
            sql.includes('FROM "ServiceRequest" sr') &&
            sql.includes('JOIN "Provider" p') &&
            sql.includes('"pinVerifiedAt"')
          ) {
            return options.historyDetail ?? null;
          }
          if (sql.includes('FROM "ServiceRequest" s JOIN "User"') || sql.includes('FROM "ServiceRequest" sr JOIN "User"')) {
            return serviceState ? { ...serviceState, clientEmail: options.client?.email ?? null } : null;
          }
          if (sql.includes('FROM "ServiceRequest"')) return serviceState ? { ...serviceState } : null;
          return null;
        },
        async all() {
          if (sql.includes('FROM "RideCancellationPolicyScope"')) {
            return { results: options.rideCancellationPolicyScopes ?? [] };
          }
          if (sql.includes('FROM "AppRouteLink"')) {
            return { results: options.appRouteLinks ?? [] };
          }
          if (
            sql.toLowerCase().includes('count(*) as') &&
            sql.includes('FROM "ImportedPlace"') &&
            sql.includes('GROUP BY "category"')
          ) {
            return {
              results: options.importedPlaceCategories ?? [
                { category: 'restaurant', count: places.length },
              ],
            };
          }
          if (sql.includes('FROM "SearchIndexEntry"')) {
            const entries = options.searchIndexEntries ?? [];
            return {
              results: sql.includes('WHERE "term" IN')
                ? entries.filter((entry) => statement.boundValues.includes(entry.term))
                : entries,
            };
          }
          if (
            sql.includes('FROM "StoreDeliveryInvitation" i') &&
            sql.includes('JOIN "ImportedPlace" p')
          ) {
            return { results: options.deliveryInvitations ?? [] };
          }
          if (sql.includes('FROM "User"') && sql.includes('"fcmToken" IS NOT NULL')) {
            return { results: options.pushRecipients ?? [] };
          }
          if (sql.includes('FROM "ImportedPlace"')) {
            return { results: options.importedPlaces ?? places };
          }
          if (sql.includes('FROM "PharmacyStock"')) {
            return { results: options.pharmacyStocks ?? [] };
          }
          if (sql.includes('FROM "Pharmacy"')) {
            return { results: options.pharmacies ?? [] };
          }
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
          if (sql.includes('FROM "RideChatMessage"')) {
            return { results: options.rideChatMessages ?? [] };
          }
          if (sql.includes('FROM "RideLocation"')) {
            return { results: options.rideLocations ?? [] };
          }
          if (sql.includes('FROM "ServiceRequest" sr') && sql.includes('_acceptedOfferPrice')) {
            return { results: options.history ?? [] };
          }
          if (sql.includes('FROM "ServiceRequest"') && sql.includes('WHERE "clientId"=?')) {
            return { results: options.clientServices ?? [] };
          }
          if (sql.includes('FROM "HomeBlock"')) {
            const blocks = options.homeBlocks ?? [];
            return {
              results: sql.includes('"enabled"=1') ? blocks.filter((block) => block.enabled === 1) : blocks,
            };
          }
          if (sql.includes('FROM "VerificationAsset"')) {
            return { results: options.verificationAssets ?? [] };
          }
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
                  avatarUrl: options.provider?.avatarUrl ?? null,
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
          if (sql.startsWith('INSERT INTO "RideCancellationProposal"')) {
            const values = statement.boundValues;
            cancellationProposalState = {
              id: values[0],
              serviceRequestId: serviceState?.id,
              providerId: serviceState?.providerId ?? 'provider-1',
              clientId: serviceState?.clientId,
              status: sql.match(/s\."clientId",'([^']+)'/)?.[1] ?? 'PENDING',
              reason: values[1],
              amountCents: values[2],
              requestType: sql.includes("'EARLY_DROPOFF'")
                ? 'EARLY_DROPOFF'
                : sql.includes("'DRIVER_FARE_CANCELLATION'")
                  ? 'DRIVER_FARE_CANCELLATION'
                  : 'DRIVER_CANCELLATION',
              createdAt: values[3],
              updatedAt: values[4],
            };
          }
          if (sql.startsWith('UPDATE "RideCancellationProposal"') && cancellationProposalState) {
            const values = statement.boundValues;
            const literalStatus = sql.match(/SET "status"='([^']+)'/)?.[1];
            const nextStatus = literalStatus ?? String(values[0]);
            cancellationProposalState.status = nextStatus;
            if (nextStatus === 'DECLINED') {
              cancellationProposalState.updatedAt = values[1];
            } else if (nextStatus === 'CASH_RETURN_PENDING') {
              cancellationProposalState.amountCents = values[0];
              cancellationProposalState.acceptedAt = values[1];
              cancellationProposalState.updatedAt = values[2];
            } else if (nextStatus === 'CASH_RETURNED') {
              cancellationProposalState.cashReturnedAt = values[0];
              cancellationProposalState.updatedAt = values[1];
            } else if (nextStatus === 'CANCELLED') {
              cancellationProposalState.updatedAt = values[2];
              if (values[0] === 'CASH_RETURNED') {
                cancellationProposalState.cashConfirmedAt = values[1];
              }
            }
          }
          if (sql.startsWith('INSERT INTO "PaymentTransaction"')) {
            const values = statement.boundValues;
            paymentTransactionState = {
              id: values[0],
              serviceRequestId: values[1],
              method: sql.includes("SELECT ?,?, ?,'PAID'")
                ? values[2]
                : values[2],
              status: sql.includes("SELECT ?,?, ?,'PAID'")
                ? 'PAID'
                : values[3],
              amount: values[sql.includes("SELECT ?,?, ?,'PAID'") ? 3 : 4],
              idempotencyKey: values[sql.includes("SELECT ?,?, ?,'PAID'") ? 4 : 5],
              providerPayload: values[sql.includes("SELECT ?,?, ?,'PAID'") ? 5 : 6],
              createdAt: values[sql.includes("SELECT ?,?, ?,'PAID'") ? 6 : 7],
              updatedAt: values[sql.includes("SELECT ?,?, ?,'PAID'") ? 7 : 8],
              externalId: null,
            };
          }
          if (sql.startsWith('INSERT INTO "PointPayment"')) {
            const values = statement.boundValues;
            canonicalPointPayment = {
              id: values[0],
              ownerType: values[1],
              ownerId: values[2],
              source: values[3],
              referenceId: values[4],
              payerId: values[5],
              destinationAccountId: values[6],
              terminalId: values[7],
              totalAmountCents: values[8],
              currency: values[9],
              platformFeeCents: values[10],
              receiverAmountCents: values[11],
              pointTender: values[12],
              description: values[13],
              idempotencyScope: values[14],
              idempotencyKey: values[15],
              providerIdempotencyKey: values[16],
              providerOrderId: values[17],
              status: values[18],
              paidAt: values[19],
              createdAt: values[20],
              updatedAt: values[21],
            };
          }
          if (sql.startsWith('UPDATE "PointPayment"') && canonicalPointPayment) {
            const values = statement.boundValues;
            if (sql.includes('"providerOrderId"=COALESCE')) {
              canonicalPointPayment.providerOrderId = values[0];
              canonicalPointPayment.status = values[1];
              canonicalPointPayment.paidAt = values[2];
              canonicalPointPayment.updatedAt = values[3];
            } else {
              canonicalPointPayment.status = values[0];
              canonicalPointPayment.paidAt = values[1];
              canonicalPointPayment.updatedAt = values[2];
            }
          }
          if (sql.startsWith('UPDATE "PaymentTransaction"')) {
            const values = statement.boundValues;
            if (sql.includes('SET "externalId"=?')) {
              Object.assign(paymentTransactionState ?? {}, {
                externalId: values[0],
                status: values[1],
                providerPayload: values[2],
              });
            } else if (sql.includes(`SET "status"='REFUNDED'`)) {
              Object.assign(paymentTransactionState ?? {}, {
                status: 'REFUNDED',
                updatedAt: values[0],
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
            if (serviceState && sql.includes('UPDATE "ServiceRequest" SET "pointCashFallbackStatus"')) {
              const values = statement.boundValues;
              if (sql.includes("SET \"pointCashFallbackStatus\"='PROCESSING'")) {
                serviceState.pointCashFallbackStatus = 'PROCESSING';
                serviceState.pointCashFallbackRespondedAt = values[0];
              } else if (sql.includes("SET \"pointCashFallbackStatus\"='ACCEPTED'")) {
                serviceState.paymentMethod = 'CASH';
                serviceState.paymentGateway = null;
                serviceState.paymentStatus = 'PENDING';
                serviceState.paidAt = null;
                serviceState.paymentExternalId = null;
                serviceState.pointCashFallbackStatus = 'ACCEPTED';
                serviceState.pointCashFallbackRespondedAt = values[0];
              } else {
                serviceState.pointCashFallbackStatus = values[0];
                if (values[0] === 'REQUESTED') {
                  serviceState.pointCashFallbackRequestedAt = values[1];
                  serviceState.pointCashFallbackRespondedAt = null;
                } else {
                  serviceState.pointCashFallbackRespondedAt = values[1];
                }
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
          if (serviceState && sql.includes(`UPDATE "ServiceRequest" SET "status"='CANCELLED'`)) {
            serviceState.status = 'CANCELLED';
            serviceState.cancelledBy = statement.boundValues[0];
            serviceState.cancellationReason = statement.boundValues[1];
            const verificationStatus = sql.match(
              /"cancellationVerificationStatus"='([^']+)'/,
            )?.[1];
            if (verificationStatus) {
              serviceState.cancellationVerificationStatus = verificationStatus;
            }
            if (
              sql.split('WHERE')[0]?.includes('"paymentStatus"') &&
              statement.boundValues[2] != null
            ) {
              serviceState.paymentStatus = statement.boundValues[2];
            }
          }
          if (
            serviceState &&
            sql.startsWith('UPDATE "ServiceRequest" SET "cancelledBy" = ?')
          ) {
            serviceState.cancellationVerificationStatus = statement.boundValues[3];
          }
          if (serviceState && sql.includes('UPDATE "ServiceRequest" SET "status"')) {
            if (sql.includes('SET "status"=?,"paymentMethod"=?')) {
              const values = statement.boundValues;
              Object.assign(serviceState, {
                status: values[0],
                paymentMethod: values[1],
                paymentStatus: 'PAID',
                paymentGateway: values[2],
                paymentExternalId: values[3],
                paidAt: values[4],
                updatedAt: values[5],
              });
            }
            if (
            !sql.includes('SET "status"=\'OFFERED\'') &&
            !sql.includes(`SET "status"='CANCELLED'`)
            ) {
            serviceState.status = statement.boundValues[0];
            }
            if (sql.includes('"providerId" = NULL')) serviceState.providerId = null;
            if (sql.includes('"cancellationReason"=?')) {
              serviceState.cancelledBy = statement.boundValues[1];
              serviceState.cancellationReason = statement.boundValues[2];
              serviceState.cancellationFee = statement.boundValues[3];
              serviceState.cancellationVerificationStatus = statement.boundValues[4];
            }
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
    get serviceState() {
      return serviceState;
    },
    get cancellationProposalState() {
      return cancellationProposalState;
    },
    set cancellationProposalState(value: Record<string, unknown> | null) {
      cancellationProposalState = value;
    },
    get paymentTransactionState() {
      return paymentTransactionState;
    },
  };
}

function encode(value: string): string {
  return Buffer.from(value).toString('base64url');
}

async function bearerToken(role = 'CLIENT', userId = 'test-user'): Promise<string> {
  const header = encode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = encode(
    JSON.stringify({
      sub: userId,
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
      get: vi.fn(async () => null),
      head: vi.fn(async () => null),
      put: vi.fn(),
      delete: vi.fn(),
    } as unknown as R2Bucket,
    AI: roleAi as Ai,
    RIDE_ROOMS: {} as DurableObjectNamespace,
    JWT_SECRET: jwtSecret,
    RIDE_POINT_ONLY: 'false',
  };
}

function verificationAssetPrefix(contentType: string): Uint8Array {
  switch (contentType) {
    case 'application/pdf':
      return new TextEncoder().encode('%PDF-1.7\n');
    case 'image/avif':
      return new TextEncoder().encode('....ftypavif');
    case 'image/bmp':
      return new Uint8Array([0x42, 0x4d, ...new Array(12).fill(0)]);
    case 'image/gif':
      return new TextEncoder().encode('GIF89a');
    case 'image/heic':
      return new TextEncoder().encode('....ftypheic');
    case 'image/heif':
      return new TextEncoder().encode('....ftypmif1');
    case 'image/jpeg':
      return new Uint8Array([0xff, 0xd8, 0xff, 0xe0]);
    case 'image/png':
      return new Uint8Array([
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
      ]);
    case 'image/tiff':
      return new Uint8Array([0x49, 0x49, 0x2a, 0x00]);
    case 'image/webp':
      return new TextEncoder().encode('RIFF0000WEBP');
    default:
      return new Uint8Array();
  }
}

async function request(
  path: string,
  env: Env,
  init: RequestInit = {},
  role = 'CLIENT',
  userId = 'test-user',
  executionContext?: ExecutionContext,
): Promise<Response> {
  const token = await bearerToken(role, userId);
  const headers = new Headers(init.headers);
  headers.set('Authorization', `Bearer ${token}`);
  if (init.body && !headers.has('Content-Type')) {
    headers.set('Content-Type', 'application/json');
  }
  return worker.fetch(
    new Request(`https://worker.test/api/v1${path}`, { ...init, headers }),
    env,
    executionContext,
  );
}

const digitalRefundRideId = 'ride-digital-cancellation-refund';
const digitalRefundPaymentId = 'digital-payment-1';

function makeDigitalRefundDatabase() {
  return createDatabase({
    userRoles: { 'client-user': 'CLIENT', 'driver-user': 'PROVIDER' },
    provider: { id: 'provider-1', userId: 'driver-user' },
    paymentTransaction: {
      id: 'payment-transaction-1',
      serviceRequestId: digitalRefundRideId,
      method: 'MERCADOPAGO_CARD',
      status: 'PAID',
      amount: 20,
      externalId: 'digital-order-1',
    },
    service: {
      id: digitalRefundRideId,
      clientId: 'client-user',
      providerId: 'provider-1',
      status: 'IN_PROGRESS',
      paymentMethod: 'MERCADOPAGO_CARD',
      paymentGateway: 'MERCADOPAGO',
      paymentStatus: 'PAID',
      finalAmount: 20,
    },
  });
}

function mockDigitalRefundProvider(
  refundReplies: Array<{ statusCode: number; status?: string }>,
) {
  const pendingReplies = [...refundReplies];
  return vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    if (url.endsWith('/v1/orders/digital-order-1')) {
      return Response.json({
        id: 'digital-order-1',
        external_reference: digitalRefundRideId,
        transactions: {
          payments: [
            {
              id: digitalRefundPaymentId,
              amount: 20,
              status: 'approved',
            },
          ],
        },
      });
    }
    if (url.endsWith(`/v1/payments/${digitalRefundPaymentId}/refunds`)) {
      const reply = pendingReplies.shift();
      if (!reply) throw new Error('Unexpected duplicate Mercado Pago refund.');
      return Response.json(
        reply.statusCode >= 400
          ? { message: 'Mercado Pago indisponível.' }
          : {
              id: 'digital-refund-1',
              payment_id: digitalRefundPaymentId,
              amount: 20,
              status: reply.status,
            },
        { status: reply.statusCode },
      );
    }
    if (url.endsWith(`/v1/payments/${digitalRefundPaymentId}`)) {
      return Response.json({
        id: digitalRefundPaymentId,
        external_reference: digitalRefundRideId,
        transaction_amount: 20,
        transaction_amount_refunded: 0,
        currency_id: 'BRL',
        status: 'approved',
      });
    }
    throw new Error(`Unexpected mocked Mercado Pago request: ${url} ${init?.method ?? 'GET'}`);
  });
}

async function createDigitalRefundProposal(env: Env): Promise<string> {
  const response = await request(
    `/services/${digitalRefundRideId}/cancellation-proposals`,
    env,
    {
      method: 'POST',
      body: JSON.stringify({ reason: 'Emergência pessoal' }),
    },
    'PROVIDER',
    'driver-user',
  );
  expect(response.status).toBe(201);
  const body = await response.json() as {
    cancellationProposal: { id: string };
  };
  return body.cancellationProposal.id;
}

async function issueFareQuoteToken(
  env: Env,
  paymentMethod = 'CASH',
  cancellationPolicyScopeId: string | null = null,
): Promise<string> {
  const issuedAt = Date.now();
  const payload = Buffer.from(JSON.stringify({
    version: 1,
    cancellationPolicy: DEFAULT_RIDE_CANCELLATION_POLICY,
    cancellationPolicyScopeId,
    clientId: 'test-user',
    category: 'carro',
    originAddress: 'Origem',
    originLat: -5.53,
    originLng: -47.47,
    destAddress: 'Destino',
    destLat: -5.54,
    destLng: -47.48,
    paymentMethod,
    baseFare: 10,
    pendingCancellationFee: 0,
    pendingCardFareBalance: 0,
    amount: 10,
    distanceM: 2_000,
    durationS: 300,
    routePolyline: null,
    issuedAt,
    expiresAt: issuedAt + 5 * 60_000,
  })).toString('base64url');
  const key = await webcrypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(env.JWT_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await webcrypto.subtle.sign(
    { name: 'HMAC', hash: 'SHA-256' },
    key,
    new TextEncoder().encode(payload),
  );
  return `${payload}.${Buffer.from(signature).toString('base64url')}`;
}

describe('Cloudflare Worker routes', () => {
  beforeEach(() => {
    vi.stubGlobal('crypto', webcrypto);
    vi.stubGlobal('atob', (value: string) => Buffer.from(value, 'base64').toString('binary'));
    vi.stubGlobal('btoa', (value: string) => Buffer.from(value, 'binary').toString('base64'));
    awsLivenessMocks.livenessConfigured.mockReturnValue(false);
    awsLivenessMocks.livenessCredentialsConfigured.mockReturnValue(false);
    awsLivenessMocks.createLivenessSession.mockResolvedValue('aws-session-1');
    awsLivenessMocks.getLivenessResult.mockResolvedValue({ Status: 'IN_PROGRESS' });
    awsLivenessMocks.getTemporaryLivenessCredentials.mockResolvedValue({
      accessKeyId: 'temporary-access-key',
      secretAccessKey: 'temporary-secret-key',
      sessionToken: 'temporary-session-token',
      expiration: '2026-11-30T00:00:00.000Z',
      region: 'us-east-1',
    });
  });

  afterEach(() => vi.unstubAllGlobals());

  it('preserves WebSocket upgrade responses without cloning status 101', async () => {
    const env = makeEnv();
    const upgradeResponse = new Response(null);
    Object.defineProperty(upgradeResponse, 'status', { value: 101 });
    const fetchUpgrade = vi.fn(async () => upgradeResponse);
    env.RIDE_ROOMS = {
      idFromName: vi.fn(() => 'ride-1'),
      get: vi.fn(() => ({ fetch: fetchUpgrade })),
    } as unknown as DurableObjectNamespace;

    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/ws?serviceId=ride-1', {
        headers: { Upgrade: 'websocket' },
      }),
      env,
    );

    expect(response).toBe(upgradeResponse);
    expect(response.status).toBe(101);
    expect(response.headers.has('X-Request-ID')).toBe(false);
  });

  it('routes shared Point account connect actions through the driver adapter', async () => {
    const response = await request(
      '/payment-accounts/me/connect?context=driver',
      makeEnv(createDatabase({ role: 'PROVIDER' })),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(503);
    await expect(response.json()).resolves.toMatchObject({
      error: 'Configure as credenciais OAuth e a chave de criptografia do Mercado Pago no backend.',
    });
  });

  it('returns nearby pharmacies sorted by distance and limited to the requested radius', async () => {
    const database = createDatabase({
      pharmacies: [
        {
          id: 'pharmacy-near',
          name: 'Farmácia Próxima',
          address: 'Centro',
          city: 'Imperatriz',
          lat: -5.53,
          lng: -47.47,
          open: 1,
          is24h: 0,
        },
        {
          id: 'pharmacy-far',
          name: 'Farmácia Distante',
          address: 'Bairro distante',
          city: 'Imperatriz',
          lat: -5.8,
          lng: -47.47,
          open: 1,
          is24h: 1,
        },
      ],
    });

    const response = await request(
      '/pharmacies/nearby?lat=-5.53&lng=-47.47&radiusKm=5',
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        id: 'pharmacy-near',
        is24h: false,
        open: true,
        distanceKm: 0,
      },
    ]);
  });

  it('returns medicine offers with medicine, distance, availability and price fields', async () => {
    const database = createDatabase({
      medicine: {
        id: 'medicine-1',
        name: 'Dipirona',
        dosage: '500mg',
        category: 'analgesico',
        active: 1,
      },
      pharmacies: [
        {
          id: 'pharmacy-stocked',
          name: 'Farmácia com estoque',
          address: 'Centro',
          city: 'Imperatriz',
          lat: -5.53,
          lng: -47.47,
          open: 1,
          is24h: 0,
        },
        {
          id: 'pharmacy-unconfirmed',
          name: 'Farmácia sem confirmação',
          address: 'Centro',
          city: 'Imperatriz',
          lat: -5.54,
          lng: -47.47,
          open: 1,
          is24h: 0,
        },
      ],
      pharmacyStocks: [
        {
          pharmacyId: 'pharmacy-stocked',
          medicineId: 'medicine-1',
          inStock: 1,
          price: 8.5,
        },
      ],
    });

    const response = await request(
      '/pharmacies/medicines/medicine-1/nearby?lat=-5.53&lng=-47.47&radiusKm=5',
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      medicine: { id: 'medicine-1', name: 'Dipirona' },
      pharmacies: [
        {
          pharmacy: {
            id: 'pharmacy-stocked',
            is24h: false,
            open: true,
            distanceKm: 0,
          },
          price: 8.5,
          availability: 'in_stock',
          distanceKm: 0,
        },
        {
          pharmacy: {
            id: 'pharmacy-unconfirmed',
            is24h: false,
            open: true,
          },
          price: null,
          availability: 'unconfirmed',
        },
      ],
    });
  });

  it('validates pharmacy coordinates and returns 404 for an unknown medicine', async () => {
    const invalidCoordinates = await request(
      '/pharmacies/nearby?lat=91&lng=0',
      makeEnv(),
    );
    const unknownMedicine = await request(
      '/pharmacies/medicines/missing/nearby?lat=-5.53&lng=-47.47',
      makeEnv(),
    );

    expect(invalidCoordinates.status).toBe(400);
    expect(unknownMedicine.status).toBe(404);
  });

  it('returns a pharmacy detail with normalized boolean fields', async () => {
    const response = await request(
      '/pharmacies/pharmacy-1',
      makeEnv(createDatabase({
        pharmacies: [{
          id: 'pharmacy-1',
          name: 'Farmácia Central',
          address: 'Centro',
          city: 'Imperatriz',
          lat: -5.53,
          lng: -47.47,
          open: 1,
          is24h: 0,
        }],
      })),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      id: 'pharmacy-1',
      name: 'Farmácia Central',
      open: true,
      is24h: false,
      medicines: [],
    });
  });

  it.each([
    ['/provider/stores/store-1/mercadopago-point', 'GET'],
    ['/provider/stores/store-1/mercadopago-point/charges', 'POST'],
  ])('routes store Point endpoint %s through role authorization', async (path, method) => {
    const response = await request(
      path,
      makeEnv(createDatabase({ role: 'CLIENT' })),
      { method },
    );

    expect(response.status).toBe(403);
    await expect(response.json()).resolves.toMatchObject({
      error: 'Acesso negado.',
    });
  });

  it('serves the provider standalone Point charge history from the Worker', async () => {
    const response = await request(
      '/payments/mercadopago-point/provider/charges',
      makeEnv(createDatabase({ role: 'PROVIDER' })),
      {},
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('Cache-Control')).toBe('private, no-store');
    expect(await response.json()).toEqual({
      charges: [],
      statusSyncError: false,
    });
  });

  it('creates a scoped payment integration for an authenticated provider', async () => {
    const database = createDatabase({ role: 'PROVIDER' });
    const response = await request(
      '/payments/integrations',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          name: 'Corridas de outros aplicativos',
          sources: ['PARTNER_APP'],
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(201);
    await expect(response.json()).resolves.toMatchObject({
      integration: {
        name: 'Corridas de outros aplicativos',
        sources: ['PARTNER_APP'],
      },
      token: expect.stringMatching(/^kellpy_pi_[A-Za-z0-9_-]{43}$/),
      tokenShownOnce: true,
    });
    expect(database.runs.some(({ sql }) => sql.includes('INSERT INTO "PaymentIntegration"'))).toBe(true);
  });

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

  it('serves a product image only while a product references its image URL', async () => {
    const imageId = '22222222-2222-4222-8222-222222222222';
    const publicProductImageUrl =
      `https://worker.test/api/v1/store-images/${imageId}`;
    const database = createDatabase({ publicProductImageUrl });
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
    expect(new Uint8Array(await response.arrayBuffer())).toEqual(png);

    const unreferencedResponse = await worker.fetch(
      new Request(`https://worker.test/api/v1/store-images/${imageId}`),
      makeEnv(createDatabase()),
    );
    expect(unreferencedResponse.status).toBe(404);
  });

  it('serves product video byte ranges for manual playback', async () => {
    const mediaId = '33333333-3333-4333-8333-333333333333';
    const mediaUrl = `https://worker.test/api/v1/store-media/${mediaId}`;
    const objectKey = 'store-media/generated-upload-1';
    const bytes = new Uint8Array([0, 1, 2, 3, 4, 5]);
    const database = createDatabase({
      publicProductMediaUrl: mediaUrl,
      publicProductMediaObjectKey: objectKey,
    });
    const env = makeEnv(database);
    const get = vi.fn(async (_key: string, options?: { range?: { offset: number; length: number } }) => {
      const offset = options?.range?.offset ?? 0;
      const length = options?.range?.length ?? bytes.length;
      return {
        body: new Blob([bytes.slice(offset, offset + length)]).stream(),
        httpMetadata: { contentType: 'video/mp4' },
      };
    });
    env.ASSETS_BUCKET = {
      head: vi.fn(async () => ({ size: bytes.length })),
      get,
    } as unknown as Env['ASSETS_BUCKET'];

    const response = await worker.fetch(
      new Request(`https://worker.test/api/v1/store-media/${mediaId}`, {
        headers: { Range: 'bytes=2-4' },
      }),
      env,
    );

    expect(response.status).toBe(206);
    expect(response.headers.get('Accept-Ranges')).toBe('bytes');
    expect(response.headers.get('Content-Range')).toBe('bytes 2-4/6');
    expect(response.headers.get('Content-Length')).toBe('3');
    expect(Array.from(new Uint8Array(await response.arrayBuffer()))).toEqual([
      2,
      3,
      4,
    ]);
    expect(get).toHaveBeenLastCalledWith(objectKey, {
      range: { offset: 2, length: 3 },
    });
  });

  it('accepts SVG replacements for registered app assets', async () => {
    const env = makeEnv(createDatabase({ role: 'ADMIN' }));
    const put = vi.fn(async () => ({ size: 6 }));
    env.ASSETS_BUCKET = { put } as unknown as Env['ASSETS_BUCKET'];

    const response = await request(
      '/admin/app-assets/icon/vehicle_car_front.svg',
      env,
      {
        method: 'PUT',
        headers: { 'Content-Type': 'image/svg+xml' },
        body: '<svg/>',
      },
      'ADMIN',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      url: '/api/v1/app-assets/v1/icon/vehicle_car_front.svg',
    });
    expect(put).toHaveBeenCalledWith(
      'app-assets/v1/icon/vehicle_car_front.svg',
      expect.anything(),
      { httpMetadata: { contentType: 'image/svg+xml' } },
    );
  });

  it('serves public app assets only through their D1 registry entry', async () => {
    const database = createDatabase({
      appAsset: {
        objectKey: 'app-assets/v1/icon/example.webp',
        contentType: 'image/webp',
      },
    });
    const env = makeEnv(database);
    const get = vi.fn(async () => ({
      body: new Blob(['image']).stream(),
      httpMetadata: { contentType: 'image/webp' },
    }));
    env.ASSETS_BUCKET = { get } as unknown as Env['ASSETS_BUCKET'];

    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/app-assets/v1/icon/example.webp'),
      env,
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('Content-Type')).toBe('image/webp');
    expect(get).toHaveBeenCalledWith('app-assets/v1/icon/example.webp');
  });

  it('serves validated public menu WebP variants from the menu image prefix', async () => {
    const env = makeEnv();
    const get = vi.fn(async () => ({
      body: new Blob(['webp-image']).stream(),
      size: 10,
      httpEtag: '"menu-image-v1"',
      uploaded: new Date('2026-01-02T03:04:05.000Z'),
    }));
    env.ASSETS_BUCKET = { get } as unknown as Env['ASSETS_BUCKET'];

    const response = await worker.fetch(
      new Request(
        'https://worker.test/api/v1/menu-images/item_medium_2x.webp',
      ),
      env,
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('Content-Type')).toBe('image/webp');
    expect(response.headers.get('Cache-Control')).toBe(
      'public, max-age=31536000, immutable',
    );
    expect(response.headers.get('Access-Control-Allow-Origin')).toBe('*');
    expect(await response.text()).toBe('webp-image');
    expect(get).toHaveBeenCalledWith(
      'menu_images/item_medium_2x.webp',
    );
  });

  it('rejects menu image paths outside the variant filename format', async () => {
    const env = makeEnv();
    const get = vi.fn();
    env.ASSETS_BUCKET = { get } as unknown as Env['ASSETS_BUCKET'];

    const response = await worker.fetch(
      new Request(
        'https://worker.test/api/v1/menu-images/%2e%2e%2Fsecret.webp',
      ),
      env,
    );

    expect(response.status).toBe(400);
    expect(get).not.toHaveBeenCalled();
  });

  it('uses R2 metadata for HEAD requests to menu image variants', async () => {
    const env = makeEnv();
    const head = vi.fn(async () => ({
      size: 10,
      httpEtag: '"menu-image-v1"',
      uploaded: new Date('2026-01-02T03:04:05.000Z'),
    }));
    env.ASSETS_BUCKET = { head } as unknown as Env['ASSETS_BUCKET'];

    const response = await worker.fetch(
      new Request(
        'https://worker.test/api/v1/menu-images/item_thumb.webp',
        { method: 'HEAD' },
      ),
      env,
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('Content-Length')).toBe('10');
    expect(await response.text()).toBe('');
    expect(head).toHaveBeenCalledWith('menu_images/item_thumb.webp');
  });

  it('serves WebP-optimized raster assets through their original asset key', async () => {
    const database = createDatabase({
      appAsset: {
        objectKey: 'app-assets/v1/icon/example.png',
        contentType: 'image/webp',
      },
    });
    const env = makeEnv(database);
    const get = vi.fn(async () => ({
      body: new Blob(['webp-image']).stream(),
      httpMetadata: { contentType: 'image/webp' },
    }));
    env.ASSETS_BUCKET = { get } as unknown as Env['ASSETS_BUCKET'];

    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/app-assets/v1/icon/example.png'),
      env,
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('Content-Type')).toBe('image/webp');
    expect(get).toHaveBeenCalledWith('app-assets/v1/icon/example.png');
  });

  it('rejects app asset uploads whose content type does not match the key', async () => {
    const env = makeEnv(createDatabase({ role: 'ADMIN' }));
    const put = vi.fn();
    env.ASSETS_BUCKET = { put } as unknown as Env['ASSETS_BUCKET'];

    const response = await request(
      '/admin/app-assets/icon/logo.webp',
      env,
      {
        method: 'PUT',
        headers: { 'Content-Type': 'image/png' },
        body: 'not a WebP image',
      },
      'ADMIN',
    );

    expect(response.status).toBe(415);
    expect(put).not.toHaveBeenCalled();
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

  it.each(['cycling'])(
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

  it('returns a pedestrian route from Mapbox directions', async () => {
    const env = makeEnv();
    env.MAPBOX_ACCESS_TOKEN = 'pk.test-token';
    const fetchMock = vi.fn(async (input: string | URL | Request) => {
      const url = new URL(String(input));
      expect(url.pathname).toContain('/directions/v5/mapbox/walking/');
      expect(url.searchParams.get('access_token')).toBe('pk.test-token');
      return new Response(
        JSON.stringify({
          routes: [
            {
              distance: 2_400,
              duration: 1_300,
              geometry: { coordinates: [[0, 0], [0.02, 0]] },
            },
          ],
        }),
        { status: 200 },
      );
    });
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/geo/directions?originLat=0&originLng=0&destLat=0&destLng=0.02&profile=walking',
      env,
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      distanceM: 2_400,
      provider: 'mapbox',
      points: [{ lat: 0, lng: 0 }, { lat: 0, lng: 0.02 }],
    });
    expect(fetchMock).toHaveBeenCalledOnce();
  });

  it('reports walking directions unavailable when Mapbox is not configured', async () => {
    const response = await request(
      '/geo/directions?originLat=0&originLng=0&destLat=0&destLng=0.02&profile=walking',
      makeEnv(),
    );

    expect(response.status).toBe(503);
    await expect(response.json()).resolves.toMatchObject({
      error: 'Rota pedestre indisponível',
    });
  });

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
    const env = makeEnv(database);
    env.TOMTOM_API_KEY = 'test-tomtom-key';
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(JSON.stringify({ results: [] }), { status: 200 })),
    );

    const response = await request(
      '/geo/places/autocomplete?input=Lugar',
      env,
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
    const autocompleteQuery = database.statements.find((sql) =>
      sql.includes('AS storeImageUrl') && sql.includes('LEFT JOIN "Store"'),
    );
    expect(autocompleteQuery).not.toContain('p."imageUrl"');
  });

  it('uses TomTom for address autocomplete and keeps Mapbox place details available', async () => {
    const database = createDatabase();
    const env = makeEnv(database);
    env.MAPBOX_ACCESS_TOKEN = 'pk.test-mapbox-token';
    env.TOMTOM_API_KEY = 'test-tomtom-key';
    const sessionToken = '11111111-1111-4111-8111-111111111111';
    const providerFetch = vi.fn(async (input: unknown) => {
      const url = new URL(String(input));
      if (url.hostname === 'api.tomtom.com') {
        return new Response(JSON.stringify({
          results: [{
            id: 'test-tomtom-id',
            type: 'Point Address',
            address: {
              streetName: 'Rua das Flores',
              freeformAddress: 'Rua das Flores, Imperatriz - MA',
            },
            position: { lat: -5.532, lon: -47.472 },
          }],
        }), { status: 200 });
      }
      expect(url.hostname).toBe('api.mapbox.com');
      return new Response(JSON.stringify({
        features: [{
          geometry: { coordinates: [-47.47, -5.53] },
          properties: {
            full_address: 'Rua das Flores, Imperatriz - MA',
            name: 'Rua das Flores',
            place_formatted: 'Imperatriz - MA',
          },
        }],
      }), { status: 200 });
    });
    vi.stubGlobal('fetch', providerFetch);

    const response = await request(
      `/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address&lat=-5.53&lng=-47.47&sessionToken=${sessionToken}`,
      env,
    );
    const body = await response.json() as {
      provider: string;
      predictions: Array<{ place_id: string; meta: Record<string, unknown> }>;
    };

    expect(response.status).toBe(200);
    expect(body.provider).toBe('catalog+tomtom');
    expect(body.predictions).toEqual(expect.arrayContaining([
      expect.objectContaining({ place_id: 'catalog:place:near' }),
      expect.objectContaining({
        place_id: 'tomtom:test-tomtom-id',
        meta: expect.objectContaining({ kind: 'address', lat: -5.532, lng: -47.472 }),
      }),
    ]));
    expect(database.statements.some((sql) => sql.includes('FROM "ImportedPlace"')))
      .toBe(true);

    const details = await request(
      `/geo/places/details?placeId=mapbox%3Atest-mapbox-id&sessionToken=${sessionToken}`,
      env,
    );
    expect(details.status).toBe(200);
    expect(await details.json()).toMatchObject({
      lat: -5.53,
      lng: -47.47,
      address: 'Rua das Flores',
      provider: 'mapbox',
    });
    const requestUrls = providerFetch.mock.calls.map(([url]) => new URL(String(url)));
    expect(requestUrls.map(({ hostname }) => hostname))
      .toEqual(['api.tomtom.com', 'api.mapbox.com']);
    expect(requestUrls[1]?.pathname)
      .toBe('/search/searchbox/v1/retrieve/test-mapbox-id');
    expect(requestUrls[1]?.searchParams.get('session_token')).toBe(sessionToken);
  });

  it('merges local database predictions with TomTom address predictions', async () => {
    const database = createDatabase();
    const env = makeEnv(database);
    env.TOMTOM_API_KEY = 'test-tomtom-key';
    const providerFetch = vi.fn(async (input: unknown) => {
      const url = new URL(String(input));
      expect(url.origin).toBe('https://api.tomtom.com');
      expect(url.pathname).toBe('/search/2/search/Rua%20das%20Flores.json');
      expect(url.searchParams.get('key')).toBe('test-tomtom-key');
      expect(url.searchParams.get('typeahead')).toBe('true');
      expect(url.searchParams.get('countrySet')).toBe('BR');
      expect(url.searchParams.get('idxSet')).toBe('Addr,Str');
      return new Response(JSON.stringify({
        results: [{
          id: 'tomtom-address-1',
          type: 'Point Address',
          address: {
            streetName: 'Rua das Flores',
            freeformAddress: 'Rua das Flores, Centro, Imperatriz',
          },
          position: { lat: -5.532, lon: -47.472 },
          dist: 120,
        }],
      }), { status: 200 });
    });
    vi.stubGlobal('fetch', providerFetch);
    vi.spyOn(console, 'warn').mockImplementation(() => {});

    const response = await request(
      '/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address&lat=-5.53&lng=-47.47',
      env,
    );
    const body = await response.json() as {
      provider: string;
      predictions: Array<{
        place_id: string;
        structured_formatting: { main_text: string };
        meta: Record<string, unknown>;
      }>;
    };

    expect(response.status).toBe(200);
    expect(body.provider).toBe('catalog+tomtom');
    expect(body.predictions.map(({ place_id }) => place_id))
      .toContain('catalog:place:near');
    expect(body.predictions.find(({ place_id }) =>
      place_id === 'tomtom:tomtom-address-1',
    )).toMatchObject({
      structured_formatting: { main_text: 'Rua das Flores' },
      meta: { lat: -5.532, lng: -47.472, kind: 'address' },
    });
    expect(database.statements.some((sql) => sql.includes('FROM "ImportedPlace"')))
      .toBe(true);
    expect(providerFetch).toHaveBeenCalledTimes(1);
  });

  it('shows at most two local results before TomTom suggestions', async () => {
    const importedPlaces = Array.from({ length: 10 }, (_, index) => ({
      id: `local-${index}`,
      name: `Local result ${index}`,
      address: 'Centro',
      lat: -5.53 + index * 0.001,
      lng: -47.47,
      category: 'restaurant',
      phone: null,
      website: null,
      openNow: null,
      storeImageUrl: null,
    }));
    const env = makeEnv(createDatabase({ importedPlaces }));
    env.TOMTOM_API_KEY = 'test-tomtom-key';
    vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({
      results: [{
        id: 'tomtom-extra',
        type: 'Point Address',
        address: { streetName: 'Rua de fora', freeformAddress: 'Rua de fora, Centro' },
        position: { lat: -5.533, lon: -47.472 },
      }],
    }), { status: 200 })));

    const response = await request(
      '/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address&lat=-5.53&lng=-47.47',
      env,
    );
    const body = await response.json() as {
      predictions: Array<{ place_id: string }>;
    };

    expect(response.status).toBe(200);
    expect(body.predictions.map(({ place_id }) => place_id)).toEqual([
      'catalog:place:local-0',
      'catalog:place:local-1',
      'tomtom:tomtom-extra',
    ]);
  });

  it('uses TomTom POIs in general autocomplete without calling other providers', async () => {
    const env = makeEnv(createDatabase({ importedPlaces: [] }));
    env.TOMTOM_API_KEY = 'test-tomtom-key';
    const providerFetch = vi.fn(async (input: unknown) => {
      const url = new URL(String(input));
      expect(url.hostname).toBe('api.tomtom.com');
      expect(url.searchParams.get('typeahead')).toBe('true');
      expect(url.searchParams.get('idxSet')).toBe('Addr,Str,POI,Geo');
      return new Response(JSON.stringify({
        results: [{
          id: 'tomtom-poi-1',
          type: 'POI',
          poi: { name: 'Mercado Beira Rio' },
          address: { freeformAddress: 'Av. Pedro Neiva, Imperatriz' },
          position: { lat: -5.533, lon: -47.472 },
        }],
      }), { status: 200 });
    });
    vi.stubGlobal('fetch', providerFetch);

    const response = await request(
      '/geo/places/autocomplete?input=Mercado%20Beira%20Rio&lat=-5.53&lng=-47.47',
      env,
    );
    const body = await response.json() as {
      provider: string;
      predictions: Array<{
        place_id: string;
        structured_formatting: { main_text: string };
        meta: Record<string, unknown>;
      }>;
    };

    expect(response.status).toBe(200);
    expect(body.provider).toBe('tomtom');
    expect(body.predictions).toEqual(expect.arrayContaining([
      expect.objectContaining({
        place_id: 'tomtom:tomtom-poi-1',
        structured_formatting: expect.objectContaining({ main_text: 'Mercado Beira Rio' }),
        meta: expect.objectContaining({
          kind: 'place',
          lat: -5.533,
          lng: -47.472,
        }),
      }),
    ]));
    expect(providerFetch.mock.calls.map(([url]) => new URL(String(url)).hostname))
      .toEqual(['api.tomtom.com']);
  });

  it('returns an upstream error when TomTom address autocomplete fails', async () => {
    const env = makeEnv();
    env.MAPBOX_ACCESS_TOKEN = 'pk.test-mapbox-token';
    env.TOMTOM_API_KEY = 'test-tomtom-key';
    const providerFetch = vi.fn(async () => new Response('{}', { status: 503 }));
    vi.stubGlobal('fetch', providerFetch);
    vi.spyOn(console, 'error').mockImplementation(() => {});

    const response = await request(
      '/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address',
      env,
    );
    const body = await response.json() as { error: string };

    expect(response.status).toBe(502);
    expect(body.error).toBe('Busca TomTom indisponível');
    expect(providerFetch).toHaveBeenCalledOnce();
    expect(new URL(String(providerFetch.mock.calls[0]?.[0])).hostname)
      .toBe('api.tomtom.com');
  });

  it('returns an empty result from TomTom without trying another provider', async () => {
    const env = makeEnv(createDatabase({ importedPlaces: [] }));
    env.TOMTOM_API_KEY = 'test-tomtom-key';
    const providerFetch = vi.fn(async () => new Response(JSON.stringify({
      results: [],
    }), { status: 200 }));
    vi.stubGlobal('fetch', providerFetch);

    const response = await request(
      '/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address',
      env,
    );
    const body = await response.json() as {
      provider: string;
      predictions: unknown[];
    };

    expect(response.status).toBe(200);
    expect(body.provider).toBe('tomtom');
    expect(body.predictions).toEqual([]);
    expect(providerFetch).toHaveBeenCalledOnce();
  });

  it('requires the TomTom key instead of falling back to another autocomplete provider', async () => {
    const env = makeEnv();
    env.MAPBOX_ACCESS_TOKEN = 'pk.test-mapbox-token';
    const providerFetch = vi.fn();
    vi.stubGlobal('fetch', providerFetch);

    const response = await request(
      '/geo/places/autocomplete?input=Rua%20das%20Flores&kind=address',
      env,
    );
    const body = await response.json() as { error: string };

    expect(response.status).toBe(503);
    expect(body.error).toBe('Busca TomTom não configurada');
    expect(providerFetch).not.toHaveBeenCalled();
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

  it('selects only notification fields consumed by the app', async () => {
    const database = createDatabase();
    const response = await request('/notifications', makeEnv(database));

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual([]);
    const notificationQuery = database.statements.find((sql) =>
      sql.includes('FROM "Notification"'),
    );
    expect(notificationQuery).toContain(
      'SELECT "id","type","readAt","metadata","vehicleType","vehicleModel","vehicleColor","vehiclePlate","title","body","amount","createdAt"',
    );
    expect(notificationQuery).toContain('LIMIT 100');
    expect(notificationQuery).not.toContain('SELECT *');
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
    expect(profileQuery).not.toContain('p."imageUrl"');
    expect(profileQuery).toContain('NULL AS "imageUrl"');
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

  it('resolves a table QR without requiring an authenticated customer session', async () => {
    const database = createDatabase({
      publicDiningTable: {
        tableId: 'table-1',
        label: 'Mesa 1',
        publicId: 'public-table-id',
        storeId: 'store-1',
        storeSlug: 'smille-foods',
        storeName: 'Smille Foods',
        sessionId: 'session-1',
        expiresAt: new Date(Date.now() + 60_000).toISOString(),
      },
    });

    const response = await worker.fetch(
      new Request(
        'https://worker.test/api/v1/client/dining-tables/public-table-id',
      ),
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      tableId: 'table-1',
      sessionId: 'session-1',
    });
    expect(
      database.statements.some((sql) =>
        sql.includes('FROM "StoreDiningTable" t'),
      ),
    ).toBe(true);
  });

  it('routes anonymous QR orders through the public storefront handler', async () => {
    const database = createDatabase({
      publicStore: {
        id: 'store-1',
        slug: 'smille-foods',
        type: 'food',
        status: 'active',
        name: 'Smille Foods',
        deliveryEnabled: 1,
        pickupEnabled: 1,
      },
    });
    const response = await worker.fetch(
      new Request(
        'https://worker.test/api/v1/stores/smille-foods/orders',
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'Idempotency-Key': 'guest-qr-route-123',
          },
          body: JSON.stringify({
            orderChannel: 'QR',
            tablePublicId: 'public-table-id',
            deliveryMethod: 'PICKUP',
            paymentMethod: 'CASH_AT_PICKUP',
            items: [{ productId: 'product-1', quantity: 1 }],
          }),
        },
      ),
      makeEnv(database),
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      error: 'A sessão desta mesa expirou ou foi encerrada.',
    });
    expect(
      database.statements.some((sql) =>
        sql.includes('FROM "StoreDiningTable" t'),
      ),
    ).toBe(true);
    expect(
      database.runs.some(({ sql }) => sql.includes('INSERT INTO "StoreOrder"')),
    ).toBe(false);
  });

  it('serves food combo recommendations publicly for encoded product IDs', async () => {
    const response = await worker.fetch(
      new Request(
        'https://worker.test/api/v1/stores/food-products/store-1%3Aproduct%3A14%3A1/combo-recommendations',
      ),
      makeEnv(createDatabase()),
    );

    expect(response.status).toBe(404);
    await expect(response.json()).resolves.toMatchObject({
      error: 'Prato não encontrado.',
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

  it('imports valid places and reports invalid coordinates without writing them', async () => {
    const database = createDatabase();
    const response = await request('/import/places', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        category: 'restaurant',
        city: 'Imperatriz-MA',
        places: [
          {
            name: 'Café Central',
            address: 'Rua Principal, 10',
            lat: -5.53,
            lng: -47.47,
          },
          { name: 'Sem coordenadas' },
        ],
      }),
    });

    expect(response.status).toBe(201);
    await expect(response.json()).resolves.toMatchObject({
      imported: 1,
      skipped: 1,
      total: 2,
      errors: ['Coordenadas inválidas: Sem coordenadas'],
    });
    const writes = database.runs.filter(({ sql }) => sql.includes('INSERT INTO "ImportedPlace"'));
    expect(writes).toHaveLength(1);
    expect(writes[0]?.values).toContain('Café Central');
    expect(writes[0]?.values).toContain('Imperatriz-MA');
  });

  it('serves imported-place stats with the legacy response shape', async () => {
    const database = createDatabase({
      importedPlaceCount: 8,
      importedPlaceCategories: [
        { category: 'restaurant', count: 5 },
        { category: 'pharmacy', count: 3 },
      ],
    });

    const response = await request('/import/places/stats', makeEnv(database));

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({
      total: 8,
      byCategory: [
        { category: 'restaurant', _count: { id: 5 } },
        { category: 'pharmacy', _count: { id: 3 } },
      ],
    });
  });

  it('filters imported places by geographic radius and rejects invalid coordinates', async () => {
    const env = makeEnv(createDatabase());
    const nearby = await request(
      '/import/places/nearby?lat=-5.53&lng=-47.47&radius=1000',
      env,
    );

    expect(nearby.status).toBe(200);
    await expect(nearby.json()).resolves.toMatchObject({
      total: 1,
      places: [expect.objectContaining({ id: 'near', distanceM: 0 })],
    });

    const invalid = await request(
      '/import/places/nearby?lat=100&lng=-47.47',
      env,
    );
    expect(invalid.status).toBe(400);
  });

  it('serves public place autocomplete and categories from D1', async () => {
    const database = createDatabase({
      importedPlaceCategories: [
        { category: 'restaurant', count: 5 },
        { category: 'pharmacy', count: 3 },
      ],
    });
    const env = makeEnv(database);
    const autocomplete = await worker.fetch(
      new Request(
        'https://worker.test/api/v1/places/autocomplete?lat=-5.53&lng=-47.47&radiusKm=1&q=Lugar&category=restaurant',
      ),
      env,
    );

    expect(autocomplete.status).toBe(200);
    await expect(autocomplete.json()).resolves.toMatchObject([
      expect.objectContaining({ id: 'near', distanceKm: 0 }),
    ]);

    const categories = await worker.fetch(
      new Request('https://worker.test/api/v1/places/categories'),
      env,
    );
    expect(categories.status).toBe(200);
    await expect(categories.json()).resolves.toEqual([
      { category: 'restaurant', count: 5 },
      { category: 'pharmacy', count: 3 },
    ]);
  });

  it('rejects invalid public place-autocomplete parameters', async () => {
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/places/autocomplete?lat=91&lng=0'),
      makeEnv(),
    );

    expect(response.status).toBe(400);
    await expect(response.json()).resolves.toMatchObject({
      error: 'Parâmetros inválidos',
    });
  });

  it('serves imported-place AI suggestions and validates short queries', async () => {
    const env = makeEnv();
    const suggestion = await request('/import/places/ai-suggest?q=mercado', env);
    expect(suggestion.status).toBe(200);
    await expect(suggestion.json()).resolves.toMatchObject({
      message: 'Cloudflare AI não disponível',
      fallback: true,
    });

    const shortQuery = await request('/import/places/ai-suggest?q=oi', env);
    expect(shortQuery.status).toBe(400);
  });

  it('lists enabled app links publicly with parsed target queries', async () => {
    const database = createDatabase({
      appRouteLinks: [
        {
          key: 'client.request_car',
          sourcePath: '/client/request-car',
          targetPath: '/client/home',
          targetQuery: '{"rideRequest":"carro"}',
          audience: 'CLIENT',
          enabled: 1,
        },
      ],
    });
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/app-links'),
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual([
      {
        key: 'client.request_car',
        sourcePath: '/client/request-car',
        targetPath: '/client/home',
        targetQuery: { rideRequest: 'carro' },
        audience: 'CLIENT',
        enabled: true,
      },
    ]);
  });

  it('allows admins to create app links and rejects other roles', async () => {
    const database = createDatabase({ role: 'ADMIN' });
    const env = makeEnv(database);
    const response = await request(
      '/app-links/client.request_moto',
      env,
      {
        method: 'PUT',
        body: JSON.stringify({
          sourcePath: '/client/request-moto',
          targetPath: '/client/home',
          targetQuery: { rideRequest: 'moto' },
          audience: 'CLIENT',
        }),
      },
      'ADMIN',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      key: 'client.request_moto',
      targetQuery: { rideRequest: 'moto' },
      enabled: true,
    });
    expect(database.runs.some(({ sql }) => sql.includes('INSERT INTO "AppRouteLink"'))).toBe(true);

    const denied = await request(
      '/app-links/client.request_moto',
      makeEnv(),
      { method: 'PUT', body: JSON.stringify({}) },
      'CLIENT',
    );
    expect(denied.status).toBe(403);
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
    const env = makeEnv();
    env.CORS_ORIGIN = 'https://velodireto-passageiro.pages.dev';
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/services/ride-1/share-link', {
        method: 'OPTIONS',
        headers: {
          Origin: 'https://velodireto-passageiro.pages.dev',
          'Access-Control-Request-Method': 'DELETE',
        },
      }),
      env,
    );

    expect(response.status).toBe(204);
    expect(response.headers.get('Access-Control-Allow-Origin')).toBe(
      'https://velodireto-passageiro.pages.dev',
    );
    expect(response.headers.get('Access-Control-Allow-Methods')).toContain('DELETE');
  });

  it('allows the assigned provider to confirm arrival within 80 metres', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', name: 'João Teste' },
      providerLocation: {
        lat: -5.5093,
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
    expect(arrivalMessage?.sql).toContain('"automatedEvent"');
    expect(arrivalMessage?.values).toContain('O motorista João Teste já está lhe aguardando.');
    expect(arrivalMessage?.values.at(-4)).toMatch(/^DRIVER_ARRIVED:[0-9a-f-]{36}$/i);
    const arrivalTransition = database.runs.find(
      ({ sql }) => sql.includes('UPDATE "ServiceRequest"') && sql.includes('"arrivedAt" = ?'),
    );
    expect(arrivalTransition?.sql).toContain('"waitingStartedAt" = ?');
    expect(arrivalTransition?.sql).toContain('"waitingFreeUntil" = ?');
    expect(arrivalTransition?.sql).toContain('AND "providerId" = ?');
    const arrivalLocation = database.runs.find(
      ({ sql }) => sql.includes('INSERT OR IGNORE INTO "RideLocation"'),
    );
    expect(arrivalLocation?.sql).toContain(`"status"='ARRIVED'`);
    expect(arrivalLocation?.values).toEqual(
      expect.arrayContaining([-5.5093, -47.45]),
    );
  });

  it('rejects passenger GPS updates after a ride has ended', async () => {
    const database = createDatabase({
      role: 'CLIENT',
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'CANCELLED',
      },
    });
    const roomFetch = vi.fn();
    const env = makeEnv(database);
    env.RIDE_ROOMS = {
      idFromName: vi.fn(() => 'ride-1'),
      get: vi.fn(() => ({ fetch: roomFetch })),
    } as unknown as DurableObjectNamespace;

    const response = await request(
      '/services/ride-1/locations',
      env,
      {
        method: 'POST',
        body: JSON.stringify({
          points: [{
            id: 'client-location-1',
            lat: -5.5,
            lng: -47.4,
            capturedAt: new Date().toISOString(),
          }],
        }),
      },
      'CLIENT',
    );

    expect(response.status).toBe(409);
    expect(await response.json()).toMatchObject({
      error: 'A corrida não está ativa para compartilhar localização',
    });
    expect(roomFetch).not.toHaveBeenCalled();
    expect(
      database.runs.some(({ sql }) => sql.includes('INSERT OR IGNORE INTO "RideLocation"')),
    ).toBe(false);
  });

  it('rejects passenger GPS updates before a driver is assigned', async () => {
    const database = createDatabase({
      role: 'CLIENT',
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        providerId: null,
        status: 'ACCEPTED',
      },
    });

    const response = await request(
      '/services/ride-1/locations',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          points: [{
            id: 'client-location-1',
            lat: -5.5,
            lng: -47.4,
            capturedAt: new Date().toISOString(),
          }],
        }),
      },
      'CLIENT',
    );

    expect(response.status).toBe(409);
    expect(await response.json()).toMatchObject({
      error: 'A corrida não está ativa para compartilhar localização',
    });
    expect(database.runs).toEqual([]);
  });

  it('forwards active passenger GPS updates to the ride room', async () => {
    const database = createDatabase({
      role: 'CLIENT',
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
      },
    });
    const roomFetch = vi.fn(async () => new Response(JSON.stringify({
      accepted: true,
      recommendedIntervalSeconds: 5,
    })));
    const env = makeEnv(database);
    env.RIDE_ROOMS = {
      idFromName: vi.fn(() => 'ride-1'),
      get: vi.fn(() => ({ fetch: roomFetch })),
    } as unknown as DurableObjectNamespace;
    const capturedAt = new Date().toISOString();

    const response = await request(
      '/services/ride-1/locations',
      env,
      {
        method: 'POST',
        body: JSON.stringify({
          points: [{
            id: 'client-location-1',
            lat: -5.5,
            lng: -47.4,
            capturedAt,
            sequence: 1,
            streamId: 'native-passenger-test',
            accuracyM: 5,
          }],
        }),
      },
      'CLIENT',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      stored: 1,
      liveUpdates: true,
      recommendedIntervalSeconds: 5,
    });
    expect(roomFetch).toHaveBeenCalledOnce();
    expect(
      database.runs.some(({ sql }) => sql.includes('INSERT OR IGNORE INTO "RideLocation"')),
    ).toBe(true);
  });

  it('stores the latest authenticated client location', async () => {
    const database = createDatabase({ role: 'CLIENT' });
    const capturedAt = new Date().toISOString();
    const response = await request(
      '/users/me/location',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          lat: -5.5,
          lng: -47.4,
          accuracyM: 8,
          capturedAt,
        }),
      },
      'CLIENT',
      'client-user',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ accepted: true });
    const locationWrite = database.runs.find(({ sql }) =>
      sql.includes('INSERT INTO "ClientLocation"'),
    );
    expect(locationWrite?.values).toEqual([
      'client-user',
      -5.5,
      -47.4,
      8,
      capturedAt,
      expect.any(String),
    ]);
  });

  it('rejects invalid client location coordinates', async () => {
    const response = await request(
      '/users/me/location',
      makeEnv(createDatabase({ role: 'CLIENT' })),
      {
        method: 'POST',
        body: JSON.stringify({
          lat: 91,
          lng: -47.4,
          capturedAt: new Date().toISOString(),
        }),
      },
      'CLIENT',
      'client-user',
    );

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({
      error: 'Coordenadas de localização inválidas',
    });
  });

  it('rejects non-numeric client location coordinates', async () => {
    const response = await request(
      '/users/me/location',
      makeEnv(createDatabase({ role: 'CLIENT' })),
      {
        method: 'POST',
        body: JSON.stringify({
          lat: null,
          lng: '-47.4',
          capturedAt: new Date().toISOString(),
        }),
      },
      'CLIENT',
      'client-user',
    );

    expect(response.status).toBe(400);
  });

  it('does not allow non-client roles to update client location', async () => {
    const database = createDatabase({ role: 'PROVIDER' });
    const response = await request(
      '/users/me/location',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          lat: -5.5,
          lng: -47.4,
          capturedAt: new Date().toISOString(),
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(403);
    expect(database.runs).toEqual([]);
  });

  it('returns the ten-second native sync interval without an active ride', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', available: 1 },
    });

    const response = await request(
      '/providers/location',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          lat: -5.5,
          lng: -47.4,
          capturedAt: new Date().toISOString(),
          sequence: 1,
          streamId: 'native-driver-test',
          accuracyM: 5,
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      receivedLocation: {
        lat: -5.5,
        lng: -47.4,
        capturedAt: expect.any(String),
        receivedAt: expect.any(String),
      },
      locationSyncAccepted: true,
      locationStatePersisted: true,
      nativeSyncIntervalSeconds: 10,
    });
  });

  it('returns the one-second native interval and ride persistence acknowledgement', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', available: 1 },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        originLat: -5.51,
        originLng: -47.45,
      },
    });
    const env = makeEnv(database);
    env.RIDE_ROOMS = {
      idFromName: vi.fn(() => 'ride-1'),
      get: vi.fn(() => ({
        fetch: vi.fn(async () => new Response(JSON.stringify({
          accepted: true,
          duplicate: false,
          locationStatePersisted: true,
          recommendedIntervalSeconds: 5,
          shouldPersist: false,
        }))),
      })),
    } as unknown as DurableObjectNamespace;

    const response = await request(
      '/providers/location',
      env,
      {
        method: 'POST',
        body: JSON.stringify({
          lat: -5.5,
          lng: -47.4,
          capturedAt: new Date().toISOString(),
          sequence: 1,
          streamId: 'native-driver-test',
          accuracyM: 5,
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      locationSyncAccepted: true,
      locationStatePersisted: true,
      nativeSyncIntervalSeconds: 1,
    });
  });

  it('acknowledges the provider state saved by HTTP when ride history was not persisted', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', available: 1 },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        originLat: -5.51,
        originLng: -47.45,
      },
    });
    const env = makeEnv(database);
    env.RIDE_ROOMS = {
      idFromName: vi.fn(() => 'ride-1'),
      get: vi.fn(() => ({
        fetch: vi.fn(async () => new Response(JSON.stringify({
          accepted: true,
          duplicate: false,
          locationStatePersisted: false,
          recommendedIntervalSeconds: 5,
          shouldPersist: false,
        }))),
      })),
    } as unknown as DurableObjectNamespace;

    const response = await request(
      '/providers/location',
      env,
      {
        method: 'POST',
        body: JSON.stringify({
          lat: -5.5,
          lng: -47.4,
          capturedAt: new Date().toISOString(),
          sequence: 1,
          streamId: 'native-driver-test',
          accuracyM: 5,
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      locationSyncAccepted: true,
      locationStatePersisted: true,
      nativeSyncIntervalSeconds: 1,
    });
  });

  it('keeps the saved provider location fixed after arrival', async () => {
    const savedLocation = {
      lat: -5.5093,
      lng: -47.45,
      updatedAt: new Date().toISOString(),
    };
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: savedLocation,
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        category: 'moto',
        originLat: -5.51,
        originLng: -47.45,
      },
    });

    const response = await request(
      '/providers/location',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          lat: -5.6,
          lng: -47.5,
          capturedAt: new Date().toISOString(),
          sequence: 99,
          streamId: 'after-arrival',
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      ...savedLocation,
      locationFrozen: true,
      locationSyncAccepted: false,
      locationStatePersisted: false,
      nativeSyncIntervalSeconds: 30,
    });
    expect(
      database.runs.some(({ sql }) =>
        sql.includes('INSERT INTO "ProviderLocation"') ||
        sql.includes('INSERT OR IGNORE INTO "RideLocation"'),
      ),
    ).toBe(false);
  });

  it('rejects arrival outside 80 metres without changing the ride', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', name: 'João Teste' },
      providerLocation: {
        lat: -5.5092,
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

    expect(response.status).toBe(409);
    expect((await response.json()).error).toContain('distante');
    expect(database.serviceState?.status).toBe('ACCEPTED');
    expect(database.runs).toEqual([]);
  });

  it.each([
    [
      'an invalid GPS timestamp',
      {
        lat: -5.5093,
        lng: -47.45,
        updatedAt: 'not-a-date',
      },
    ],
    [
      'invalid GPS coordinates',
      {
        lat: Number.NaN,
        lng: -47.45,
        updatedAt: new Date().toISOString(),
      },
    ],
  ])('rejects arrival with %s without changing the ride', async (_label, providerLocation) => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', name: 'João Teste' },
      providerLocation,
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

    expect(response.status).toBe(409);
    expect(database.serviceState?.status).toBe('ACCEPTED');
    expect(database.runs).toEqual([]);
  });

  it('treats a repeated arrival as success without duplicating arrival effects', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', name: 'João Teste' },
      providerLocation: {
        lat: -5.5093,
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
    const env = makeEnv(database);
    const arrivalRequest = () =>
      request(
        '/services/ride-1/status',
        env,
        {
          method: 'POST',
          body: JSON.stringify({ status: 'ARRIVED' }),
        },
        'PROVIDER',
      );

    expect((await arrivalRequest()).status).toBe(200);
    const runsAfterFirstArrival = database.runs.length;
    expect((await arrivalRequest()).status).toBe(200);

    expect(database.runs).toHaveLength(runsAfterFirstArrival);
    expect(
      database.runs.filter(({ sql }) =>
        sql.includes('INSERT OR IGNORE INTO "RideChatMessage"'),
      ),
    ).toHaveLength(1);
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

  it('requires a connected Mercado Pago account before a provider can go online', async () => {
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
        locationUpdatedAt: new Date().toISOString(),
        mercadoPagoPointAccountId: null,
        mercadoPagoPointCredentialsEncrypted: null,
      },
    });
    const env = makeEnv(database);

    const response = await request(
      '/providers/availability',
      env,
      { method: 'PATCH', body: JSON.stringify({ available: true }) },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'PROVIDER_NOT_READY',
      error: 'Conecte sua conta Mercado Pago em Maquininha Point para receber pagamentos Pix.',
    });
  });

  it('returns provider verification assets with their content types', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: {
        status: 'PENDING',
        assets: JSON.stringify([
          {
            id: 'asset-front',
            type: 'ID_FRONT',
            contentType: 'image/jpeg',
            reviewStatus: 'REJECTED',
            reviewReason: 'Imagem ilegível',
            reviewedAt: '2026-12-01T10:00:00.000Z',
            createdAt: '2026-12-01T09:00:00.000Z',
          },
          {
            id: 'asset-video',
            type: 'VEHICLE_VIDEO',
            contentType: 'video/mp4',
            reviewStatus: 'IN_REVIEW',
            reviewReason: null,
            reviewedAt: null,
            createdAt: '2026-12-01T09:00:00.000Z',
          },
        ]),
      },
    });

    const response = await request('/verification/me', makeEnv(database), {}, 'PROVIDER');

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      status: 'PENDING',
      assets: [
        {
          id: 'asset-front',
          type: 'ID_FRONT',
          contentType: 'image/jpeg',
          reviewStatus: 'REJECTED',
          reviewReason: 'Imagem ilegível',
          reviewedAt: '2026-12-01T10:00:00.000Z',
          createdAt: '2026-12-01T09:00:00.000Z',
        },
        {
          id: 'asset-video',
          type: 'VEHICLE_VIDEO',
          contentType: 'video/mp4',
          reviewStatus: 'IN_REVIEW',
          reviewReason: null,
          reviewedAt: null,
          createdAt: '2026-12-01T09:00:00.000Z',
        },
      ],
      requiredAssets: [
        'ID_FRONT',
        'ID_BACK',
        'VEHICLE_DOCUMENT',
        'VEHICLE_PHOTO',
        'VEHICLE_VIDEO',
      ],
    });
    expect(
      database.statements.some((sql) =>
        sql.includes(`'reviewStatus',a."reviewStatus"`) &&
        sql.includes(`'reviewReason',a."reviewReason"`),
      ),
    ).toBe(true);
  });

  it('serves a provider document image only to its authenticated owner', async () => {
    const bytes = new Uint8Array([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    ]);
    const database = createDatabase({
      role: 'PROVIDER',
      verification: {
        s3Key: 'verification/test-user/id-front.png',
        contentType: 'image/png',
        sizeBytes: bytes.length,
      },
    });
    const env = makeEnv(database);
    const get = vi.fn(async () => ({
      arrayBuffer: async () => new Blob([bytes]).arrayBuffer(),
      body: new Blob([bytes]).stream(),
      size: bytes.length,
      httpMetadata: { contentType: 'image/png' },
    }));
    env.ASSETS_BUCKET = { get } as unknown as Env['ASSETS_BUCKET'];

    const response = await request(
      '/verification/provider/assets/ID_FRONT/content',
      env,
      {},
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('content-type')).toBe('image/png');
    expect(response.headers.get('cache-control')).toBe('private, no-store');
    expect(new Uint8Array(await response.arrayBuffer())).toEqual(bytes);
    expect(get).toHaveBeenCalledWith('verification/test-user/id-front.png');
    expect(
      database.statements.some(
        (sql) => sql.includes('c."userId"=?') && sql.includes('a."type"=?'),
      ),
    ).toBe(true);
  });

  it('does not read a provider asset for non-provider users', async () => {
    const database = createDatabase({ role: 'CLIENT' });
    const env = makeEnv(database);
    const get = vi.fn();
    env.ASSETS_BUCKET = { get } as unknown as Env['ASSETS_BUCKET'];

    const response = await request(
      '/verification/provider/assets/ID_FRONT/content',
      env,
      {},
      'CLIENT',
    );

    expect(response.status).toBe(403);
    expect(get).not.toHaveBeenCalled();
  });

  it('creates a short-lived URL for the provider-owned document and serves it without a session', async () => {
    const bytes = new Uint8Array([0x25, 0x50, 0x44, 0x46]);
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
      verificationAssets: [{
        id: 'asset-doc',
        type: 'VEHICLE_DOCUMENT',
        s3Key: 'verification/test-user/asset-doc',
        contentType: 'application/pdf',
        sizeBytes: bytes.length,
        reviewStatus: 'IN_REVIEW',
      }],
    });
    const env = makeEnv(database);
    env.ASSETS_BUCKET = {
      head: vi.fn(async () => ({ size: bytes.length })),
      get: vi.fn(async () => ({
        body: new Blob([bytes]).stream(),
        size: bytes.length,
        httpMetadata: { contentType: 'application/pdf' },
      })),
    } as unknown as Env['ASSETS_BUCKET'];

    const urlResponse = await request(
      '/verification/provider/assets/asset-doc/url',
      env,
      {},
      'PROVIDER',
    );
    expect(urlResponse.status).toBe(200);
    const { url } = await urlResponse.json() as { url: string };
    expect(url).toContain('/api/v1/verification/assets/download?token=');

    const downloadResponse = await worker.fetch(new Request(url), env);
    expect(downloadResponse.status).toBe(200);
    expect(downloadResponse.headers.get('content-type')).toBe('application/pdf');
    expect(downloadResponse.headers.get('cache-control')).toBe('private, no-store');
    expect(new Uint8Array(await downloadResponse.arrayBuffer())).toEqual(bytes);
  });

  it('keeps the existing required assets for delivery drivers', async () => {
    const database = createDatabase({ role: 'DELIVERY_DRIVER' });
    const response = await request(
      '/verification/me',
      makeEnv(database),
      {},
      'DELIVERY_DRIVER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      requiredAssets: ['ID_FRONT', 'ID_BACK', 'VEHICLE_PHOTO', 'VEHICLE_VIDEO'],
    });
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
    const env = makeEnv(database);
    env.RIDE_POINT_ONLY = 'true';

    const response = await request('/payments/mercadopago-point/provider/status', env, {}, 'PROVIDER');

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

  it('retires non-Point payment APIs when Point-only mode is enabled', async () => {
    const env = makeEnv();
    env.RIDE_POINT_ONLY = 'true';

    const response = await request('/payments/connect/onboard', env, {}, 'PROVIDER');

    expect(response.status).toBe(410);
    await expect(response.json()).resolves.toMatchObject({
      code: 'STRIPE_FLOW_RETIRED',
    });
  });

  it('serves Stripe Connect return pages without requiring authentication', async () => {
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/payments/connect/refresh'),
      makeEnv(),
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('Cache-Control')).toBe('no-store');
    expect(response.headers.get('Content-Type')).toContain('text/html');
    await expect(response.text()).resolves.toContain('Este link expirou');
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

  it('creates a trip-lifetime share link while storing only its token hash', async () => {
    const database = createDatabase({
      role: 'CLIENT',
      service: {
        id: 'ride-1',
        clientId: 'test-user',
        status: 'IN_PROGRESS',
      },
    });

    const response = await request('/services/ride-1/share-link', makeEnv(database), { method: 'POST' });
    const result = (await response.json()) as { url: string };
    const token = new URL(result.url).pathname.split('/').pop() ?? '';
    const hashBytes = await webcrypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
    const tokenHash = Buffer.from(hashBytes).toString('hex');

    expect(response.status).toBe(201);
    expect(result).toMatchObject({
      url: `https://velodireto-passageiro.pages.dev/ride-share/${token}`,
    });
    expect(response.headers.get('cache-control')).toBe('no-store, private');
    expect(token).toMatch(/^[a-f0-9]{64}$/);
    expect(database.rideShareBindings[0][2]).toBe(tokenHash);
    expect(database.rideShareBindings[0][2]).not.toBe(token);
    expect(new Date(String(database.rideShareBindings[0][3])).getUTCFullYear()).toBe(9999);
  });

  it('revokes a passenger share link and returns only location and progress to a valid token', async () => {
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
        driverName: 'Motorista',
        driverAvatarUrl: 'https://example.test/avatar.png',
        vehicleType: 'carro',
        vehicleModel: 'Argo',
        vehicleColor: 'Branco',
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
    expect(trackingBody).toEqual({
      status: 'IN_PROGRESS',
      originLat: -5.5,
      originLng: -47.4,
      destLat: -5.6,
      destLng: -47.5,
      stops: [{ lat: -5.55, lng: -47.45, completed: false }],
      currentLocation: {
        lat: -5.51,
        lng: -47.41,
        heading: 90,
      },
    });
    expect(trackingBody).not.toHaveProperty('originAddress');
    expect(trackingBody).not.toHaveProperty('destAddress');
    expect(trackingBody).not.toHaveProperty('driver');
    expect(trackingBody).not.toHaveProperty('clientId');
    expect(trackingResponse.headers.get('cache-control')).toBe('no-store, private');
    expect(trackingResponse.headers.get('referrer-policy')).toBe('no-referrer');
    expect(trackingResponse.headers.get('x-robots-tag')).toBe('noindex, nofollow');
    expect(revokeResponse.status).toBe(204);
    expect(revokeResponse.headers.get('cache-control')).toBe('no-store, private');
    expect(database.statements.some((sql) => sql.includes('UPDATE "RideShareAccess" SET "revokedAt"=?'))).toBe(true);
    expect(tokenHash).toHaveLength(64);
  });

  it.each(['COMPLETED', 'CANCELLED'])(
    'expires public access after a %s ride',
    async (status) => {
      const token = 'b'.repeat(64);
      const database = createDatabase({
        trackedRide: {
          id: 'ride-1',
          status,
        },
      });

      const response = await worker.fetch(
        new Request(`https://worker.test/api/v1/public/track/${token}`),
        makeEnv(database),
      );

      expect(response.status).toBe(404);
      expect(await response.json()).toEqual({
        error: 'Link de acompanhamento inválido ou expirado.',
      });
      expect(response.headers.get('cache-control')).toBe('no-store, private');
      expect(response.headers.get('x-robots-tag')).toBe('noindex, nofollow');
      expect(database.runs.some(({ sql }) => sql.includes('UPDATE "RideShareAccess" SET "expiresAt"=?'))).toBe(true);
    },
  );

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

  it('allows the assigned driver to share the ride, revoke links, and send SOS', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', name: 'Motorista' },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        clientName: 'Passageiro',
        status: 'IN_PROGRESS',
      },
      trustedContacts: [{ phone: '+5599999999999' }],
    });
    const env = makeEnv(database);
    env.TWILIO_ACCOUNT_SID = 'AC123';
    env.TWILIO_AUTH_TOKEN = 'twilio-secret';
    env.TWILIO_FROM_NUMBER = '+5511111111111';
    vi.stubGlobal('fetch', vi.fn(async () => new Response('{}', { status: 201 })));

    const shareResponse = await request(
      '/services/ride-1/share-link',
      env,
      { method: 'POST' },
      'PROVIDER',
    );
    const revokeResponse = await request(
      '/services/ride-1/share-link',
      env,
      { method: 'DELETE' },
      'PROVIDER',
    );
    const sosResponse = await request(
      '/services/ride-1/sos',
      env,
      { method: 'POST' },
      'PROVIDER',
    );

    expect(shareResponse.status).toBe(201);
    expect(revokeResponse.status).toBe(204);
    expect(sosResponse.status).toBe(202);
    expect(database.rideShareBindings).toHaveLength(2);
  });

  it('denies a provider who is not assigned to the ride', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'other-provider' },
      service: {
        id: 'ride-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
      },
      trustedContacts: [{ phone: '+5599999999999' }],
    });

    const shareResponse = await request(
      '/services/ride-1/share-link',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );
    const sosResponse = await request(
      '/services/ride-1/sos',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(shareResponse.status).toBe(404);
    expect(sosResponse.status).toBe(404);
    expect(database.rideShareBindings).toHaveLength(0);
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

  it('reconciles an active ride Point order to PAID when status is requested', async () => {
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
      service: {
        id: 'ride-point-status-1',
        providerId: 'provider-1',
        clientId: 'test-user',
        status: 'IN_PROGRESS',
        category: 'carro',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        finalAmount: 20,
        pointTender: 'PIX',
      },
      provider: {
        id: 'provider-1',
        userId: 'driver-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
      paymentTransaction: {
        id: 'point-transaction-status-1',
        serviceRequestId: 'ride-point-status-1',
        method: 'MERCADOPAGO_POINT',
        status: 'PENDING',
        amount: 20,
        idempotencyKey: 'ride-point-status-idempotency',
        providerPayload: JSON.stringify({
          provider: 'mercadopago_point',
          providerIdempotencyKey: 'ride-point-status-provider-key',
        }),
        externalId: 'order-point-status-1',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const fetchMock = vi.fn(async () =>
      Response.json({
        id: 'order-point-status-1',
        status: 'processed',
        status_detail: 'accredited',
        external_reference: 'ride-point-status-1',
        transactions: {
          payments: [{ status: 'approved', amount: '20.00' }],
        },
      }),
    );
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/payments/mercadopago-point/rides/ride-point-status-1/point-order',
      env,
      { method: 'GET' },
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      serviceId: 'ride-point-status-1',
      orderId: 'order-point-status-1',
      paymentStatus: 'PAID',
    });
    expect(fetchMock).toHaveBeenCalledOnce();
    expect(database.runs.some(
      ({ sql, values }) =>
        sql.includes('UPDATE "ServiceRequest" SET "paymentStatus"=?') &&
        values[0] === 'PAID',
    )).toBe(true);
  });

  it('reconciles a paid ride Point order from the signed webhook and publishes immediately', async () => {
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
      service: {
        id: 'ride-point-webhook-1',
        providerId: 'provider-1',
        clientId: 'test-user',
        status: 'IN_PROGRESS',
        category: 'carro',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        finalAmount: 20,
        pointTender: 'PIX',
      },
      provider: {
        id: 'provider-1',
        userId: 'driver-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
      paymentTransaction: {
        id: 'point-transaction-webhook-1',
        serviceRequestId: 'ride-point-webhook-1',
        method: 'MERCADOPAGO_POINT',
        status: 'PENDING',
        amount: 20,
        idempotencyKey: 'ride-point-webhook-idempotency',
        providerPayload: JSON.stringify({
          provider: 'mercadopago_point',
          providerIdempotencyKey: 'ride-point-webhook-provider-key',
        }),
        externalId: 'order-point-webhook-1',
      },
    });
    const env = makeEnv(database);
    const webhookSecret = 'point-webhook-secret';
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    env.MERCADOPAGO_POINT_WEBHOOK_SECRET = webhookSecret;
    const publishedEvents: Array<Record<string, unknown>> = [];
    env.RIDE_ROOMS = {
      idFromName: (name: string) => name,
      get: () => ({
        fetch: async (publishedRequest: Request) => {
          publishedEvents.push(await publishedRequest.json() as Record<string, unknown>);
          return new Response('ok');
        },
      }),
    } as unknown as DurableObjectNamespace;
    const fetchMock = vi.fn(async () =>
      Response.json({
        id: 'order-point-webhook-1',
        status: 'processed',
        status_detail: 'accredited',
        external_reference: 'ride-point-webhook-1',
        transactions: {
          payments: [{ status: 'approved', amount: '20.00' }],
        },
      }),
    );
    vi.stubGlobal('fetch', fetchMock);

    const dataId = 'order-point-webhook-1';
    const requestId = 'point-webhook-request-1';
    const timestamp = String(Math.floor(Date.now() / 1000));
    const manifest = mercadoPagoSignatureManifest(dataId, requestId, timestamp);
    const key = await webcrypto.subtle.importKey(
      'raw',
      new TextEncoder().encode(webhookSecret),
      { name: 'HMAC', hash: 'SHA-256' },
      false,
      ['sign'],
    );
    const signature = Buffer.from(
      await webcrypto.subtle.sign(
        'HMAC',
        key,
        new TextEncoder().encode(manifest),
      ),
    ).toString('hex');
    const response = await worker.fetch(
      new Request('https://worker.test/api/v1/payments/webhooks/mercadopago/point', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-request-id': requestId,
          'x-signature': `ts=${timestamp},v1=${signature}`,
        },
        body: JSON.stringify({ type: 'order', data: { id: dataId } }),
      }),
      env,
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({ received: true });
    expect(fetchMock).toHaveBeenCalledOnce();
    expect(database.runs.some(
      ({ sql, values }) =>
        sql.includes('UPDATE "PaymentTransaction" SET "status"=?') &&
        values[0] === 'PAID',
    )).toBe(true);
    expect(database.runs.some(
      ({ sql, values }) =>
        sql.includes('UPDATE "ServiceRequest" SET "paymentStatus"=?') &&
        values[0] === 'PAID',
    )).toBe(true);
    expect(publishedEvents).toContainEqual({
      event: 'service:payment',
      data: {
        serviceId: 'ride-point-webhook-1',
        paymentStatus: 'PAID',
      },
    });
  });

  it('stores sanitized Mercado Pago reasons when a Point order is rejected', async () => {
    const encryptionKey = 'f'.repeat(64);
    const credentials = await encryptPointCredentials(
      {
        accessToken: 'test-access-token',
        refreshToken: 'test-refresh-token',
        expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
      },
      encryptionKey,
    );
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-point-rejected',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        finalAmount: 15.49,
        category: 'carro',
        pointTender: 'CREDIT',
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
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue(
        Response.json(
          {
            error: 'bad_request',
            message: 'Invalid marketplace fee',
            cause: [{ code: 'invalid_marketplace_fee', description: 'Fee not allowed' }],
            access_token: 'must-not-be-persisted',
          },
          { status: 400, headers: { 'x-request-id': 'mp-request-123' } },
        ),
      ),
    );
    const consoleError = vi.spyOn(console, 'error').mockImplementation(() => {});

    const response = await request(
      '/payments/mercadopago-point/rides/ride-point-rejected/point-order',
      env,
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(502);
    await expect(response.json()).resolves.toMatchObject({
      code: 'POINT_ORDER_REJECTED',
    });
    const paymentUpdate = database.runs.find(({ sql }) =>
      sql.includes('UPDATE "PaymentTransaction" SET "status"=?'),
    );
    const storedPayload = JSON.parse(String(paymentUpdate?.values[1]));
    expect(storedPayload).toMatchObject({
      error: 'http_400',
      diagnostic: {
        httpStatus: 400,
        requestId: 'mp-request-123',
        error: 'bad_request',
        cause: [{ code: 'invalid_marketplace_fee', description: 'Fee not allowed' }],
      },
    });
    expect(JSON.stringify(storedPayload)).not.toContain('must-not-be-persisted');
    expect(consoleError).toHaveBeenCalledWith(
      'Mercado Pago recusou cobrança Point',
      expect.objectContaining({ error: 'bad_request', httpStatus: 400 }),
    );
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

  it('switches the Point ride to cash with only the provider action', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      service: {
        id: 'ride-point-cash-1',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        pointCashFallbackStatus: null,
        finalAmount: 20,
      },
      provider: { id: 'provider-1', userId: 'test-user' },
    });
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);
    const publishedEvents: Array<Record<string, unknown>> = [];
    const env = makeEnv(database);
    env.RIDE_ROOMS = {
      idFromName: (name: string) => name,
      get: () => ({
        fetch: async (publishedRequest: Request) => {
          publishedEvents.push(await publishedRequest.json() as Record<string, unknown>);
          return new Response('ok');
        },
      }),
    } as unknown as DurableObjectNamespace;

    const response = await request(
      '/payments/mercadopago-point/rides/ride-point-cash-1/payment-method',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ method: 'CASH' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      serviceId: 'ride-point-cash-1',
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      pointCashFallbackStatus: 'ACCEPTED',
    });
    expect(publishedEvents).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          event: 'service:payment-method',
          data: expect.objectContaining({
            serviceId: 'ride-point-cash-1',
            paymentMethod: 'CASH',
            updatedAt: expect.any(String),
          }),
        }),
      ]),
    );
    expect(database.runs.some(({ sql }) => sql.includes('INSERT INTO "PaymentTransaction"'))).toBe(false);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('changes an accepted Point ride to pending cash only after order cancellation is verified', async () => {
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
      service: {
        id: 'ride-point-cash-2',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        finalAmount: 20,
        pointCashFallbackStatus: 'REQUESTED',
      },
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
      paymentTransaction: {
        id: 'point-transaction-1',
        serviceRequestId: 'ride-point-cash-2',
        method: 'MERCADOPAGO_POINT',
        status: 'PENDING',
        amount: 20,
        externalId: 'point-order-2',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const order = (status: string) => ({
      id: 'point-order-2',
      status,
      external_reference: 'ride-point-cash-2',
      currency_id: 'BRL',
      transactions: { payments: [{ amount: '20.00', status: 'pending' }] },
    });
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(Response.json(order('created')))
      .mockResolvedValueOnce(new Response(null, { status: 200 }))
      .mockResolvedValueOnce(Response.json(order('cancelled')));
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/payments/mercadopago-point/rides/ride-point-cash-2/cash-fallback-response',
      env,
      { method: 'POST', body: JSON.stringify({ accept: true }) },
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      paymentMethod: 'CASH',
      paymentStatus: 'PENDING',
      pointCashFallbackStatus: 'ACCEPTED',
    });
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(new Headers(fetchMock.mock.calls[1]?.[1]?.headers).get('X-Idempotency-Key')).toBeTruthy();
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('UPDATE "ServiceRequest" SET "paymentMethod"=?') &&
      values.includes('CASH') &&
      values.includes('ACCEPTED'),
    )).toBe(true);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('UPDATE "PointPayment"') && values.includes('FAILED'),
    )).toBe(true);
  });

  it('lets the provider switch Point to debit after verifying cancellation', async () => {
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
        id: 'ride-point-debit-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_POINT',
        pointTender: 'PIX',
        paymentStatus: 'PENDING',
        pointCashFallbackStatus: null,
        finalAmount: 20,
      },
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
      paymentTransaction: {
        id: 'point-transaction-debit-1',
        serviceRequestId: 'ride-point-debit-1',
        method: 'MERCADOPAGO_POINT',
        status: 'PENDING',
        amount: 20,
        externalId: 'point-order-debit-1',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const order = (status: string) => ({
      id: 'point-order-debit-1',
      status,
      external_reference: 'ride-point-debit-1',
      currency_id: 'BRL',
      transactions: { payments: [{ amount: '20.00', status: 'pending' }] },
    });
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(Response.json(order('created')))
      .mockResolvedValueOnce(new Response(null, { status: 200 }))
      .mockResolvedValueOnce(Response.json(order('cancelled')));
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/payments/mercadopago-point/rides/ride-point-debit-1/payment-method',
      env,
      {
        method: 'POST',
        body: JSON.stringify({
          method: 'MERCADOPAGO_POINT',
          pointTender: 'DEBIT',
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      paymentMethod: 'MERCADOPAGO_POINT',
      pointTender: 'DEBIT',
      paymentStatus: 'PENDING',
      pointCashFallbackStatus: null,
    });
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(
      database.runs.some(
        ({ sql, values }) =>
          sql.includes('UPDATE "ServiceRequest" SET "paymentMethod"=?') &&
          values.includes('MERCADOPAGO_POINT') &&
          values.includes('DEBIT'),
      ),
    ).toBe(true);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT INTO "AuditLog"') &&
      values.includes('POINT_TENDER_CHANGED_BY_PROVIDER'),
    )).toBe(true);
  });

  it('keeps the ride on Point when cancellation cannot be verified', async () => {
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
        id: 'ride-point-cash-3',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_POINT',
        pointTender: 'PIX',
        paymentStatus: 'PENDING',
        pointCashFallbackStatus: null,
        finalAmount: 20,
      },
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
      paymentTransaction: {
        id: 'point-transaction-3',
        serviceRequestId: 'ride-point-cash-3',
        method: 'MERCADOPAGO_POINT',
        status: 'PENDING',
        amount: 20,
        externalId: 'point-order-3',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const order = {
      id: 'point-order-3',
      status: 'created',
      external_reference: 'ride-point-cash-3',
      currency_id: 'BRL',
      transactions: { payments: [{ amount: '20.00', status: 'pending' }] },
    };
    vi.stubGlobal(
      'fetch',
      vi.fn()
        .mockResolvedValueOnce(Response.json(order))
        .mockResolvedValueOnce(new Response(null, { status: 502 }))
        .mockResolvedValueOnce(Response.json(order)),
    );

    const response = await request(
      '/payments/mercadopago-point/rides/ride-point-cash-3/payment-method',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ method: 'CASH' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'POINT_ORDER_CANCELLATION_UNCONFIRMED',
    });
    expect(database.runs.some(({ sql }) =>
      sql.includes('UPDATE "ServiceRequest" SET "paymentMethod"=?'),
    )).toBe(false);
    expect(database.runs.some(({ sql }) =>
      sql.includes('"pointCashFallbackStatus"=?') &&
      sql.includes('"pointCashFallbackRespondedAt"=NULL'),
    )).toBe(true);
  });

  it('does not allow a passenger to change an assigned Point ride unilaterally', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-point-change-1',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        paymentExternalId: null,
      },
    });

    const response = await request(
      '/services/ride-point-change-1/payment-method',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ method: 'CASH' }) },
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'PAYMENT_METHOD_CHANGE_UNAVAILABLE',
    });
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "ServiceRequest" SET "paymentMethod"'))).toBe(false);
  });

  it('starts a Point ride without adding a waiting fee after five minutes', async () => {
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
        waitingStartedAt: new Date(Date.now() - 6 * 60_000).toISOString(),
        finalAmount: 20,
      },
      provider: { id: 'provider-1', userId: 'test-user' },
    });

    const response = await request(
      '/services/ride-point-1/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'IN_PROGRESS', pin: '1234' }) },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "ServiceRequest" SET "status" = ?'))).toBe(true);
    expect(database.runs.some(({ sql }) =>
      sql.includes('"finalAmount"') && sql.includes('+'),
    )).toBe(false);
    expect(database.runs.some(({ sql }) =>
      sql.includes('"waitingFee" = 0') && sql.includes('"waitingChargedAt" = NULL'),
    )).toBe(true);
  });

  it('returns completed paid rides that still need a provider review', async () => {
    const clientAvatarUrl = 'data:image/jpeg;base64,/9j/2Q==';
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
          clientAvatarUrl,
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
            avatarUrl: clientAvatarUrl,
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
    expect(activeRequestsQuery).toContain('u."avatarUrl" AS "clientAvatarUrl"');
    expect(activeRequestsQuery).toContain('NOT EXISTS');
  });

  it('hides the passenger photo from provider offers until acceptance', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', active: true },
      activeRequests: [
        {
          offerId: 'offer-pending',
          offerStatus: 'PENDING',
          id: 'ride-offered',
          clientId: 'client-1',
          providerId: null,
          status: 'OFFERED',
          clientName: 'Mariana Silva',
          clientAvatarUrl: 'data:image/jpeg;base64,/9j/2Q==',
        },
      ],
    });

    const response = await request(
      '/providers/active-requests',
      makeEnv(database),
      {},
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        status: 'PENDING',
        service: {
          client: {
            name: 'Mariana Silva',
            avatarUrl: null,
          },
        },
      },
    ]);
  });

  it('returns completed unpaid Point rides so the provider can recover payment', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', active: true },
      activeRequests: [
        {
          offerId: 'offer-point-1',
          offerStatus: 'ACCEPTED',
          id: 'ride-point-1',
          clientId: 'client-1',
          providerId: 'provider-1',
          status: 'COMPLETED',
          paymentMethod: 'MERCADOPAGO_POINT',
          paymentStatus: 'PENDING',
        },
      ],
    });

    const response = await request(
      '/providers/active-requests',
      makeEnv(database),
      {},
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        status: 'ACCEPTED',
        service: {
          id: 'ride-point-1',
          status: 'COMPLETED',
          paymentMethod: 'MERCADOPAGO_POINT',
          paymentStatus: 'PENDING',
        },
      },
    ]);
    const activeRequestsQuery = database.statements.find((sql) =>
      sql.includes('clientCompletedTrips'),
    );
    expect(activeRequestsQuery).toContain(
      `sr."status"='COMPLETED' AND sr."paymentStatus"='PENDING'`,
    );
  });

  it('includes an active early-dropoff proposal in provider active rides', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', active: true },
      cancellationProposal: {
        id: 'dropoff-proposal-1',
        serviceRequestId: 'ride-in-progress',
        providerId: 'provider-1',
        clientId: 'client-1',
        status: 'PROVIDER_APPROVAL_PENDING',
        reason: 'Passageiro solicitou desembarque antecipado',
        amountCents: 3200,
        requestType: 'EARLY_DROPOFF',
      },
      activeRequests: [
        {
          offerId: 'offer-1',
          offerStatus: 'ACCEPTED',
          id: 'ride-in-progress',
          clientId: 'client-1',
          providerId: 'provider-1',
          status: 'IN_PROGRESS',
        },
      ],
    });

    const response = await request(
      '/providers/active-requests',
      makeEnv(database),
      {},
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        service: {
          id: 'ride-in-progress',
          cancellationProposal: {
            id: 'dropoff-proposal-1',
            status: 'PROVIDER_APPROVAL_PENDING',
            requestType: 'EARLY_DROPOFF',
            amountCents: 3200,
          },
        },
      },
    ]);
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
    const historyQuery = database.statements.find((sql) => sql.includes('_acceptedOfferPrice'));
    expect(historyQuery).toContain('sr."originAddress"');
    expect(historyQuery).not.toContain('sr.*');
    expect(historyQuery).not.toContain('? IS NULL OR');
  });

  it('returns only client history card fields without loading notified drivers per ride', async () => {
    const database = createDatabase({
      clientServices: [
        {
          id: 'ride-1',
          clientId: 'test-user',
          destAddress: 'Centro',
          status: 'COMPLETED',
          createdAt: '2026-11-02T12:00:00.000Z',
          suggestedPrice: 25,
          paymentStatus: 'PAID',
          paymentMethod: 'CASH',
          originAddress: 'Rua de origem',
        },
      ],
    });

    const response = await request('/services', makeEnv(database));

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        id: 'ride-1',
        destAddress: 'Centro',
        status: 'COMPLETED',
        createdAt: '2026-11-02T12:00:00.000Z',
        suggestedPrice: 25,
        paymentStatus: 'PAID',
        paymentMethod: 'CASH',
        notifiedDrivers: [],
      },
    ]);
    const historyQuery = database.statements.find(
      (sql) => sql.includes('FROM "ServiceRequest"') && sql.includes('WHERE "clientId"=?'),
    );
    expect(historyQuery).toContain('"destAddress"');
    expect(historyQuery).not.toContain('SELECT *');
    expect(
      database.statements.some(
        (sql) => sql.includes('FROM "ServiceOffer" WHERE "serviceRequestId"=?'),
      ),
    ).toBe(false);
  });

  it('returns the provider GPS route and actual trip metrics for an owned ride', async () => {
    const startedAt = '2026-11-02T12:00:00.000Z';
    const completedAt = '2026-11-02T12:05:00.000Z';
    const database = createDatabase({
      role: 'PROVIDER',
      historyDetail: { pinVerifiedAt: startedAt, updatedAt: completedAt },
      rideLocations: [
        {
          lat: -5.53,
          lng: -47.47,
          capturedAt: startedAt,
        },
        {
          lat: -5.53,
          lng: -47.469,
          capturedAt: completedAt,
        },
      ],
    });

    const response = await request('/providers/history/ride-1', makeEnv(database), {}, 'PROVIDER');
    const result = (await response.json()) as {
      routePoints: Array<{ lat: number; lng: number; capturedAt: string }>;
      distanceKm: number | null;
      durationSeconds: number | null;
      startedAt: string | null;
      completedAt: string | null;
    };

    expect(response.status).toBe(200);
    expect(result.routePoints).toHaveLength(2);
    expect(result.distanceKm).toBeCloseTo(0.11, 2);
    expect(result.durationSeconds).toBe(300);
    expect(result.startedAt).toBe(startedAt);
    expect(result.completedAt).toBe(completedAt);
    expect(response.headers.get('Cache-Control')).toBe('no-store, private');

    const accessQuery = database.statements.find((sql) => sql.includes('JOIN "Provider" p'));
    expect(accessQuery).toContain('sr."id"=?');
    expect(accessQuery).toContain('p."userId"=?');
    const locationQuery = database.statements.find((sql) => sql.includes('FROM "RideLocation" rl'));
    expect(locationQuery).toContain('rl."serviceRequestId"=?');
    expect(locationQuery).toContain('rl."userId"=?');
    expect(locationQuery).toContain(`rl."role"='PROVIDER'`);
    expect(locationQuery).toContain('LIMIT ?');
  });

  it('does not expose provider GPS routes to clients or non-owning providers', async () => {
    const database = createDatabase({ role: 'PROVIDER' });
    const clientDatabase = createDatabase({ role: 'CLIENT' });

    const clientResponse = await request(
      '/providers/history/ride-1',
      makeEnv(clientDatabase),
      {},
      'CLIENT',
    );
    const missingRideResponse = await request(
      '/providers/history/ride-1',
      makeEnv(database),
      {},
      'PROVIDER',
    );

    expect(clientResponse.status).toBe(403);
    expect(missingRideResponse.status).toBe(404);
  });

  it('does not substitute planned distance when a ride has no GPS samples', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      historyDetail: {
        pinVerifiedAt: '2026-11-02T12:00:00.000Z',
        updatedAt: '2026-11-02T12:05:00.000Z',
      },
    });

    const response = await request(
      '/providers/history/ride-1',
      makeEnv(database),
      {},
      'PROVIDER',
    );
    const result = (await response.json()) as {
      routePoints: unknown[];
      distanceKm: number | null;
      durationSeconds: number | null;
      startedAt: string | null;
      completedAt: string | null;
    };

    expect(response.status).toBe(200);
    expect(result).toEqual({
      serviceRequestId: 'ride-1',
      routePoints: [],
      distanceKm: null,
      durationSeconds: null,
      startedAt: null,
      completedAt: null,
    });
  });

  it('calculates provider earnings and tracked work metrics from accepted completed rides', async () => {
    const dayStart = new Date(Date.now() - 10 * 60_000);
    const start = dayStart.toISOString();
    const end = new Date(dayStart.getTime() + 60_000).toISOString();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      earningSummary: {
        completedTrips: 1,
        paidCents: 2000,
        pendingCents: 0,
        todayCompletedTrips: 1,
        todayNetCents: 1950,
        todayReceivedCents: 2000,
      },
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
    const earningsQuery = database.statements.find((sql) => sql.includes('"paidCents"'));
    expect(earningsQuery).toContain('COUNT(*) AS "completedTrips"');
    expect(earningsQuery).toContain('SUM(CASE WHEN');
    expect(earningsQuery).not.toContain('SELECT so."id" AS "offerId"');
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

  it('allows clients to update their profile avatar through the user route', async () => {
    const database = createDatabase();
    const response = await request(
      '/users/me/avatar',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({ avatarUrl: 'data:image/jpeg;base64,/9j/2Q==' }),
      },
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({
      avatarUrl: 'data:image/jpeg;base64,/9j/2Q==',
    });
    expect(
      database.runs.some(({ values }) => values.includes('CLIENT_AVATAR_UPDATED')),
    ).toBe(true);
  });

  it('allows store owners to update their profile avatar through the user route', async () => {
    const database = createDatabase({ role: 'STORE_OWNER' });
    const response = await request(
      '/users/me/avatar',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({ avatarUrl: 'data:image/jpeg;base64,/9j/2Q==' }),
      },
      'STORE_OWNER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({
      avatarUrl: 'data:image/jpeg;base64,/9j/2Q==',
    });
    expect(
      database.runs.some(({ values }) => values.includes('STORE_OWNER_AVATAR_UPDATED')),
    ).toBe(true);
  });

  it('does not allow administrators to update a profile avatar through the user route', async () => {
    const response = await request(
      '/users/me/avatar',
      makeEnv(createDatabase({ role: 'ADMIN' })),
      {
        method: 'PUT',
        body: JSON.stringify({ avatarUrl: 'data:image/jpeg;base64,/9j/2Q==' }),
      },
      'ADMIN',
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

  it('returns the saved navigation app in the provider profile', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        navigationApp: 'waze',
      },
    });
    const response = await request(
      '/providers/me',
      makeEnv(database),
      { method: 'GET' },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ navigationApp: 'waze' });
  });

  it('saves or clears an allowed provider navigation preference', async () => {
    for (const navigationApp of ['waze', null]) {
      const database = createDatabase({
        role: 'PROVIDER',
        provider: { id: 'provider-1', userId: 'test-user' },
      });
      const response = await request(
        '/providers/me',
        makeEnv(database),
        {
          method: 'PUT',
          body: JSON.stringify({ navigationApp }),
        },
        'PROVIDER',
      );

      expect(response.status).toBe(200);
      const update = database.runs.find(({ sql }) =>
        sql.includes('"navigationApp"=?'),
      );
      expect(update).toBeDefined();
      expect(update?.values[0]).toBe(navigationApp);
    }
  });

  it('rejects unsupported provider navigation preferences', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
    });
    const response = await request(
      '/providers/me',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({ navigationApp: 'system' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(400);
    expect(database.runs).toHaveLength(0);
  });

  it('updates the public provider name without changing the account name or vehicle', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        displayName: null,
        vehicleType: 'carro',
        vehicleModel: 'Onix',
        vehicleVerificationStatus: 'APPROVED',
        available: 1,
      },
    });
    const response = await request(
      '/providers/me',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({ displayName: 'Nome público' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(
      database.runs.some(
        ({ sql, values }) =>
          sql.includes('"displayName"=?') &&
          values.includes('Nome público') &&
          !sql.includes('"vehicleVerificationStatus"=?'),
      ),
    ).toBe(true);
    expect(
      database.runs.some(({ sql }) => sql.startsWith('UPDATE "User"')),
    ).toBe(false);
  });

  it('rejects invalid public provider names', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
    });
    const response = await request(
      '/providers/me',
      makeEnv(database),
      {
        method: 'PUT',
        body: JSON.stringify({ displayName: 'A' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(400);
    expect(database.runs).toHaveLength(0);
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

  it('requires the password and anonymizes an account when deleting it', async () => {
    const database = createDatabase({
      accountDeletionUser: {
        passwordHash: await bcrypt.hash('correct-password', 4),
        providerId: 'provider-1',
      },
    });
    const env = makeEnv(database);

    const missingPassword = await request('/auth/me', env, { method: 'DELETE' });
    expect(missingPassword.status).toBe(400);

    const wrongPassword = await request('/auth/me', env, {
      method: 'DELETE',
      body: JSON.stringify({ password: 'wrong-password' }),
    });
    expect(wrongPassword.status).toBe(401);
    expect(database.runs).toHaveLength(0);

    const deletion = await request('/auth/me', env, {
      method: 'DELETE',
      body: JSON.stringify({ password: 'correct-password' }),
    });

    expect(deletion.status).toBe(204);
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "ServiceRequest"') && sql.includes('Conta excluida pelo titular'))).toBe(true);
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "Provider" SET "active"=0,"available"=0'))).toBe(true);
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "ProviderService" SET "active"=0'))).toBe(true);
    expect(database.runs.some(({ sql }) => sql.includes(`SET "name"='Conta excluida'`))).toBe(true);
    expect(database.runs.some(({ values }) => values.includes('ACCOUNT_DELETED'))).toBe(true);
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
    const database = createDatabase();
    const env = makeEnv(database);
    const response = await request('/food/nearby?lat=-5.53&lng=-47.47&radiusKm=0.5', env);
    expect(response.status).toBe(200);
    const result = (await response.json()) as Array<{
      id: string;
      distanceKm: number;
    }>;
    expect(result.map((place) => place.id)).toEqual(['near']);
    expect(result[0].distanceKm).toBe(0);
    const listQuery = database.statements.find(
      (sql) => sql.includes('FROM "ImportedPlace" WHERE') && sql.includes('"city"=?'),
    );
    expect(listQuery).toContain('"id","name","address","neighborhood","lat","lng","category"');
    expect(listQuery).not.toContain('"phone"');
    expect(listQuery).not.toContain('"openingHours"');
  });

  it('serves active food catalog place details and returns not-found for inactive or missing places', async () => {
    const database = createDatabase({
      foodPlace: {
        id: 'place-1',
        name: 'Restaurante Central',
        address: 'Centro',
        postcode: '65900-000',
        phone: '+5599999999999',
        whatsapp: '+5599999999999',
        instagram: '@restaurante',
        source: 'OpenStreetMap',
        active: 1,
        city: 'Imperatriz',
      },
    });
    const response = await request('/food/place-1', makeEnv(database));

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      id: 'place-1',
      name: 'Restaurante Central',
      zipCode: '65900-000',
      phone: '+5599999999999',
      whatsapp: '+5599999999999',
      instagram: '@restaurante',
      sourceUrl: 'OpenStreetMap',
      active: true,
    });
    const detailQuery = database.statements.find(
      (sql) => sql.includes('FROM "ImportedPlace" WHERE "id"=?') && sql.includes('"active"=1'),
    );
    expect(detailQuery).toContain('"postcode" AS "zipCode"');
    expect(detailQuery).toContain('"source" AS "sourceUrl"');
    expect(detailQuery).not.toContain('SELECT *');

    const missing = await request('/food/missing', makeEnv());
    expect(missing.status).toBe(404);
    await expect(missing.json()).resolves.toMatchObject({
      error: 'Estabelecimento não encontrado',
    });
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

  it('returns an existing active ride instead of creating a second request', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-already-active',
        clientId: 'test-user',
        title: 'Corrida atual',
        category: 'carro',
        originAddress: 'Rua de origem',
        originLat: -5.53,
        originLng: -47.45,
        destAddress: 'Rua de destino',
        destLat: -5.54,
        destLng: -47.46,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        status: 'PENDING',
      },
    });

    const response = await request('/services', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        title: 'Corrida atual',
        category: 'carro',
        originAddress: 'Rua de origem',
        originLat: -5.53,
        originLng: -47.45,
        destAddress: 'Rua de destino',
        destLat: -5.54,
        destLng: -47.46,
        paymentMethod: 'CASH',
      }),
    });

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      id: 'ride-already-active',
      status: 'PENDING',
    });
    expect(database.runs.some(({ sql }) => sql.startsWith('INSERT INTO "ServiceRequest"'))).toBe(false);
  });

  it('does not duplicate a card ride while its preauthorization is processing', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-card-authorizing',
        clientId: 'test-user',
        paymentMethod: 'CARD',
        paymentStatus: 'PENDING',
        status: 'PAYMENT_AUTHORIZING',
      },
    });

    const response = await request(
      '/services',
      makeEnv(database),
      {
        method: 'POST',
        headers: { 'Idempotency-Key': 'ride:new-attempt-key' },
        body: JSON.stringify({
          title: 'Nova corrida',
          category: 'carro',
          originAddress: 'Rua de origem',
          originLat: -5.53,
          originLng: -47.45,
          destAddress: 'Rua de destino',
          destLat: -5.54,
          destLng: -47.46,
          paymentMethod: 'CARD',
        }),
      },
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'CARD_PREAUTHORIZATION_IN_PROGRESS',
      serviceId: 'ride-card-authorizing',
    });
    expect(database.runs.some(({ sql }) => sql.startsWith('INSERT INTO "ServiceRequest"'))).toBe(false);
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

  it('serves the public vehicle catalog contract without requiring database access', async () => {
    const response = await request('/vehicle-catalog/', makeEnv());
    const catalog = (await response.json()) as {
      brandsByType: Record<string, string[]>;
      modelsByBrand: Record<string, string[]>;
      colors: Array<{ name: string; hex: string }>;
      years: string[];
    };

    expect(response.status).toBe(200);
    expect(Object.keys(catalog).sort()).toEqual([
      'brandsByType',
      'colors',
      'modelsByBrand',
      'years',
    ]);
    expect(catalog.brandsByType.moto.length).toBeGreaterThan(0);
    expect(catalog.modelsByBrand.Honda.length).toBeGreaterThan(0);
    expect(catalog.colors.every((color) => /^#[0-9A-Fa-f]{6}$/.test(color.hex))).toBe(true);
    expect(catalog.years[0]).toBe(String(new Date().getFullYear() + 1));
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
          originLng: -47.45,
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

  it('returns a fare quote with cancellation debt but blocks ride creation until payment', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json({
        code: 'Ok',
        routes: [{ distance: 2_000, duration: 300, geometry: 'encoded-route' }],
      })),
    );
    const database = createDatabase({ rideDebtAmountCents: 198 });
    const env = makeEnv(database);
    const rideInput = {
      title: 'Corrida de teste',
      category: 'carro',
      originAddress: 'Origem',
      originLat: -5.53,
      originLng: -47.47,
      destAddress: 'Destino',
      destLat: -5.54,
      destLng: -47.48,
      paymentMethod: 'CASH',
    };

    const quoteResponse = await request('/services/quote', env, {
      method: 'POST',
      body: JSON.stringify(rideInput),
    });

    expect(quoteResponse.status).toBe(200);
    const quote = await quoteResponse.json() as { fareQuoteToken: string };
    const rideResponse = await request('/services', env, {
      method: 'POST',
      body: JSON.stringify({
        ...rideInput,
        fareQuoteToken: quote.fareQuoteToken,
      }),
    });

    expect(rideResponse.status).toBe(409);
    expect(await rideResponse.json()).toMatchObject({
      code: 'PENDING_RIDE_DEBT',
      amountCents: 198,
    });
    expect(database.runs.some(({ sql }) => sql.startsWith('INSERT INTO "ServiceRequest"'))).toBe(false);
  });

  it('uses the fixed fare only for staging test trips, regardless of route distance', async () => {
    const quoteAtDistance = async (deploymentEnv: string, distance: number) => {
      vi.stubGlobal(
        'fetch',
        vi.fn(async () => Response.json({
          code: 'Ok',
          routes: [{ distance, duration: 300, geometry: 'encoded-route' }],
        })),
      );
      const env = makeEnv();
      env.DEPLOYMENT_ENV = deploymentEnv;
      env.RIDE_TEST_FARE_CENTS = '198';
      const response = await request('/services/quote', env, {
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
      expect(response.status).toBe(200);
      return response.json() as Promise<{ baseFare: number; amount: number; distanceM: number }>;
    };

    await expect(quoteAtDistance('staging', 2_000)).resolves.toMatchObject({
      baseFare: 1.98,
      amount: 1.98,
      distanceM: 2_000,
    });
    await expect(quoteAtDistance('staging', 10_000)).resolves.toMatchObject({
      baseFare: 1.98,
      amount: 1.98,
      distanceM: 10_000,
    });
    const productionQuote = await quoteAtDistance('production', 2_000);
    expect(productionQuote.baseFare).toBeGreaterThan(8);
    expect(productionQuote.amount).toBeGreaterThan(8);
  });

  it('uses the matching geofence policy for a quote and stores its scope snapshot on the ride', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json({
        code: 'Ok',
        routes: [{ distance: 2_000, duration: 300, geometry: 'encoded-route' }],
      })),
    );
    const policy = { ...DEFAULT_RIDE_CANCELLATION_POLICY, movementFeePercent: 40 };
    const database = createDatabase({
      rideCancellationPolicyScopes: [{
        id: 'area-1',
        priority: 10,
        geofenceJson: JSON.stringify({
          type: 'Polygon',
          coordinates: [[
            [-47.6, -5.6],
            [-47.4, -5.6],
            [-47.4, -5.4],
            [-47.6, -5.4],
            [-47.6, -5.6],
          ]],
        }),
        policySnapshot: JSON.stringify(policy),
      }],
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
    expect(quoteResponse.status).toBe(200);
    const quote = await quoteResponse.json() as Record<string, unknown>;
    expect(quote).toMatchObject({
      cancellationPolicyScopeId: 'area-1',
      cancellationPolicy: { movementFeePercent: 40 },
    });

    const createResponse = await request('/services', env, {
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
        fareQuoteToken: quote.fareQuoteToken,
      }),
    });

    expect(createResponse.status).toBe(201);
    const rideInsert = database.runs.find(({ sql }) => sql.startsWith('INSERT INTO "ServiceRequest"'));
    const snapshotJson = rideInsert?.values.find(
      (value) => typeof value === 'string' && value.includes('"scopeId":"area-1"'),
    );
    expect(JSON.parse(String(snapshotJson))).toMatchObject({
      movementFeePercent: 40,
      scopeId: 'area-1',
    });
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

  it('rejects ride creation without a signed quote or with a quote for different route data', async () => {
    const database = createDatabase();
    const env = makeEnv(database);
    const body = {
      title: 'Corrida de teste',
      category: 'carro',
      originAddress: 'Origem',
      originLat: -5.53,
      originLng: -47.47,
      destAddress: 'Destino',
      destLat: -5.54,
      destLng: -47.48,
      paymentMethod: 'CASH',
    };

    const missingQuote = await request('/services', env, {
      method: 'POST',
      body: JSON.stringify(body),
    });
    expect(missingQuote.status).toBe(409);
    expect(await missingQuote.json()).toMatchObject({
      code: 'RIDE_QUOTE_EXPIRED_OR_INVALID',
    });

    const fareQuoteToken = await issueFareQuoteToken(env);
    const mismatchedQuote = await request('/services', env, {
      method: 'POST',
      body: JSON.stringify({ ...body, destLng: -47.49, fareQuoteToken }),
    });
    expect(mismatchedQuote.status).toBe(409);
    expect(await mismatchedQuote.json()).toMatchObject({
      code: 'RIDE_QUOTE_EXPIRED_OR_INVALID',
    });
    expect(database.statements.some((sql) => sql.startsWith('INSERT INTO "ServiceRequest"'))).toBe(false);
  });

  it.each(['COMPLETED', 'CANCELLED'])(
    'allows a ride after a store order is %s',
    async (status) => {
      const database = createDatabase({
        activeStoreOrder: { id: 'store-order-finished', status },
      });
      const env = makeEnv(database);
      const fareQuoteToken = await issueFareQuoteToken(env);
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
          paymentMethod: 'CASH',
          fareQuoteToken,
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
    const fareQuoteToken = await issueFareQuoteToken(env, 'MERCADOPAGO_POINT');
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
        fareQuoteToken,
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
    const fareQuoteToken = await issueFareQuoteToken(env, 'CARD');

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
        fareQuoteToken,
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
    const fareQuoteToken = await issueFareQuoteToken(env, 'CARD');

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
        fareQuoteToken,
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
    await expect(response.json()).resolves.toMatchObject({
      missingAssets: [
        'ID_FRONT',
        'ID_BACK',
        'VEHICLE_DOCUMENT',
        'VEHICLE_PHOTO',
        'VEHICLE_VIDEO',
      ],
    });
    expect(database.statements.some((sql) => sql.startsWith('UPDATE "VerificationCase"'))).toBe(false);
  });

  it('keeps approved identity status when submitting documents for a replacement vehicle', async () => {
    const assetTypes = [
      ['ID_FRONT', 'image/jpeg'],
      ['ID_BACK', 'image/jpeg'],
      ['VEHICLE_DOCUMENT', 'application/pdf'],
      ['VEHICLE_PHOTO', 'image/jpeg'],
      ['VEHICLE_VIDEO', 'video/mp4'],
    ] as const;
    const verificationAssets = assetTypes.map(([type, contentType], index) => ({
      id: `asset-${index}`,
      type,
      s3Key: `verification/test-user/asset-${index}`,
      contentType,
      sizeBytes: 16,
      reviewStatus: index < 2 ? 'APPROVED' : 'PENDING',
      reviewReason: null,
    }));
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
      verificationAssets,
    });
    const env = makeEnv(database);
    env.ASSETS_BUCKET = {
      head: vi.fn(async (key: string) => {
        const asset = verificationAssets.find((candidate) => candidate.s3Key === key);
        return {
          size: 16,
          httpMetadata: { contentType: asset?.contentType },
        };
      }),
      get: vi.fn(async (key: string) => {
        const asset = verificationAssets.find((candidate) => candidate.s3Key === key);
        const prefix = verificationAssetPrefix(String(asset?.contentType ?? ''));
        return { arrayBuffer: async () => new Blob([prefix]).arrayBuffer() };
      }),
    } as unknown as Env['ASSETS_BUCKET'];

    const response = await request(
      '/verification/provider/submit',
      env,
      { method: 'POST' },
      'PROVIDER',
    );
    expect(response.status).toBe(200);
    const identityUpdate = database.runs.find(({ sql }) =>
      sql.includes('UPDATE "VerificationCase" SET "status"=?'),
    );
    const vehicleUpdate = database.runs.find(({ sql }) =>
      sql.includes('UPDATE "Provider" SET "available"=0,"vehicleVerificationStatus"=?'),
    );
    expect(identityUpdate?.values).toContain('APPROVED');
    expect(vehicleUpdate?.values).toContain('IN_REVIEW');
  });

  it('submits only replacement vehicle documents without requiring or changing identity assets', async () => {
    const verificationAssets = [
      {
        id: 'vehicle-document',
        type: 'VEHICLE_DOCUMENT',
        s3Key: 'verification/test-user/vehicle-document',
        contentType: 'application/pdf',
        sizeBytes: 16,
        reviewStatus: 'PENDING',
        reviewReason: null,
      },
      {
        id: 'vehicle-photo',
        type: 'VEHICLE_PHOTO',
        s3Key: 'verification/test-user/vehicle-photo',
        contentType: 'image/jpeg',
        sizeBytes: 16,
        reviewStatus: 'PENDING',
        reviewReason: null,
      },
      {
        id: 'vehicle-video',
        type: 'VEHICLE_VIDEO',
        s3Key: 'verification/test-user/vehicle-video',
        contentType: 'video/mp4',
        sizeBytes: 16,
        reviewStatus: 'PENDING',
        reviewReason: null,
      },
    ];
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
      verificationAssets,
    });
    const env = makeEnv(database);
    env.ASSETS_BUCKET = {
      head: vi.fn(async (key: string) => {
        const asset = verificationAssets.find(
          (candidate) => candidate.s3Key === key,
        );
        return {
          size: 16,
          httpMetadata: { contentType: asset?.contentType },
        };
      }),
      get: vi.fn(async (key: string) => {
        const asset = verificationAssets.find(
          (candidate) => candidate.s3Key === key,
        );
        const prefix = verificationAssetPrefix(String(asset?.contentType ?? ''));
        return { arrayBuffer: async () => new Blob([prefix]).arrayBuffer() };
      }),
    } as unknown as Env['ASSETS_BUCKET'];

    const response = await request(
      '/verification/provider/vehicle/submit',
      env,
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(
      database.runs.some(({ sql }) =>
        sql.includes('UPDATE "VerificationCase" SET'),
      ),
    ).toBe(false);
    const assetUpdate = database.runs.find(({ sql }) =>
      sql.includes('UPDATE "VerificationAsset" SET "reviewStatus"='),
    );
    expect(assetUpdate?.sql).toContain('"type" IN (?,?,?)');
    expect(assetUpdate?.values).toEqual(
      expect.arrayContaining([
        'VEHICLE_DOCUMENT',
        'VEHICLE_PHOTO',
        'VEHICLE_VIDEO',
      ]),
    );
    expect(
      database.runs.some(
        ({ sql, values }) =>
          sql.includes('UPDATE "Provider" SET "available"=0') &&
          values.includes('IN_REVIEW'),
      ),
    ).toBe(true);
  });

  it('rejects verification uploads whose bytes do not match the declared format', async () => {
    const verificationAssets = [
      {
        id: 'vehicle-document',
        type: 'VEHICLE_DOCUMENT',
        s3Key: 'verification/test-user/vehicle-document',
        contentType: 'application/pdf',
        sizeBytes: 16,
        reviewStatus: 'PENDING',
        reviewReason: null,
      },
      {
        id: 'vehicle-photo',
        type: 'VEHICLE_PHOTO',
        s3Key: 'verification/test-user/vehicle-photo',
        contentType: 'image/jpeg',
        sizeBytes: 16,
        reviewStatus: 'PENDING',
        reviewReason: null,
      },
      {
        id: 'vehicle-video',
        type: 'VEHICLE_VIDEO',
        s3Key: 'verification/test-user/vehicle-video',
        contentType: 'video/mp4',
        sizeBytes: 16,
        reviewStatus: 'PENDING',
        reviewReason: null,
      },
    ];
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
      verificationAssets,
    });
    const env = makeEnv(database);
    env.ASSETS_BUCKET = {
      head: vi.fn(async (key: string) => {
        const asset = verificationAssets.find(
          (candidate) => candidate.s3Key === key,
        );
        return {
          size: 16,
          httpMetadata: { contentType: asset?.contentType },
        };
      }),
      get: vi.fn(async (key: string) => {
        const asset = verificationAssets.find(
          (candidate) => candidate.s3Key === key,
        );
        const prefix = asset?.type === 'VEHICLE_DOCUMENT'
          ? new TextEncoder().encode('<html>')
          : verificationAssetPrefix(String(asset?.contentType ?? ''));
        return { arrayBuffer: async () => new Blob([prefix]).arrayBuffer() };
      }),
    } as unknown as Env['ASSETS_BUCKET'];

    const response = await request(
      '/verification/provider/vehicle/submit',
      env,
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(415);
    expect(await response.json()).toMatchObject({
      error: 'O conteúdo do arquivo não corresponde ao formato informado.',
    });
  });

  it('requires explicit consent before starting client liveness', async () => {
    const response = await request('/verification/client/liveness/session', makeEnv(), {
      method: 'POST',
      body: JSON.stringify({ consent: false }),
    });

    expect(response.status).toBe(400);
    expect(awsLivenessMocks.createLivenessSession).not.toHaveBeenCalled();
  });

  it('does not create a liveness session when Worker AWS credentials are missing', async () => {
    const database = createDatabase();
    const response = await request('/verification/client/liveness/session', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ consent: true }),
    });

    expect(response.status).toBe(503);
    expect(database.runs.some(({ sql }) => sql.startsWith('INSERT INTO "VerificationCase"'))).toBe(false);
    expect(awsLivenessMocks.createLivenessSession).not.toHaveBeenCalled();
  });

  it('starts client liveness and records its session in D1', async () => {
    awsLivenessMocks.livenessConfigured.mockReturnValue(true);
    const database = createDatabase();
    const response = await request('/verification/client/liveness/session', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({ consent: true }),
    });
    const result = await response.json() as {
      verificationId: string;
      sessionId: string;
      status: string;
    };

    expect(response.status).toBe(201);
    expect(result).toMatchObject({
      verificationId: expect.any(String),
      sessionId: 'aws-session-1',
      status: 'PENDING',
    });
    expect(database.runs.some(({ sql }) =>
      sql.startsWith('INSERT INTO "VerificationCase"') && sql.includes('"faceSessionId"'),
    )).toBe(true);
    expect(database.runs.some(({ values }) => values.includes('FACE_LIVENESS_STARTED'))).toBe(true);
  });

  it('returns temporary liveness credentials only when Cognito is configured', async () => {
    awsLivenessMocks.livenessCredentialsConfigured.mockReturnValue(true);

    const response = await request('/verification/client/liveness/credentials', makeEnv());

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      accessKeyId: 'temporary-access-key',
      sessionToken: 'temporary-session-token',
      region: 'us-east-1',
    });
    expect(awsLivenessMocks.getTemporaryLivenessCredentials).toHaveBeenCalledOnce();
  });

  it('updates only the caller-owned liveness session result', async () => {
    awsLivenessMocks.livenessConfigured.mockReturnValue(true);
    awsLivenessMocks.getLivenessResult.mockResolvedValue({
      Status: 'SUCCEEDED',
      Confidence: 92,
    });
    const database = createDatabase({
      verification: {
        id: 'case-1',
        faceSessionId: 'session-1',
        status: 'PENDING',
        faceConfidence: null,
      },
    });

    const response = await request(
      '/verification/client/liveness/session-1',
      makeEnv(database),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({
      status: 'APPROVED',
      confidence: 92,
    });
    expect(database.runs.some(({ sql, values }) =>
      sql.startsWith('UPDATE "VerificationCase"') &&
      values.includes('case-1') &&
      values.includes('APPROVED'),
    )).toBe(true);
    expect(awsLivenessMocks.getLivenessResult).toHaveBeenCalledWith(expect.anything(), 'session-1');
  });

  it('does not replace a submitted document unless that exact asset was rejected', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
      verificationAssets: [{
        id: 'asset-front-1',
        type: 'ID_FRONT',
        reviewStatus: 'IN_REVIEW',
      }],
    });
    const response = await request('/verification/provider/assets/presign', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        type: 'ID_FRONT',
        contentType: 'image/jpeg',
        sizeBytes: 2048,
      }),
    });
    expect(response.status).toBe(409);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "VerificationAsset"'))).toBe(false);
  });

  it('allows replacing only the selected rejected asset and preserves its history until upload', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
      verificationAssets: [{
        id: 'asset-front-1',
        type: 'ID_FRONT',
        reviewStatus: 'REJECTED',
      }],
    });
    const response = await request('/verification/provider/assets/presign', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        type: 'ID_FRONT',
        replaceAssetId: 'asset-front-1',
        contentType: 'image/jpeg',
        sizeBytes: 2048,
      }),
    });

    expect(response.status).toBe(201);
    expect(database.statements.some((sql) =>
      sql.includes('"replacesAssetId"'),
    )).toBe(true);
    expect(database.statements.some((sql) =>
      sql.includes('DELETE FROM "VerificationAsset" WHERE "replacesAssetId"=?'),
    )).toBe(true);
  });

  it('rejects attempts to replace an asset that was not rejected', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
      verificationAssets: [{
        id: 'asset-front-1',
        type: 'ID_FRONT',
        reviewStatus: 'APPROVED',
      }],
    });
    const response = await request('/verification/provider/assets/presign', makeEnv(database), {
      method: 'POST',
      body: JSON.stringify({
        type: 'ID_FRONT',
        replaceAssetId: 'asset-front-1',
        contentType: 'image/jpeg',
        sizeBytes: 2048,
      }),
    });

    expect(response.status).toBe(409);
    expect(database.statements.some((sql) => sql.includes('INSERT INTO "VerificationAsset"'))).toBe(false);
  });

  it('adds provider vehicle photos without replacing previous photos', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
    });
    const response = await request(
      '/verification/provider/assets/presign',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          type: 'VEHICLE_PHOTO',
          contentType: 'image/png',
          sizeBytes: 2048,
        }),
      },
    );
    const insert = database.statements.find((sql) =>
      sql.includes('INSERT INTO "VerificationAsset"'),
    );

    expect(response.status).toBe(201);
    expect(insert).toBeDefined();
    expect(insert).not.toContain('ON CONFLICT("caseId","type")');
  });

  it.each([
    'image/avif',
    'image/bmp',
    'image/gif',
    'image/heic',
    'image/heif',
    'image/jpeg',
    'image/png',
    'image/tiff',
    'image/webp',
    'application/pdf',
  ])('accepts a CRLV upload with content type %s', async (contentType) => {
    const database = createDatabase({
      role: 'PROVIDER',
      verification: { id: 'case-1' },
    });
    const response = await request(
      '/verification/provider/assets/presign',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          type: 'VEHICLE_DOCUMENT',
          contentType,
          sizeBytes: 2048,
        }),
      },
    );

    expect(response.status).toBe(201);
  });

  it('rejects active or arbitrary formats for verification assets', async () => {
    const response = await request(
      '/verification/provider/assets/presign',
      makeEnv(createDatabase({
        role: 'PROVIDER',
        verification: { id: 'case-1' },
      })),
      {
        method: 'POST',
        body: JSON.stringify({
          type: 'VEHICLE_DOCUMENT',
          contentType: 'image/svg+xml',
          sizeBytes: 2048,
        }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({
      error: 'Tipo de arquivo inválido',
    });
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

  it('serves the learning analyzer from the D1 search index', async () => {
    const database = createDatabase({
      searchIndexEntries: [
        { term: 'farmacia', intent: 'farmacia', weight: 2, hits: 10 },
      ],
    });

    const response = await request('/learning/analyze?q=farmacia', makeEnv(database));

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      originalQuery: 'farmacia',
      correctedQuery: 'farmácia',
      intent: 'farmacia',
      matchedTerm: 'farmacia',
      source: 'index',
    });
    expect(database.runs.some(({ sql }) => sql.includes('INSERT INTO "SearchQueryLog"'))).toBe(true);
  });

  it('routes learning search through the Cloudflare catalog search', async () => {
    const response = await request(
      '/learning/search?q=restaurante&lat=-5.53&lng=-47.47',
      makeEnv(),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      category: 'food',
      source: 'catalog',
      radius: 30000,
      addresses: expect.arrayContaining([
        expect.objectContaining({ name: 'Lugar próximo' }),
      ]),
    });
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
      provider: {
        id: 'provider-1',
        userId: 'driver-user',
        avatarUrl: 'data:image/jpeg;base64,/9j/2Q==',
      },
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
    expect(body.notifiedDrivers[0]).not.toHaveProperty('avatarUrl');
    expect(body.notifiedDrivers[0]).not.toHaveProperty('vehiclePlate');
    expect(body.notifiedDrivers[0]).not.toHaveProperty('lat');
    expect(body.notifiedDrivers[0]).not.toHaveProperty('lng');
    const notifiedDriversQuery = database.statements.find(
      (sql) => sql.includes('FROM "Provider" p') && sql.includes('WHERE p."id" IN'),
    );
    expect(notifiedDriversQuery).not.toContain('u."avatarUrl"');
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
      avatarUrl: 'data:image/jpeg;base64,/9j/2Q==',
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
      avatarUrl: 'data:image/jpeg;base64,/9j/2Q==',
      lat: -5.5,
      lng: -47.44,
      locationUpdatedAt: '2026-09-29T12:00:05.000Z',
    });
    expect(
      database.statements.find((sql) => sql.includes('FROM "Provider" p JOIN "User" u')),
    ).toContain('u."avatarUrl"');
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
      avatarUrl: null,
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

  it('returns the GPS distance used for the passenger cancellation preview', async () => {
    const acceptedAt = new Date(Date.now() - 30_000).toISOString();
    const makeRideDatabase = (latitudeOffset: number) =>
      createDatabase({
        service: {
          id: 'ride-1',
          clientId: 'test-user',
          providerId: 'provider-1',
          status: 'ACCEPTED',
          driverAcceptedAt: acceptedAt,
          driverStartLat: -5.5,
          driverStartLng: -47.45,
          cancellationPolicySnapshot: JSON.stringify(
            DEFAULT_RIDE_CANCELLATION_POLICY,
          ),
        },
        provider: {
          id: 'provider-1',
          userId: 'driver-user',
          vehicleType: 'carro',
        },
        providerLocation: {
          lat: -5.5 + latitudeOffset,
          lng: -47.45,
          updatedAt: new Date().toISOString(),
        },
      });

    const belowThresholdResponse = await request(
      '/services/ride-1',
      makeEnv(makeRideDatabase(0.0044)),
    );
    expect(belowThresholdResponse.status).toBe(200);
    const belowThresholdRide = (await belowThresholdResponse.json()) as Record<
      string,
      any
    >;
    expect(belowThresholdRide.driverDistanceM).toBeLessThan(500);

    const thresholdResponse = await request(
      '/services/ride-1',
      makeEnv(makeRideDatabase(0.0045)),
    );
    expect(thresholdResponse.status).toBe(200);
    const thresholdRide = (await thresholdResponse.json()) as Record<
      string,
      any
    >;
    expect(thresholdRide.driverDistanceM).toBeGreaterThanOrEqual(500);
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
    vi.useFakeTimers();
    try {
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
        dispatchProviders: [
          { id: 'provider-2', userId: 'next-driver', vehicleType: 'moto' },
        ],
      });
      const scheduledTasks: Promise<unknown>[] = [];
      const executionContext = {
        waitUntil: (task: Promise<unknown>) => scheduledTasks.push(task),
        passThroughOnException: () => {},
      } as ExecutionContext;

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
        'test-user',
        executionContext,
      );

      expect(response.status).toBe(200);
      expect(await response.json()).toMatchObject({
        id: 'ride-1',
        status: 'PENDING',
        providerId: null,
      });
      expect(
        database.statements.some(
          (sql) =>
            sql.includes('UPDATE "ServiceRequest"') &&
            sql.includes('"providerId" = NULL'),
        ),
      ).toBe(true);
      expect(
        database.statements.some((sql) =>
          sql.includes('JOIN "ProviderLocation"'),
        ),
      ).toBe(false);
      expect(scheduledTasks).toHaveLength(1);
      await vi.advanceTimersByTimeAsync(5_000);
      await Promise.all(scheduledTasks);
      expect(
        database.statements.some(
          (sql) =>
            sql.includes('JOIN "ProviderLocation"') &&
            sql.includes('"vehicleVerificationStatus"') &&
            sql.includes('FROM "VerificationCase"'),
        ),
      ).toBe(true);
      expect(
        database.statements.some((sql) =>
          sql.includes('SELECT "providerId" FROM "ServiceOffer"'),
        ),
      ).toBe(true);
      expect(
        database.statements.some((sql) =>
          sql.includes('INSERT OR IGNORE INTO "ServiceOffer"'),
        ),
      ).toBe(true);
    } finally {
      vi.useRealTimers();
    }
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
      status: 'PENDING',
      providerId: null,
    });
    expect(database.statements.some((sql) => sql.includes('pendingCancellationFee'))).toBe(false);
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "ServiceOffer"'))).toBe(false);
    expect(
      database.runs.some(
        ({ sql, values }) =>
          sql.includes('INSERT OR IGNORE INTO "Notification"') &&
          values[3] === 'PASSENGER_RIDE_CANCELLED',
      ),
    ).toBe(false);
  });

  it('does not create a second cancellation debt when the ride fare is already paid', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-already-paid',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'ARRIVED',
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PAID',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });

    const response = await request(
      '/services/ride-already-paid/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED', reason: 'Solicitado pelo passageiro' }) },
    );

    expect(response.status).toBe(200);
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'))).toBe(false);
  });

  it('creates the configured arrival cancellation debt when the passenger cancels', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-arrival-cancellation-fee',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'ARRIVED',
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify({
          ...DEFAULT_RIDE_CANCELLATION_POLICY,
          arrivalFeePercent: 10,
        }),
      },
    });

    const response = await request(
      '/services/ride-arrival-cancellation-fee/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED', reason: 'Solicitado pelo passageiro' }) },
    );

    expect(response.status).toBe(200);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"') &&
      values[5] === 425,
    )).toBe(true);
  });

  it('notifies the assigned driver when the passenger cancels a ride', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-passenger-cancelled',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'ARRIVED',
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(
          DEFAULT_RIDE_CANCELLATION_POLICY,
        ),
      },
      provider: { id: 'provider-1', userId: 'provider-user-1' },
      providerUserId: 'provider-user-1',
    });

    const response = await request(
      '/services/ride-passenger-cancelled/status',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Solicitado pelo passageiro' }),
      },
    );

    expect(response.status).toBe(200);
    const driverNotification = database.runs.find(
      ({ sql, values }) =>
        sql.includes('INSERT OR IGNORE INTO "Notification"') &&
        values[2] === 'provider-user-1' &&
        values[3] === 'PASSENGER_RIDE_CANCELLED',
    );
    expect(driverNotification).toBeDefined();
    expect(driverNotification?.values.slice(1, 12)).toEqual([
      'PASSENGER_RIDE_CANCELLED:ride-passenger-cancelled',
      'provider-user-1',
      'PASSENGER_RIDE_CANCELLED',
      'Passageiro cancelou a viagem',
      'Nenhuma taxa de cancelamento foi aplicada.',
      'ride-passenger-cancelled',
      null,
      null,
      null,
      null,
      0,
    ]);
  });

  it('uses accumulated driver GPS distance for the pre-arrival cancellation fee', async () => {
    const now = Date.now();
    const acceptedAt = new Date(now - 120_000).toISOString();
    const database = createDatabase({
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: -5.535, lng: -47.45, capturedAt: new Date(now - 60_000).toISOString() },
        { lat: -5.53, lng: -47.45, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      service: {
        id: 'ride-movement-fee',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'ACCEPTED',
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        driverStartLat: -5.53,
        driverStartLng: -47.45,
        driverAcceptedAt: acceptedAt,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });

    const response = await request(
      '/services/ride-movement-fee/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED', reason: 'Mudança de planos' }) },
    );

    expect(response.status).toBe(200);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"') &&
      values[5] === 2_125,
    )).toBe(true);
  });

  it('uses saved driver GPS evidence when the current location is stale', async () => {
    const now = Date.now();
    const acceptedAt = new Date(now - 240_000).toISOString();
    const database = createDatabase({
      providerLocation: {
        lat: -5.53,
        lng: -47.45,
        updatedAt: new Date(now - 180_000).toISOString(),
      },
      rideLocations: [
        { lat: -5.535, lng: -47.45, capturedAt: new Date(now - 120_000).toISOString() },
      ],
      service: {
        id: 'ride-stale-current-saved-track',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'ACCEPTED',
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        driverStartLat: -5.53,
        driverStartLng: -47.45,
        driverAcceptedAt: acceptedAt,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });

    const response = await request(
      '/services/ride-stale-current-saved-track/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED', reason: 'Mudança de planos' }) },
    );

    expect(response.status).toBe(200);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"') &&
      values[5] === 2_125,
    )).toBe(true);
  });

  it('requires fresh GPS when neither current nor saved data verifies the threshold', async () => {
    const now = Date.now();
    const database = createDatabase({
      service: {
        id: 'ride-cancellation-gps-required',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'ACCEPTED',
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        driverStartLat: -5.53,
        driverStartLng: -47.45,
        driverAcceptedAt: new Date(now - 120_000).toISOString(),
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });

    const response = await request(
      '/services/ride-cancellation-gps-required/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED', reason: 'Mudança de planos' }) },
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'RIDE_CANCELLATION_GPS_REQUIRED',
      error: expect.stringContaining(
        'A corrida continua ativa e nenhuma taxa foi lançada.',
      ),
    });
    expect(database.runs.some(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'),
    )).toBe(false);
    expect(database.runs.some(({ sql }) =>
      sql.includes('UPDATE "ServiceRequest" SET "status"'),
    )).toBe(false);
  });

  it('allows cancellation without a fee when fresh GPS verifies movement below the threshold', async () => {
    const now = Date.now();
    const database = createDatabase({
      providerLocation: {
        lat: -5.532,
        lng: -47.45,
        updatedAt: new Date(now).toISOString(),
      },
      service: {
        id: 'ride-fresh-gps-below-threshold',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'ACCEPTED',
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        driverStartLat: -5.53,
        driverStartLng: -47.45,
        driverAcceptedAt: new Date(now - 120_000).toISOString(),
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });

    const response = await request(
      '/services/ride-fresh-gps-below-threshold/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED', reason: 'Mudança de planos' }) },
    );

    expect(response.status).toBe(200);
    expect(database.runs.some(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'),
    )).toBe(false);
  });

  it('blocks a pre-arrival cancellation using only future-dated driver GPS', async () => {
    const now = Date.now();
    const database = createDatabase({
      providerLocation: {
        lat: -5.60,
        lng: -47.45,
        updatedAt: new Date(now + 60_000).toISOString(),
      },
      service: {
        id: 'ride-future-driver-gps',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'ACCEPTED',
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        driverStartLat: -5.53,
        driverStartLng: -47.45,
        driverAcceptedAt: new Date(now - 120_000).toISOString(),
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });

    const response = await request(
      '/services/ride-future-driver-gps/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED', reason: 'Mudança de planos' }) },
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'RIDE_CANCELLATION_GPS_REQUIRED',
    });
    expect(database.runs.some(({ sql }) => sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'))).toBe(false);
    expect(database.runs.some(({ sql }) =>
      sql.includes('UPDATE "ServiceRequest" SET "status"'),
    )).toBe(false);
  });

  it('requires passenger agreement before a driver can cancel an in-progress ride', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      service: {
        id: 'ride-driver-cancel-guard',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 25,
      },
    });

    const response = await request(
      '/services/ride-driver-cancel-guard/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED', reason: 'Emergência' }) },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'DRIVER_CANCELLATION_PROPOSAL_REQUIRED',
    });
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "ServiceRequest" SET "status"'))).toBe(false);
  });

  it('waits five seconds before dispatching again after driver cancellation', async () => {
    vi.useFakeTimers();
    try {
      const database = createDatabase({
        role: 'PROVIDER',
        provider: { id: 'provider-1', userId: 'test-user' },
        service: {
          id: 'ride-driver-cancel-requeue-delay',
          clientId: 'client-1',
          providerId: 'provider-1',
          status: 'ACCEPTED',
          paymentMethod: 'CASH',
          paymentStatus: 'PENDING',
          suggestedPrice: 18,
          finalAmount: 18,
        },
      });
      const scheduledTasks: Promise<unknown>[] = [];
      const executionContext = {
        waitUntil: (task: Promise<unknown>) => scheduledTasks.push(task),
        passThroughOnException: () => {},
      } as ExecutionContext;

      const response = await request(
        '/services/ride-driver-cancel-requeue-delay/status',
        makeEnv(database),
        {
          method: 'POST',
          body: JSON.stringify({ status: 'CANCELLED' }),
        },
        'PROVIDER',
        'test-user',
        executionContext,
      );

      expect(response.status).toBe(200);
      expect(scheduledTasks).toHaveLength(1);
      expect(
        database.runs.some(({ sql }) => sql.includes("'DRIVER_CANCELLED'")),
      ).toBe(true);
      expect(
        database.statements.some((sql) => sql.includes('JOIN "ProviderLocation"')),
      ).toBe(false);
      const statementCountBeforeDispatch = database.statements.length;

      await vi.advanceTimersByTimeAsync(4_999);
      expect(database.statements).toHaveLength(statementCountBeforeDispatch);

      await vi.advanceTimersByTimeAsync(1);
      await Promise.all(scheduledTasks);
      expect(database.statements.length).toBeGreaterThan(
        statementCountBeforeDispatch,
      );
    } finally {
      vi.useRealTimers();
    }
  });

  it('lets the passenger cancel a requeued ride without a cancellation fee', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-requeued-free-cancel',
        clientId: 'test-user',
        providerId: null,
        status: 'PENDING',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 28,
      },
    });

    const response = await request(
      '/services/ride-requeued-free-cancel/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED' }) },
    );

    expect(response.status).toBe(200);
    expect(database.serviceState?.status).toBe('CANCELLED');
    expect(
      database.runs.some(({ sql }) =>
        sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'),
      ),
    ).toBe(false);
  });

  it('keeps a passenger mid-ride cancellation active until the full fare is paid', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-passenger-midride-unpaid',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 32.5,
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });

    const response = await request(
      '/services/ride-passenger-midride-unpaid/status',
      makeEnv(database),
      { method: 'POST', body: JSON.stringify({ status: 'CANCELLED' }) },
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'EARLY_DROPOFF_PROPOSAL_REQUIRED',
      amount: 32.5,
    });
    expect(database.runs.some(({ sql }) => sql.includes('SET "status"=\'CANCELLED\''))).toBe(false);
    expect(database.runs.some(({ sql }) => sql.includes('INSERT OR IGNORE INTO "SupportTicket"'))).toBe(false);
  });

  it('keeps completed early dropoffs visible to the driver until cash receipt is confirmed', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', active: true },
      cancellationProposal: {
        id: 'dropoff-proposal-receipt',
        serviceRequestId: 'ride-completed-unpaid',
        providerId: 'provider-1',
        clientId: 'client-1',
        status: 'DRIVER_RECEIPT_PENDING',
        reason: 'Passageiro solicitou desembarque antecipado',
        amountCents: 3200,
        requestType: 'EARLY_DROPOFF',
      },
      activeRequests: [
        {
          offerId: 'offer-1',
          offerStatus: 'ACCEPTED',
          id: 'ride-completed-unpaid',
          clientId: 'client-1',
          providerId: 'provider-1',
          status: 'COMPLETED',
          paymentStatus: 'PENDING',
        },
      ],
    });

    const response = await request(
      '/providers/active-requests',
      makeEnv(database),
      {},
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        service: {
          id: 'ride-completed-unpaid',
          status: 'COMPLETED',
          cancellationProposal: {
            id: 'dropoff-proposal-receipt',
            status: 'DRIVER_RECEIPT_PENDING',
            requestType: 'EARLY_DROPOFF',
          },
        },
      },
    ]);
    const activeRequestsQuery = database.statements.find((sql) =>
      sql.includes('clientCompletedTrips'),
    );
    expect(activeRequestsQuery).toContain("'DRIVER_RECEIPT_PENDING'");
  });

  it('requires an early-dropoff proposal for a paid passenger mid-ride request', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-passenger-midride-paid',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_CARD',
        paymentStatus: 'PAID',
        finalAmount: 32.5,
      },
    });

    const response = await request(
      '/services/ride-passenger-midride-paid/status',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({ status: 'CANCELLED', reason: 'Preciso interromper a viagem' }),
      },
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'EARLY_DROPOFF_PROPOSAL_REQUIRED',
      amount: 32.5,
    });
    expect(database.runs.some(({ sql }) => sql.includes(`SET "status"='CANCELLED'`))).toBe(false);
  });

  it('only links support tickets to rides the requester can access', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-support-linked',
        clientId: 'test-user',
        providerId: 'provider-1',
        status: 'COMPLETED',
      },
    });
    const env = makeEnv(database);

    const created = await request(
      '/support/tickets',
      env,
      {
        method: 'POST',
        body: JSON.stringify({
          subject: 'Devolução da corrida',
          message: 'Solicito revisão do pagamento.',
          serviceRequestId: 'ride-support-linked',
        }),
      },
    );
    expect(created.status).toBe(201);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT INTO "SupportTicket"') &&
      sql.includes('"serviceRequestId"') &&
      values.includes('ride-support-linked'),
    )).toBe(true);

    const unrelatedRide = createDatabase({
      service: {
        id: 'ride-other-client',
        clientId: 'someone-else',
        providerId: 'provider-2',
        status: 'COMPLETED',
      },
    });
    const denied = await request(
      '/support/tickets',
      makeEnv(unrelatedRide),
      {
        method: 'POST',
        body: JSON.stringify({
          subject: 'Ticket indevido',
          message: 'Não sou participante desta corrida.',
          serviceRequestId: 'ride-other-client',
        }),
      },
    );
    expect(denied.status).toBe(404);
    expect(unrelatedRide.runs.some(({ sql }) => sql.includes('INSERT INTO "SupportTicket"'))).toBe(false);
  });

  it('requires both parties to confirm cash returned during an agreed ride cancellation', async () => {
    const database = createDatabase({
      userRoles: { 'client-user': 'CLIENT', 'driver-user': 'PROVIDER' },
      provider: { id: 'provider-1', userId: 'driver-user' },
      paymentTransaction: {
        id: 'cash-payment-1',
        serviceRequestId: 'ride-driver-cancel-cash',
        method: 'CASH',
        status: 'PAID',
      },
      service: {
        id: 'ride-driver-cancel-cash',
        clientId: 'client-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PAID',
        finalAmount: 20,
      },
    });
    const env = makeEnv(database);

    database.cancellationProposalState = {
      id: 'legacy-cash-cancellation',
      serviceRequestId: 'ride-driver-cancel-cash',
      providerId: 'provider-1',
      clientId: 'client-user',
      status: 'CASH_RETURN_PENDING',
      requestType: 'DRIVER_CANCELLATION',
      reason: 'Emergência pessoal',
      amountCents: 2000,
    };
    const proposalId = 'legacy-cash-cancellation';

    const returned = await request(
      `/services/ride-driver-cancel-cash/cancellation-proposals/${proposalId}/confirm-cash-return`,
      env,
      { method: 'POST' },
      'PROVIDER',
      'driver-user',
    );
    expect(returned.status).toBe(202);
    expect(database.runs.some(({ sql }) => sql.includes(`SET "status"='CASH_RETURNED'`))).toBe(true);
    expect(database.runs.some(({ sql }) => sql.includes(`SET "status"='CANCELLED'`))).toBe(false);

    const confirmed = await request(
      `/services/ride-driver-cancel-cash/cancellation-proposals/${proposalId}/confirm-cash-receipt`,
      env,
      { method: 'POST' },
      'CLIENT',
      'client-user',
    );
    expect(confirmed.status).toBe(200);
    await expect(confirmed.json()).resolves.toMatchObject({
      status: 'CANCELLED',
      paymentStatus: 'REFUNDED',
    });
    expect(database.runs.some(({ sql }) => sql.includes(`SET "status"='CANCELLED'`))).toBe(true);
    expect(database.runs.some(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "SupportTicket"') &&
      sql.includes('"serviceRequestId","eventKey"'),
    )).toBe(true);
    expect(database.runs.some(({ values }) =>
      values.includes('RIDE_DRIVER_IN_PROGRESS_CANCEL:ride-driver-cancel-cash'),
    )).toBe(true);
    expect(database.paymentTransactionState?.status).toBe('REFUNDED');
  });

  it('requires passenger fare confirmation and driver receipt confirmation for a cash cancellation', async () => {
    const database = createDatabase({
      userRoles: { 'client-user': 'CLIENT', 'driver-user': 'PROVIDER' },
      provider: { id: 'provider-1', userId: 'driver-user' },
      service: {
        id: 'ride-fare-confirm-cash',
        clientId: 'client-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 32.5,
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });
    const env = makeEnv(database);
    const created = await request(
      '/services/ride-fare-confirm-cash/cancellation-proposals',
      env,
      { method: 'POST', body: JSON.stringify({ reason: 'Emergência pessoal' }) },
      'PROVIDER',
      'driver-user',
    );
    expect(created.status).toBe(201);
    const createdBody = await created.json() as {
      cancellationProposal: { id: string };
    };
    const proposalId = createdBody.cancellationProposal.id;

    const accepted = await request(
      `/services/ride-fare-confirm-cash/cancellation-proposals/${proposalId}/decision`,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'CLIENT',
      'client-user',
    );
    expect(accepted.status).toBe(202);
    await expect(accepted.json()).resolves.toMatchObject({
      cancellationProposal: {
        status: 'FARE_CONFIRMATION_PENDING',
        amountCents: 3250,
      },
    });
    expect(database.runs.some(({ sql }) => sql.includes(`SET "status"='CANCELLED'`))).toBe(false);

    const confirmedFare = await request(
      `/services/ride-fare-confirm-cash/cancellation-proposals/${proposalId}/confirm-fare-payment`,
      env,
      { method: 'POST' },
      'CLIENT',
      'client-user',
    );
    expect(confirmedFare.status).toBe(202);
    await expect(confirmedFare.json()).resolves.toMatchObject({
      cancellationProposal: { status: 'DRIVER_RECEIPT_PENDING' },
    });

    const paid = await request(
      '/services/ride-fare-confirm-cash/payment',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ method: 'CASH', cashTendered: 32.5 }),
      },
      'PROVIDER',
      'driver-user',
    );
    expect(paid.status).toBe(200);
    await expect(paid.json()).resolves.toMatchObject({
      paymentStatus: 'PAID',
    });
    expect(database.cancellationProposalState).toMatchObject({
      status: 'DRIVER_RECEIPT_PENDING',
    });
    const confirmedReceipt = await request(
      `/services/ride-fare-confirm-cash/cancellation-proposals/${proposalId}/confirm-fare-receipt`,
      env,
      { method: 'POST' },
      'PROVIDER',
      'driver-user',
    );
    expect(confirmedReceipt.status).toBe(200);
    await expect(confirmedReceipt.json()).resolves.toMatchObject({
      status: 'CANCELLED',
      paymentStatus: 'PAID',
    });
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"') &&
      values.includes('DRIVER_PLATFORM_FEE_DEBT') &&
      values.includes(DEFAULT_RIDE_CANCELLATION_POLICY.platformFeeCents),
    )).toBe(true);
  });

  it('ends an early dropoff after driver approval and starts cash receipt confirmation', async () => {
    const database = createDatabase({
      userRoles: { 'client-user': 'CLIENT', 'driver-user': 'PROVIDER' },
      provider: { id: 'provider-1', userId: 'driver-user' },
      service: {
        id: 'ride-early-dropoff',
        clientId: 'client-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: null,
        suggestedPrice: 41,
      },
    });
    const env = makeEnv(database);
    const requested = await request(
      '/services/ride-early-dropoff/early-dropoff-proposals',
      env,
      { method: 'POST' },
      'CLIENT',
      'client-user',
    );
    expect(requested.status).toBe(201);
    const requestedBody = await requested.json() as {
      cancellationProposal: { id: string; requestType: string; status: string };
    };
    expect(requestedBody.cancellationProposal).toMatchObject({
      requestType: 'EARLY_DROPOFF',
      status: 'PROVIDER_APPROVAL_PENDING',
    });

    const approved = await request(
      `/services/ride-early-dropoff/cancellation-proposals/${requestedBody.cancellationProposal.id}/provider-decision`,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'PROVIDER',
      'driver-user',
    );
    expect(approved.status).toBe(202);
    await expect(approved.json()).resolves.toMatchObject({
      status: 'COMPLETED',
      cancellationProposal: {
        requestType: 'EARLY_DROPOFF',
        status: 'DRIVER_RECEIPT_PENDING',
        amountCents: 4100,
      },
    });
    const redundantPassengerDecision = await request(
      `/services/ride-early-dropoff/cancellation-proposals/${requestedBody.cancellationProposal.id}/decision`,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'DECLINE' }) },
      'CLIENT',
      'client-user',
    );
    expect(redundantPassengerDecision.status).toBe(409);
    expect(database.serviceState?.status).toBe('COMPLETED');
  });

  it('records the normal platform fee after an approved early dropoff is paid in cash', async () => {
    const database = createDatabase({
      userRoles: { 'client-user': 'CLIENT', 'driver-user': 'PROVIDER' },
      provider: { id: 'provider-1', userId: 'driver-user' },
      service: {
        id: 'ride-early-dropoff-paid',
        clientId: 'client-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        finalAmount: 41,
        suggestedPrice: 41,
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });
    const env = makeEnv(database);
    const requested = await request(
      '/services/ride-early-dropoff-paid/early-dropoff-proposals',
      env,
      { method: 'POST' },
      'CLIENT',
      'client-user',
    );
    const requestedBody = await requested.json() as {
      cancellationProposal: { id: string };
    };
    const proposalId = requestedBody.cancellationProposal.id;

    const approved = await request(
      `/services/ride-early-dropoff-paid/cancellation-proposals/${proposalId}/provider-decision`,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'PROVIDER',
      'driver-user',
    );
    expect(approved.status).toBe(202);
    await expect(approved.json()).resolves.toMatchObject({
      status: 'COMPLETED',
      cancellationProposal: { status: 'DRIVER_RECEIPT_PENDING' },
    });

    const paid = await request(
      '/services/ride-early-dropoff-paid/payment',
      env,
      {
        method: 'POST',
        body: JSON.stringify({ method: 'CASH', cashTendered: 41 }),
      },
      'PROVIDER',
      'driver-user',
    );
    expect(paid.status).toBe(200);

    const confirmedReceipt = await request(
      `/services/ride-early-dropoff-paid/cancellation-proposals/${proposalId}/confirm-fare-receipt`,
      env,
      { method: 'POST' },
      'PROVIDER',
      'driver-user',
    );
    expect(confirmedReceipt.status).toBe(200);
    await expect(confirmedReceipt.json()).resolves.toMatchObject({
      status: 'COMPLETED',
      paymentStatus: 'PAID',
    });
    expect(database.cancellationProposalState?.status).toBe('COMPLETED');
    const completedForPassenger = await request(
      '/services/ride-early-dropoff-paid',
      env,
      { method: 'GET' },
      'CLIENT',
      'client-user',
    );
    await expect(completedForPassenger.json()).resolves.toMatchObject({
      status: 'COMPLETED',
      cancellationProposal: {
        status: 'COMPLETED',
        requestType: 'EARLY_DROPOFF',
      },
    });
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"') &&
      values.includes('DRIVER_PLATFORM_FEE_DEBT') &&
      values.includes(DEFAULT_RIDE_CANCELLATION_POLICY.platformFeeCents),
    )).toBe(true);
  });

  it('completes an early dropoff immediately when the fare is already paid', async () => {
    const database = createDatabase({
      userRoles: { 'client-user': 'CLIENT', 'driver-user': 'PROVIDER' },
      provider: { id: 'provider-1', userId: 'driver-user' },
      service: {
        id: 'ride-early-dropoff-already-paid',
        clientId: 'client-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PAID',
        finalAmount: 41,
        suggestedPrice: 41,
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });
    const env = makeEnv(database);
    const requested = await request(
      '/services/ride-early-dropoff-already-paid/early-dropoff-proposals',
      env,
      { method: 'POST' },
      'CLIENT',
      'client-user',
    );
    const requestedBody = await requested.json() as {
      cancellationProposal: { id: string };
    };

    const approved = await request(
      `/services/ride-early-dropoff-already-paid/cancellation-proposals/${requestedBody.cancellationProposal.id}/provider-decision`,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'PROVIDER',
      'driver-user',
    );

    expect(approved.status).toBe(200);
    await expect(approved.json()).resolves.toMatchObject({
      status: 'COMPLETED',
      paymentStatus: 'PAID',
      cancellationProposal: null,
    });
    expect(database.cancellationProposalState?.status).toBe('COMPLETED');
  });

  it('does not refund a fare already paid when the passenger confirms a driver cancellation', async () => {
    const database = createDatabase({
      userRoles: { 'client-user': 'CLIENT', 'driver-user': 'PROVIDER' },
      provider: { id: 'provider-1', userId: 'driver-user' },
      service: {
        id: 'ride-fare-confirm-card',
        clientId: 'client-user',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_CARD',
        paymentStatus: 'PAID',
        finalAmount: 27,
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
      },
    });
    const env = makeEnv(database);
    const created = await request(
      '/services/ride-fare-confirm-card/cancellation-proposals',
      env,
      { method: 'POST', body: JSON.stringify({ reason: 'Emergência pessoal' }) },
      'PROVIDER',
      'driver-user',
    );
    expect(created.status).toBe(201);
    const createdBody = await created.json() as {
      cancellationProposal: { id: string };
    };
    const proposalId = createdBody.cancellationProposal.id;

    const accepted = await request(
      `/services/ride-fare-confirm-card/cancellation-proposals/${proposalId}/decision`,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'CLIENT',
      'client-user',
    );
    expect(accepted.status).toBe(202);

    const confirmed = await request(
      `/services/ride-fare-confirm-card/cancellation-proposals/${proposalId}/confirm-fare-payment`,
      env,
      { method: 'POST' },
      'CLIENT',
      'client-user',
    );
    expect(confirmed.status).toBe(200);
    await expect(confirmed.json()).resolves.toMatchObject({
      status: 'CANCELLED',
      paymentStatus: 'PAID',
    });
    expect(database.runs.some(({ sql }) => sql.includes(`SET "status"='REFUNDED'`))).toBe(false);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"') &&
      values.includes('DRIVER_PLATFORM_FEE_DEBT') &&
      values.includes(DEFAULT_RIDE_CANCELLATION_POLICY.platformFeeCents),
    )).toBe(true);
  });

  it('finalizes an approved Mercado Pago refund exactly once', async () => {
    const database = makeDigitalRefundDatabase();
    const fetchMock = mockDigitalRefundProvider([
      { statusCode: 200, status: 'approved' },
    ]);
    vi.stubGlobal('fetch', fetchMock);
    const env = {
      ...makeEnv(database),
      MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
    };
    const proposalId = await createDigitalRefundProposal(env);
    database.cancellationProposalState!.requestType = 'DRIVER_CANCELLATION';

    const accepted = await request(
      `/services/${digitalRefundRideId}/cancellation-proposals/${proposalId}/decision`,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'CLIENT',
      'client-user',
    );

    expect(accepted.status).toBe(200);
    await expect(accepted.json()).resolves.toMatchObject({
      status: 'CANCELLED',
      paymentStatus: 'REFUNDED',
    });
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('UPDATE "PaymentTransaction" SET "status"=\'REFUNDED\'') &&
      values.includes('payment-transaction-1'),
    )).toBe(true);

    const repeated = await request(
      `/services/${digitalRefundRideId}/cancellation-proposals/${proposalId}/decision`,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'CLIENT',
      'client-user',
    );
    expect(repeated.status).toBe(409);
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });

  it('keeps the ride active while Mercado Pago refund is pending and avoids duplicates', async () => {
    const database = makeDigitalRefundDatabase();
    const fetchMock = mockDigitalRefundProvider([
      { statusCode: 200, status: 'pending' },
    ]);
    vi.stubGlobal('fetch', fetchMock);
    const env = {
      ...makeEnv(database),
      MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
    };
    const proposalId = await createDigitalRefundProposal(env);
    database.cancellationProposalState!.requestType = 'DRIVER_CANCELLATION';
    const decisionPath =
        `/services/${digitalRefundRideId}/cancellation-proposals/${proposalId}/decision`;

    const accepted = await request(
      decisionPath,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'CLIENT',
      'client-user',
    );
    expect(accepted.status).toBe(202);
    await expect(accepted.json()).resolves.toMatchObject({ status: 'IN_PROGRESS' });
    expect(database.runs.some(({ sql }) =>
      sql.includes(`SET "status"='REFUND_PENDING'`),
    )).toBe(true);

    const repeated = await request(
      decisionPath,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'CLIENT',
      'client-user',
    );
    expect(repeated.status).toBe(202);
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });

  it('retries a failed digital refund with the same Mercado Pago idempotency key', async () => {
    const database = makeDigitalRefundDatabase();
    const fetchMock = mockDigitalRefundProvider([
      { statusCode: 503 },
      { statusCode: 200, status: 'approved' },
    ]);
    vi.stubGlobal('fetch', fetchMock);
    const env = {
      ...makeEnv(database),
      MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
    };
    const proposalId = await createDigitalRefundProposal(env);
    database.cancellationProposalState!.requestType = 'DRIVER_CANCELLATION';
    const decisionPath =
        `/services/${digitalRefundRideId}/cancellation-proposals/${proposalId}/decision`;

    const failed = await request(
      decisionPath,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'CLIENT',
      'client-user',
    );
    expect(failed.status).toBe(502);
    await expect(failed.json()).resolves.toMatchObject({
      code: 'RIDE_REFUND_PROVIDER_UNAVAILABLE',
    });
    expect(database.runs.some(({ sql }) =>
      sql.includes(`SET "status"='CANCELLED'`),
    )).toBe(false);

    const retried = await request(
      decisionPath,
      env,
      { method: 'POST', body: JSON.stringify({ decision: 'ACCEPT' }) },
      'CLIENT',
      'client-user',
    );
    expect(retried.status).toBe(200);
    await expect(retried.json()).resolves.toMatchObject({
      status: 'CANCELLED',
      paymentStatus: 'REFUNDED',
    });
    const refundCalls = fetchMock.mock.calls.filter(([input]) =>
      String(input).endsWith('/refunds'),
    );
    expect(refundCalls).toHaveLength(2);
    const idempotencyKeys = refundCalls.map(([, init]) =>
      (init?.headers as Record<string, string>)['X-Idempotency-Key'],
    );
    expect(idempotencyKeys).toEqual([
      `ride:${digitalRefundRideId}:driver-cancellation-refund`,
      `ride:${digitalRefundRideId}:driver-cancellation-refund`,
    ]);
  });

  it('charges 100% of the ride fare without including a carried card balance', async () => {
    const now = Date.now();
    const arrivedAt = new Date(now - 350_000).toISOString();
    const passengerLat = -5.531;
    const passengerLng = -47.45;
    const database = createDatabase({
      role: 'PROVIDER',
      paymentTransaction: {
        externalId: null,
        status: 'FAILED',
        idempotencyKey: 'ride:ride-no-show:authorization',
      },
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 340_000).toISOString() },
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      service: {
        id: 'ride-no-show',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt,
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 45,
        suggestedPrice: 42.5,
        carriedCardFareBalance: 2.5,
        paymentMethod: 'CARD',
        paymentStatus: 'FAILED',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 351_000).toISOString(),
      },
    });

    const emittedEvents: Array<{
      event: string;
      data: Record<string, unknown>;
    }> = [];
    const env = makeEnv(database);
    env.RIDE_ROOMS = {
      idFromName: (name: string) => name,
      get: () => ({
        fetch: async (eventRequest: Request) => {
          emittedEvents.push(
            (await eventRequest.json()) as {
              event: string;
              data: Record<string, unknown>;
            },
          );
          return new Response('OK');
        },
      }),
    } as unknown as DurableObjectNamespace;
    const response = await request(
      '/services/ride-no-show/no-show',
      env,
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      status: 'PENDING',
      providerId: null,
      cancellationFee: 42.5,
      cancellationReason: 'Passageiro ausente confirmado por GPS',
    });
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'))).toBe(true);
    expect(database.statements.some((sql) => sql.includes('"cancellationVerificationStatus"=?'))).toBe(true);
    expect(database.statements.some((sql) =>
      sql.includes('UPDATE "ServiceOffer"') &&
      sql.includes("'DRIVER_CANCELLED'"),
    )).toBe(true);
    expect(emittedEvents).toContainEqual(
      expect.objectContaining({
        event: 'service:requeued',
        data: expect.objectContaining({
          serviceId: 'ride-no-show',
          status: 'PENDING',
          reason: 'PASSENGER_NO_SHOW',
          cancellationFeeCents: 4250,
        }),
      }),
    );
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"') &&
      values.includes(4250),
    )).toBe(true);
  });

  it('does not confirm a no-show before five minutes without passenger signals', async () => {
    const now = Date.now();
    const passengerLat = -5.531;
    const passengerLng = -47.45;
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 170_000).toISOString() },
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      service: {
        id: 'ride-no-show-before-five-minutes',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt: new Date(now - 299_000).toISOString(),
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 181_000).toISOString(),
      },
    });

    const response = await request(
      '/services/ride-no-show-before-five-minutes/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'NO_SHOW_WAITING_PERIOD_NOT_MET',
      requiredWaitSeconds: 300,
    });
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'))).toBe(false);
  });

  it('preserves a no-show debt when the passenger ends the requeued search', async () => {
    const database = createDatabase({
      service: {
        id: 'ride-no-show-client-cancel',
        clientId: 'test-user',
        providerId: null,
        status: 'PENDING',
        cancellationReason: 'Passageiro ausente confirmado por GPS',
        cancellationFee: 42.5,
        cancellationVerificationStatus: 'VERIFIED',
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
      },
    });

    const response = await request(
      '/services/ride-no-show-client-cancel/status',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({
          status: 'CANCELLED',
          reason: 'Passageiro encerrou a busca',
        }),
      },
      'CLIENT',
      'test-user',
    );

    expect(response.status).toBe(200);
    const cancellationUpdate = database.runs.find(({ sql }) =>
      sql.includes('"cancellationReason"=?') &&
      sql.includes('"cancellationFee"=?'),
    );
    expect(cancellationUpdate?.values).toContain(
      'Passageiro ausente confirmado por GPS',
    );
    expect(cancellationUpdate?.values).toContain(42.5);
    expect(database.runs.some(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'),
    )).toBe(false);
  });

  it('rejects a premature no-show before evaluating missing GPS for support review', async () => {
    const now = Date.now();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      service: {
        id: 'ride-no-show-premature-no-gps',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt: new Date(now - 299_000).toISOString(),
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: null,
        passengerArrivalLng: null,
        passengerArrivalCapturedAt: null,
      },
    });

    const response = await request(
      '/services/ride-no-show-premature-no-gps/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'NO_SHOW_WAITING_PERIOD_NOT_MET',
      requiredWaitSeconds: 300,
      activitySignalDetected: false,
    });
    expect(database.runs.some(({ sql }) => sql.includes('INSERT OR IGNORE INTO "SupportTicket"'))).toBe(false);
  });

  it('does not expose the driver-created passenger signal endpoint', async () => {
    const database = createDatabase({ role: 'PROVIDER' });
    const response = await request(
      '/services/ride-no-show-manual-signal/no-show-signal',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(404);
    expect(database.runs.some(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "RideChatMessage"'),
    )).toBe(false);
  });

  it('returns the live no-show timer and signal source with active arrived rides', async () => {
    const now = Date.now();
    const arrivedAt = new Date(now - 60_000).toISOString();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', active: true },
      activeRequests: [
        {
          offerId: 'offer-no-show-status',
          offerStatus: 'ACCEPTED',
          id: 'ride-no-show-status',
          clientId: 'client-1',
          providerId: 'provider-1',
          status: 'ARRIVED',
          arrivedAt,
          originLat: -5.53,
          originLng: -47.45,
          cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        },
      ],
      rideLocations: [],
      rideChatMessages: [],
    });

    const response = await request(
      '/providers/active-requests',
      makeEnv(database),
      {},
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        service: {
          noShowStatus: {
            activitySignalDetected: false,
            signalSource: null,
            requiredWaitSeconds: 300,
            remainingWaitSeconds: 240,
            waitingPeriodComplete: false,
          },
        },
      },
    ]);
  });

  it('ignores legacy driver signal events and keeps the five-minute minimum', async () => {
    const now = Date.now();
    const arrivedAt = new Date(now - 190_000).toISOString();
    const serviceId = 'ride-active-driver-signal';
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user', active: true },
      activeRequests: [
        {
          offerId: 'offer-active-driver-signal',
          offerStatus: 'ACCEPTED',
          id: serviceId,
          clientId: 'client-1',
          providerId: 'provider-1',
          status: 'ARRIVED',
          arrivedAt,
          originLat: -5.53,
          originLng: -47.45,
          cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        },
      ],
      rideLocations: [],
      rideChatMessages: [
        {
          senderUserId: 'test-user',
          createdAt: new Date(now - 20_000).toISOString(),
          automatedEvent: `DRIVER_PASSENGER_SIGNAL:${serviceId}:${arrivedAt}`,
        },
      ],
    });

    const response = await request(
      '/providers/active-requests',
      makeEnv(database),
      {},
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject([
      {
        service: {
          noShowStatus: {
            activitySignalDetected: false,
            signalSource: null,
            requiredWaitSeconds: 300,
            remainingWaitSeconds: 110,
            waitingPeriodComplete: false,
          },
        },
      },
    ]);
  });

  it('automatically detects a passenger chat message and keeps the five-minute minimum', async () => {
    const now = Date.now();
    const passengerLat = -5.531;
    const passengerLng = -47.45;
    const arrivedAt = new Date(now - 190_000).toISOString();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 180_000).toISOString() },
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      rideChatMessages: [{
        senderUserId: 'client-1',
        createdAt: new Date(now - 20_000).toISOString(),
      }],
      service: {
        id: 'ride-no-show-chat-signal',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt,
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 191_000).toISOString(),
      },
    });

    const response = await request(
      '/services/ride-no-show-chat-signal/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'NO_SHOW_WAITING_PERIOD_NOT_MET',
      requiredWaitSeconds: 300,
      activitySignalDetected: true,
      signalSource: 'PASSENGER_MESSAGE',
    });
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'))).toBe(false);
  });

  it('ignores legacy driver-created passenger signal events', async () => {
    const now = Date.now();
    const passengerLat = -5.531;
    const passengerLng = -47.45;
    const arrivedAt = new Date(now - 190_000).toISOString();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 180_000).toISOString() },
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      rideChatMessages: [{
        senderUserId: 'test-user',
        createdAt: new Date(now - 20_000).toISOString(),
        automatedEvent: `DRIVER_PASSENGER_SIGNAL:ride-no-show-driver-signal:${arrivedAt}`,
      }],
      service: {
        id: 'ride-no-show-driver-signal',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt,
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 191_000).toISOString(),
      },
    });

    const response = await request(
      '/services/ride-no-show-driver-signal/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'NO_SHOW_WAITING_PERIOD_NOT_MET',
      requiredWaitSeconds: 300,
      activitySignalDetected: false,
      signalSource: null,
    });
  });

  it('does not extend the no-show wait when only the driver sends a chat message', async () => {
    const now = Date.now();
    const passengerLat = -5.531;
    const passengerLng = -47.45;
    const arrivedAt = new Date(now - 190_000).toISOString();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 180_000).toISOString() },
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      rideChatMessages: [{
        senderUserId: 'test-user',
        createdAt: new Date(now - 20_000).toISOString(),
      }],
      service: {
        id: 'ride-no-show-driver-chat-signal',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt,
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 191_000).toISOString(),
      },
    });

    const response = await request(
      '/services/ride-no-show-driver-chat-signal/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'NO_SHOW_WAITING_PERIOD_NOT_MET',
      requiredWaitSeconds: 300,
      activitySignalDetected: false,
      signalSource: null,
    });
    expect(database.runs.some(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'),
    )).toBe(false);
  });

  it('extends the no-show wait only when passenger GPS movement approaches pickup', async () => {
    const now = Date.now();
    const passengerLat = -5.531;
    const passengerLng = -47.43;
    const arrivedAt = new Date(now - 190_000).toISOString();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 180_000).toISOString() },
        { lat: passengerLat, lng: passengerLng - 0.00015, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      service: {
        id: 'ride-no-show-approaching',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt,
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 191_000).toISOString(),
      },
    });

    const response = await request(
      '/services/ride-no-show-approaching/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'NO_SHOW_WAITING_PERIOD_NOT_MET',
      requiredWaitSeconds: 300,
      activitySignalDetected: true,
      signalSource: 'PASSENGER_MOVEMENT',
    });
  });

  it('does not extend the no-show wait when passenger GPS movement goes away from pickup', async () => {
    const now = Date.now();
    const passengerLat = -5.531;
    const passengerLng = -47.43;
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 180_000).toISOString() },
        { lat: passengerLat, lng: passengerLng + 0.00015, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      service: {
        id: 'ride-no-show-moving-away',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt: new Date(now - 190_000).toISOString(),
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 191_000).toISOString(),
      },
    });

    const response = await request(
      '/services/ride-no-show-moving-away/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'NO_SHOW_WAITING_PERIOD_NOT_MET',
      requiredWaitSeconds: 300,
      activitySignalDetected: false,
      signalSource: null,
    });
    expect(database.runs.some(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'),
    )).toBe(false);
  });

  it('does not create another no-show charge when the ride is already paid', async () => {
    const now = Date.now();
    const passengerLat = -5.531;
    const passengerLng = -47.45;
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 350_000).toISOString() },
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      service: {
        id: 'ride-no-show-paid',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt: new Date(now - 350_000).toISOString(),
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CARD',
        paymentStatus: 'PAID',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 351_000).toISOString(),
      },
    });

    const response = await request(
      '/services/ride-no-show-paid/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'))).toBe(false);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('SET "status"=?') &&
      sql.includes('"cancellationFee"') &&
      values.includes(0),
    )).toBe(true);
  });

  it('routes no-show claims to review when passenger GPS is unavailable', async () => {
    const now = Date.now();
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      service: {
        id: 'ride-no-show-review',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt: new Date(now - 350_000).toISOString(),
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: null,
        passengerArrivalLng: null,
        passengerArrivalCapturedAt: null,
      },
    });

    const response = await request(
      '/services/ride-no-show-review/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    expect(await response.json()).toMatchObject({ code: 'NO_SHOW_REQUIRES_REVIEW' });
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'))).toBe(false);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT OR IGNORE INTO "SupportTicket"') &&
      sql.includes('"serviceRequestId","eventKey"') &&
      values.includes('ride-no-show-review') &&
      values.includes('RIDE_DRIVER_NO_SHOW_REVIEW:ride-no-show-review') &&
      values.includes('test-user'),
    )).toBe(true);
  });

  it('routes no-show claims to review when driver GPS is future-dated', async () => {
    const now = Date.now();
    const passengerLat = -5.531;
    const passengerLng = -47.45;
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: {
        lat: -5.53,
        lng: -47.45,
        updatedAt: new Date(now + 60_000).toISOString(),
      },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 340_000).toISOString() },
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      service: {
        id: 'ride-no-show-future-driver-gps',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt: new Date(now - 350_000).toISOString(),
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        paymentMethod: 'CASH',
        paymentStatus: 'PENDING',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 345_000).toISOString(),
      },
    });

    const response = await request(
      '/services/ride-no-show-future-driver-gps/no-show',
      makeEnv(database),
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({ code: 'NO_SHOW_REQUIRES_REVIEW' });
    expect(database.statements.some((sql) => sql.includes('INSERT OR IGNORE INTO "RideFinancialLedger"'))).toBe(false);
  });

  it('keeps a no-show ride active when a card authorization release is unconfirmed', async () => {
    const now = Date.now();
    const arrivedAt = new Date(now - 350_000).toISOString();
    const passengerLat = -5.531;
    const passengerLng = -47.45;
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      providerLocation: { lat: -5.53, lng: -47.45, updatedAt: new Date(now).toISOString() },
      rideLocations: [
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 340_000).toISOString() },
        { lat: passengerLat, lng: passengerLng, capturedAt: new Date(now - 10_000).toISOString() },
      ],
      paymentTransaction: {
        externalId: 'order-no-show',
        status: 'AUTHORIZED',
        idempotencyKey: 'ride:ride-no-show-card:authorization',
      },
      service: {
        id: 'ride-no-show-card',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'ARRIVED',
        arrivedAt,
        category: 'carro',
        originLat: -5.53,
        originLng: -47.45,
        finalAmount: 42.5,
        suggestedPrice: 42.5,
        paymentMethod: 'CARD',
        paymentStatus: 'AUTHORIZED',
        cancellationPolicySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        passengerArrivalLat: passengerLat,
        passengerArrivalLng: passengerLng,
        passengerArrivalCapturedAt: new Date(now - 345_000).toISOString(),
      },
    });
    const mercadoPagoFetch = vi.fn(async () => Response.json({ error: 'still authorized' }, { status: 500 }));
    vi.stubGlobal('fetch', mercadoPagoFetch);
    const env = {
      ...makeEnv(database),
      MERCADOPAGO_ONLINE_ACCESS_TOKEN: 'test-access-token',
    };

    const response = await request(
      '/services/ride-no-show-card/no-show',
      env,
      { method: 'POST' },
      'PROVIDER',
    );

    expect(response.status).toBe(502);
    await expect(response.json()).resolves.toMatchObject({
      code: 'NO_SHOW_PAYMENT_RELEASE_UNCONFIRMED',
    });
    expect(database.runs.some(({ sql }) => sql.includes('SET "status"=?') && sql.includes('"cancellationFee"'))).toBe(false);
    expect(database.runs.some(({ sql }) =>
      sql.includes(`SET "cancellationVerificationStatus"='REVIEW_REQUIRED'`),
    )).toBe(true);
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
      manifest: {
        schemaVersion: 3,
        key: 'client_ride_chat',
        requiredNativeSlots: [
          'ride_chat_header',
          'ride_chat_messages',
          'ride_chat_composer',
        ],
      },
    });
  });

  it('serves only complete driver network compositions from D1', async () => {
    const document = {
      type: 'safe_area',
      props: { bottom: false },
      children: [
        {
          type: 'column',
          children: [
            'provider_network_header',
            'native_content',
            'provider_network_navigation',
          ].map((name) => ({
            type: 'native_slot',
            props: { name },
          })),
        },
      ],
    };
    const database = createDatabase({
      role: 'PROVIDER',
      layout: {
        id: 'sdui-screen-provider_network',
        key: 'provider_network',
        title: 'Rede de motoristas',
        version: 2,
        updatedAt: '2026-11-20T00:00:00.000Z',
        document: JSON.stringify(document),
      },
    });

    const response = await request(
      '/layout/screen?key=provider_network',
      makeEnv(database),
      undefined,
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      key: 'provider_network',
      source: 'db',
      document,
    });
  });

  it('restricts courier and merchant screen layouts to their own roles', async () => {
    const courierResponse = await request(
      '/layout/screen?key=delivery_driver_home',
      makeEnv(createDatabase({ role: 'DELIVERY_DRIVER' })),
      undefined,
      'DELIVERY_DRIVER',
    );
    const merchantResponse = await request(
      '/layout/screen?key=store_owner_home',
      makeEnv(createDatabase({ role: 'STORE_OWNER' })),
      undefined,
      'STORE_OWNER',
    );
    const deniedResponse = await request(
      '/layout/screen?key=store_owner_home',
      makeEnv(createDatabase({ role: 'CLIENT' })),
      undefined,
      'CLIENT',
    );

    expect(courierResponse.status).toBe(200);
    expect(merchantResponse.status).toBe(200);
    expect(deniedResponse.status).toBe(403);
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
      schemaVersion: 3,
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
      primary: '#4B67CA',
      background: '#FFFFFF',
      surface: '#FFFFFF',
      muted: '#6B6B6B',
      border: '#FFFFFF',
      buttonRadius: 16,
      inputRadius: 16,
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
    expect(database.runs.some(({ sql }) =>
      sql.includes('UPDATE "ServiceRequest"') &&
      sql.includes('NOT EXISTS') &&
      sql.includes('FROM "RideCancellationProposal"'),
    )).toBe(true);
  });

  it('cancels the pending Point order and records direct payment before completing the ride', async () => {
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
      provider: {
        id: 'provider-1',
        userId: 'test-user',
        mercadoPagoPointAccountId: 'seller-1',
        mercadoPagoPointCredentialsEncrypted: credentials,
        mercadoPagoPointDeviceId: 'point-1',
      },
      service: {
        id: 'ride-point-complete-1',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
        finalAmount: 20,
      },
      paymentTransaction: {
        id: 'point-transaction-complete-1',
        serviceRequestId: 'ride-point-complete-1',
        method: 'MERCADOPAGO_POINT',
        status: 'PENDING',
        amount: 20,
        externalId: 'point-order-complete-1',
      },
    });
    const env = makeEnv(database);
    env.MERCADOPAGO_ENCRYPTION_KEY = encryptionKey;
    const order = (status: string) => ({
      id: 'point-order-complete-1',
      status,
      external_reference: 'ride-point-complete-1',
      currency_id: 'BRL',
      transactions: { payments: [{ amount: '20.00', status: 'pending' }] },
    });
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(Response.json(order('created')))
      .mockResolvedValueOnce(new Response(null, { status: 200 }))
      .mockResolvedValueOnce(Response.json(order('cancelled')));
    vi.stubGlobal('fetch', fetchMock);

    const response = await request(
      '/services/ride-point-complete-1/status',
      env,
      { method: 'POST', body: JSON.stringify({ status: 'COMPLETED' }) },
      'PROVIDER',
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      status: 'COMPLETED',
      paymentMethod: 'CASH',
      paymentStatus: 'PAID',
    });
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('UPDATE "PointPayment"') && values.includes('FAILED'),
    )).toBe(true);
    expect(database.runs.some(({ sql, values }) =>
      sql.includes('INSERT INTO "PaymentTransaction"') &&
      values.includes('cash:ride-point-complete-1'),
    )).toBe(true);
    expect(database.runs.some(({ sql }) =>
      sql.includes('INSERT INTO "AuditLog"') &&
      sql.includes('POINT_RIDE_SETTLED_ON_COMPLETION'),
    )).toBe(true);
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

  it('does not complete a ride while its cancellation and refund are pending', async () => {
    const database = createDatabase({
      role: 'PROVIDER',
      provider: { id: 'provider-1', userId: 'test-user' },
      service: {
        id: 'ride-cancellation-pending',
        clientId: 'client-1',
        providerId: 'provider-1',
        status: 'IN_PROGRESS',
        paymentMethod: 'CASH',
        paymentStatus: 'PAID',
        finalAmount: 10,
      },
      cancellationProposal: {
        id: 'proposal-refund-pending',
        serviceRequestId: 'ride-cancellation-pending',
        status: 'CASH_RETURN_PENDING',
      },
    });

    const response = await request(
      '/services/ride-cancellation-pending/status',
      makeEnv(database),
      {
        method: 'POST',
        body: JSON.stringify({ status: 'COMPLETED' }),
      },
      'PROVIDER',
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({
      code: 'RIDE_CANCELLATION_PENDING',
    });
    expect(database.runs.some(({ sql }) => sql.includes('UPDATE "ServiceRequest" SET "status"'))).toBe(false);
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
