import type {
  D1Database,
  DurableObjectNamespace,
  R2Bucket,
  R2UploadedPart,
} from '@cloudflare/workers-types';
import {
  liveLocationRoomName,
  parseLiveLocationPoint,
} from './lib/liveLocation';
import { handleStoreOrderCancellationDecision } from './storeMercadoPagoWorker';
import {
  commonsImages,
  type CommonsSearchResponse,
} from './lib/wikimediaCommons';
import { handleStoreOnboardingRequest } from './storeOnboardingWorker';
import { handleStoreServiceRequest } from './storeServiceRequestWorker';
import { handleStoreDiningManagementRequest } from './storeDiningWorker';

type StoreManagementEnvironment = {
  DB: D1Database;
  RIDE_ROOMS?: DurableObjectNamespace;
  ASSETS_BUCKET?: R2Bucket;
  JWT_SECRET?: string;
  MAPBOX_ACCESS_TOKEN?: string;
};
type StoreManagementUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;
type StoreOrderNotification = {
  type: string;
  title: string;
  body: string;
  serviceId: string;
  dedupeKey: string;
  metadata: Record<string, unknown>;
  extraData: Record<string, string>;
};
type StoreOrderNotificationHandler = (
  userId: string,
  notification: StoreOrderNotification,
) => Promise<void>;

type ManagedStore = {
  id: string;
  placeId: string;
  slug: string;
  type: string;
  status: string;
  hasPreparedFoodMenu: number | boolean;
  name: string;
  description: string | null;
  whatsapp: string | null;
  bookingEnabled: number | boolean;
  pickupEnabled: number | boolean;
  brandColor: string;
  logoImage: string | null;
  heroImage: string | null;
  coverImage: string | null;
  searchHint: string | null;
  searchFields: string;
  deliveryEnabled: number | boolean;
  deliveryFeeCents: number;
  deliveryFeeMode: 'FIXED' | 'ABSORB_UP_TO_DISTANCE';
  deliveryFreeDistanceMeters: number;
  address: string;
  city: string;
  state: string;
  website: string | null;
  instagram: string | null;
  facebook: string | null;
};

const managedStoreSelect = `
  SELECT s."id",s."placeId",s."slug",s."type",s."status",s."name",
         s."hasPreparedFoodMenu",
         s."description",s."whatsapp",s."bookingEnabled",s."pickupEnabled",s."brandColor",
  s."logoImage",s."heroImage",s."coverImage",
  s."searchHint",s."searchFields",
         s."deliveryEnabled",s."deliveryFeeCents",
         s."deliveryFeeMode",s."deliveryFreeDistanceMeters",
         p."address",p."city",p."state",p."website",
         NULL AS "instagram",NULL AS "facebook"
  FROM "Store" s
  JOIN "ImportedPlace" p ON p."id"=s."placeId"
  JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
`;

const STORE_SEARCH_FIELDS = ['name', 'description', 'category'] as const;

function parseStoreSearchFields(value: string | null | undefined): string[] {
  const fields = (value ?? '')
    .split(',')
    .map((field) => field.trim())
    .filter((field) => STORE_SEARCH_FIELDS.includes(field as typeof STORE_SEARCH_FIELDS[number]));
  return fields.length > 0 ? [...new Set(fields)] : [...STORE_SEARCH_FIELDS];
}

function normalizeStoreSearchFields(value: unknown): string[] | null {
  if (
    !Array.isArray(value) ||
    value.length === 0 ||
    value.some(
      (field) =>
        typeof field !== 'string' ||
        !STORE_SEARCH_FIELDS.includes(field as typeof STORE_SEARCH_FIELDS[number]),
    ) ||
    new Set(value).size !== value.length
  ) {
    return null;
  }
  return [...value] as string[];
}

function serializeManagedStore(store: ManagedStore) {
  return {
    ...store,
    searchFields: parseStoreSearchFields(store.searchFields),
    deliveryEnabled: Number(store.deliveryEnabled) === 1,
    hasPreparedFoodMenu: Number(store.hasPreparedFoodMenu) === 1,
    pickupEnabled: Number(store.pickupEnabled) === 1,
    bookingEnabled: Number(store.bookingEnabled) === 1,
  };
}

function response(json: JsonResponse, body: unknown, status = 200): Response {
  const result = json(body, status);
  result.headers.set('Cache-Control', 'private, no-store');
  return result;
}

type StoreOrderChatChannel = 'STORE' | 'COURIER';

async function handleStoreOrderChatRoute(
  request: Request,
  env: StoreManagementEnvironment,
  path: string,
  user: StoreManagementUser,
  json: JsonResponse,
  notifyUser?: StoreOrderNotificationHandler,
): Promise<Response | null> {
  const match = path.match(
    /^\/store-orders\/([^/]+)\/chat\/(store|courier)\/messages$/,
  );
  if (!match) return null;

  let orderId: string;
  try {
    orderId = decodeURIComponent(match[1]!);
  } catch {
    return response(json, { error: 'Identificador de pedido inválido.' }, 400);
  }
  const channel: StoreOrderChatChannel =
    match[2] === 'store' ? 'STORE' : 'COURIER';
  const order = await env.DB.prepare(
    `SELECT o."id",o."userId",o."status",s."placeId" AS "storePlaceId",
            EXISTS(
              SELECT 1 FROM "StoreAdmin" sa
              WHERE sa."storeId"=s."placeId" AND sa."userId"=?
            ) AS "isStoreAdmin",
            (SELECT a."courierId" FROM "StoreDeliveryAssignment" a
             WHERE a."orderId"=o."id" AND a."status" IN ('PICKED_UP','DELIVERED')
             ORDER BY a."updatedAt" DESC LIMIT 1) AS "courierId",
            (SELECT a."status" FROM "StoreDeliveryAssignment" a
             WHERE a."orderId"=o."id" AND a."status" IN ('PICKED_UP','DELIVERED')
             ORDER BY a."updatedAt" DESC LIMIT 1) AS "courierAssignmentStatus"
     FROM "StoreOrder" o
     JOIN "Store" s ON s."id"=o."storeId"
     WHERE o."id"=? LIMIT 1`,
  )
    .bind(user.id, orderId)
    .first<{
      id: string;
      userId: string;
      status: string;
      storePlaceId: string;
      isStoreAdmin: number | boolean;
      courierId: string | null;
      courierAssignmentStatus: string | null;
    }>();
  if (!order) return response(json, { error: 'Pedido não encontrado.' }, 404);

  const isCustomer = user.role === 'CLIENT' && order.userId === user.id;
  const isStoreAdmin =
    ['PROVIDER', 'STORE_OWNER', 'STORE_ADMIN'].includes(user.role) &&
    Boolean(order.isStoreAdmin);
  const isAssignedCourier =
    user.role === 'DELIVERY_DRIVER' && order.courierId === user.id;
  const isParticipant =
    channel === 'STORE'
      ? isCustomer || isStoreAdmin
      : isCustomer || isAssignedCourier;
  if (!isParticipant) {
    return response(
      json,
      { error: 'Apenas os participantes deste pedido podem acessar a conversa.' },
      403,
    );
  }

  const courierChatAvailable =
    order.courierAssignmentStatus !== null &&
    ['OUT_FOR_DELIVERY', 'COMPLETED'].includes(order.status);
  if (channel === 'COURIER' && !courierChatAvailable) {
    return response(
      json,
      { error: 'Esta conversa ainda não está disponível para o pedido.' },
      409,
    );
  }

  if (request.method === 'GET') {
    await env.DB.prepare(
      `UPDATE "Notification" SET "readAt"=?
       WHERE "userId"=? AND "type"='STORE_ORDER_CHAT_MESSAGE'
         AND "dedupeKey" LIKE ? AND "readAt" IS NULL`,
    )
      .bind(
        new Date().toISOString(),
        user.id,
        `STORE_ORDER_CHAT_MESSAGE:${orderId}:${channel}:%`,
      )
      .run();
    const result = await env.DB.prepare(
      `SELECT m."id",m."channel",m."senderUserId",u."name" AS "senderName",
              u."role" AS "senderRole",m."body",m."createdAt"
       FROM (
         SELECT "id","channel","senderUserId","body","createdAt"
         FROM "StoreOrderChatMessage"
         WHERE "orderId"=? AND "channel"=?
         ORDER BY "createdAt" DESC LIMIT 100
       ) m
       JOIN "User" u ON u."id"=m."senderUserId"
       ORDER BY m."createdAt" ASC`,
    )
      .bind(orderId, channel)
      .all<{
        id: string;
        channel: StoreOrderChatChannel;
        senderUserId: string;
        senderName: string | null;
        senderRole: string;
        body: string;
        createdAt: string;
      }>();
    return response(
      json,
      {
        canSend:
          !['COMPLETED', 'CANCELLED'].includes(order.status) &&
          (channel === 'STORE' || order.status === 'OUT_FOR_DELIVERY'),
        messages: (result.results ?? []).map((message) => ({
          ...message,
          mine: message.senderUserId === user.id,
        })),
      },
    );
  }

  if (request.method !== 'POST') {
    return response(json, { error: 'Método não permitido.' }, 405);
  }
  if (
    ['COMPLETED', 'CANCELLED'].includes(order.status) ||
    (channel === 'COURIER' && order.status !== 'OUT_FOR_DELIVERY')
  ) {
    return response(
      json,
      { error: 'Não é possível enviar mensagens nesta etapa do pedido.' },
      409,
    );
  }
  const input = await readJson(request);
  const body =
    typeof input?.body === 'string' ? input.body.trim() : '';
  if (!body || body.length > 2000) {
    return response(
      json,
      { error: 'A mensagem deve ter entre 1 e 2000 caracteres.' },
      400,
    );
  }

  const id = crypto.randomUUID();
  const createdAt = new Date().toISOString();
  await env.DB.prepare(
    `INSERT INTO "StoreOrderChatMessage"
       ("id","orderId","channel","senderUserId","body","createdAt")
     VALUES (?,?,?,?,?,?)`,
  )
    .bind(id, orderId, channel, user.id, body, createdAt)
    .run();
  const sender = await env.DB.prepare(
    `SELECT "name","role" FROM "User" WHERE "id"=? LIMIT 1`,
  )
    .bind(user.id)
    .first<{ name: string | null; role: string }>();
  const recipientRole =
    channel === 'STORE'
      ? user.role === 'CLIENT'
        ? 'PROVIDER'
        : 'CLIENT'
      : user.role === 'CLIENT'
        ? 'DELIVERY_DRIVER'
        : 'CLIENT';
  const recipients =
    channel === 'STORE' && user.role === 'CLIENT'
      ? await env.DB.prepare(
          `SELECT "userId" FROM "StoreAdmin" WHERE "storeId"=? AND "userId"<>?`,
        )
          .bind(order.storePlaceId, user.id)
          .all<{ userId: string }>()
      : null;
  const recipientIds =
    channel === 'STORE' && user.role === 'CLIENT'
      ? (recipients?.results ?? []).map(({ userId }) => userId)
      : [
          user.id === order.userId
            ? channel === 'STORE'
              ? null
              : order.courierId
            : order.userId,
        ].filter((recipientId): recipientId is string => recipientId !== null);
  if (notifyUser) {
    await Promise.all(
      recipientIds.map(async (recipientId) => {
        try {
          await notifyUser(recipientId, {
            type: 'STORE_ORDER_CHAT_MESSAGE',
            title: `${sender?.name?.trim() || 'Participante'} enviou uma mensagem`,
            body: body.slice(0, 120),
            serviceId: orderId,
            dedupeKey: `STORE_ORDER_CHAT_MESSAGE:${orderId}:${channel}:${id}:${recipientId}`,
            metadata: { orderId, channel, senderUserId: user.id },
            extraData: {
              screen: 'store_order_chat',
              orderId,
              channel,
              audience: recipientRole,
            },
          });
        } catch (error) {
          console.warn('Falha ao notificar mensagem do chat do pedido', {
            orderId,
            channel,
            recipientId,
            error,
          });
        }
      }),
    );
  }

  return response(
    json,
    {
      id,
      orderId,
      channel,
      senderUserId: user.id,
      senderName: sender?.name ?? null,
      senderRole: sender?.role ?? user.role,
      body,
      createdAt,
      mine: true,
    },
    201,
  );
}

async function storePickupPin(secret: string, orderId: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const digest = new Uint8Array(
    await crypto.subtle.sign(
      'HMAC',
      key,
      new TextEncoder().encode(`store-pickup:${orderId}`),
    ),
  );
  return String(new DataView(digest.buffer).getUint32(0, false) % 1_000_000).padStart(6, '0');
}

function optionalText(value: unknown, maxLength: number): string | null | undefined {
  if (value === null || value === '') return null;
  if (typeof value !== 'string') return undefined;
  const text = value.trim();
  return text.length <= maxLength ? text : undefined;
}

function courierVehicleInput(input: Record<string, unknown> | null): {
  vehicleType: string;
  vehicleBrand: string;
  vehicleModel: string;
  vehicleColor: string;
  vehicleYear: string;
  vehiclePlate: string | null;
} | null {
  if (!input) return null;
  const vehicleType = typeof input.vehicleType === 'string'
    ? input.vehicleType.trim().toLowerCase()
    : '';
  const vehicleBrand = typeof input.vehicleBrand === 'string' ? input.vehicleBrand.trim() : '';
  const vehicleModel = typeof input.vehicleModel === 'string' ? input.vehicleModel.trim() : '';
  const vehicleColor = typeof input.vehicleColor === 'string' ? input.vehicleColor.trim() : '';
  const vehicleYear = typeof input.vehicleYear === 'string' ? input.vehicleYear.trim() : '';
  const plateInput = typeof input.vehiclePlate === 'string' ? input.vehiclePlate.trim() : '';
  const vehiclePlate = plateInput ? plateInput.toUpperCase().replace(/\s/g, '') : null;
  const year = Number(vehicleYear);
  const currentYear = new Date().getUTCFullYear();
  if (
    !['moto', 'bicicleta', 'carro'].includes(vehicleType) ||
    vehicleBrand.length < 2 || vehicleBrand.length > 80 ||
    vehicleModel.length < 2 || vehicleModel.length > 80 ||
    vehicleColor.length < 2 || vehicleColor.length > 40 ||
    !/^\d{4}$/.test(vehicleYear) || year < 1900 || year > currentYear + 1 ||
    (vehicleType === 'bicicleta' ? vehiclePlate !== null : !vehiclePlate || !/^[A-Z0-9-]{4,10}$/.test(vehiclePlate))
  ) {
    return null;
  }
  return { vehicleType, vehicleBrand, vehicleModel, vehicleColor, vehicleYear, vehiclePlate };
}
function optionalHttpsUrl(value: unknown): string | null | undefined {
  const text = optionalText(value, 2048);
  if (text == null || text === undefined) return text;
  try {
    const url = new URL(text);
    return url.protocol === 'https:' ? url.toString() : undefined;
  } catch {
    return undefined;
  }
}

function isMoney(value: unknown): value is number {
  return typeof value === 'number' &&
    Number.isSafeInteger(value) &&
    value >= 0 &&
    value <= 100_000_000;
}

async function pinHash(secret: string, pin: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const digest = new Uint8Array(
    await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(pin)),
  );
  return Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join('');
}

async function customerDeliveryPin(secret: string, orderId: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const digest = new Uint8Array(
    await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`customer:${orderId}`)),
  );
  const value = new DataView(digest.buffer).getUint32(0, false) % 1_000_000;
  return String(value).padStart(6, '0');
}

function isPin(value: unknown): value is string {
  return typeof value === 'string' && /^\d{6}$/.test(value);
}

function distanceMeters(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const radians = (value: number) => value * Math.PI / 180;
  const a = radians(lat2 - lat1);
  const b = radians(lng2 - lng1);
  const value =
    Math.sin(a / 2) ** 2 +
    Math.cos(radians(lat1)) * Math.cos(radians(lat2)) * Math.sin(b / 2) ** 2;
  return 6_371_000 * 2 * Math.atan2(Math.sqrt(value), Math.sqrt(1 - value));
}

async function readJson(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const value: unknown = await request.json();
    return value !== null && typeof value === 'object' && !Array.isArray(value)
      ? value as Record<string, unknown>
      : null;
  } catch (error) {
    if (error instanceof SyntaxError) return null;
    throw error;
  }
}

async function managedStore(
  env: StoreManagementEnvironment,
  userId: string,
  storeId: string,
): Promise<ManagedStore | null> {
  return env.DB.prepare(
    `${managedStoreSelect}
     WHERE sa."userId"=? AND s."id"=? LIMIT 1`,
  )
    .bind(userId, storeId)
    .first<ManagedStore>();
}

async function notifyStoreDeliveryStatus(
  env: StoreManagementEnvironment,
  storeId: string,
  orderId: string,
  notification: {
    type: string;
    title: string;
    body: string;
  },
  notifyUser?: StoreOrderNotificationHandler,
): Promise<void> {
  if (!notifyUser) return;
  const owner = await env.DB.prepare(
    `SELECT sa."userId" FROM "Store" s
     JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
     WHERE s."id"=? LIMIT 1`,
  )
    .bind(storeId)
    .first<{ userId: string }>();
  if (!owner) return;
  try {
    await notifyUser(owner.userId, {
      ...notification,
      serviceId: orderId,
      dedupeKey: `${notification.type}:${orderId}`,
      metadata: { orderId },
      extraData: { type: notification.type, orderId },
    });
  } catch (error) {
    console.error('Não foi possível notificar a loja sobre a entrega', {
      orderId,
      type: notification.type,
      error,
    });
  }
}

async function listStores(
  env: StoreManagementEnvironment,
  userId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `${managedStoreSelect}
     WHERE sa."userId"=?
     ORDER BY CASE WHEN EXISTS (
       SELECT 1 FROM "StoreNetworkMember" member
       WHERE member."storeId"=s."id" AND member."role"='MATRIX'
     ) THEN 0 ELSE 1 END,s."name" ASC LIMIT 50`,
  )
    .bind(userId)
    .all<ManagedStore>();
  return response(
    json,
    (result.results ?? []).map(serializeManagedStore),
  );
}

async function updateStore(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  json: JsonResponse,
): Promise<Response> {
  const input = await readJson(request);
  if (!input) return response(json, { error: 'Dados inválidos.' }, 400);

  const name = input.name === undefined ? store.name : optionalText(input.name, 120);
  const address = input.address === undefined
    ? store.address
    : input.address === ''
    ? store.address
    : optionalText(input.address, 300);
  const description = input.description === undefined
    ? store.description
    : optionalText(input.description, 2000);
  const searchHint = input.searchHint === undefined
    ? store.searchHint ?? null
    : optionalText(input.searchHint, 80);
  const searchFields = input.searchFields === undefined
    ? parseStoreSearchFields(store.searchFields)
    : normalizeStoreSearchFields(input.searchFields);
  const whatsapp = input.whatsapp === undefined
    ? store.whatsapp
    : optionalText(input.whatsapp, 30);
  const bookingEnabled = input.bookingEnabled === undefined
    ? Number(store.bookingEnabled) === 1
    : input.bookingEnabled;
  const pickupEnabled = input.pickupEnabled === undefined
    ? Number(store.pickupEnabled) === 1
    : input.pickupEnabled;
  const brandColor = input.brandColor === undefined
    ? store.brandColor ?? '#4B67CA'
    : input.brandColor;
  const logoImage = input.logoImage === undefined
    ? store.logoImage ?? null
    : optionalHttpsUrl(input.logoImage);
  const heroImage = input.heroImage === undefined
    ? store.heroImage ?? null
    : optionalHttpsUrl(input.heroImage);
  const coverImage = input.coverImage === undefined
    ? store.coverImage ?? null
    : optionalHttpsUrl(input.coverImage);
  const deliveryEnabled = input.deliveryEnabled === undefined
    ? Number(store.deliveryEnabled) === 1
    : input.deliveryEnabled;
  const hasPreparedFoodMenu = input.hasPreparedFoodMenu === undefined
    ? Number(store.hasPreparedFoodMenu) === 1
    : input.hasPreparedFoodMenu;
  const deliveryFeeCents = input.deliveryFeeCents === undefined
    ? store.deliveryFeeCents
    : input.deliveryFeeCents;
  const deliveryFeeMode = input.deliveryFeeMode === undefined
    ? store.deliveryFeeMode ?? 'FIXED'
    : input.deliveryFeeMode;
  const deliveryFreeDistanceMeters = input.deliveryFreeDistanceMeters === undefined
    ? store.deliveryFreeDistanceMeters ?? 0
    : input.deliveryFreeDistanceMeters;
  const website = input.website === undefined
    ? store.website
    : optionalHttpsUrl(input.website);
  if (
    typeof name !== 'string' || name.trim().length === 0 ||
    typeof address !== 'string' ||
    description === undefined || whatsapp === undefined ||
    searchHint === undefined || searchFields === null ||
    typeof bookingEnabled !== 'boolean' ||
    typeof pickupEnabled !== 'boolean' ||
    typeof brandColor !== 'string' || !/^#[0-9a-fA-F]{6}$/.test(brandColor) ||
    logoImage === undefined || heroImage === undefined || coverImage === undefined ||
    typeof deliveryEnabled !== 'boolean' ||
    typeof hasPreparedFoodMenu !== 'boolean' ||
    (deliveryFeeMode !== 'FIXED' &&
      deliveryFeeMode !== 'ABSORB_UP_TO_DISTANCE') ||
    !isMoney(deliveryFeeCents) ||
    typeof deliveryFreeDistanceMeters !== 'number' ||
    !Number.isSafeInteger(deliveryFreeDistanceMeters) ||
    Number(deliveryFreeDistanceMeters) < 0 ||
    Number(deliveryFreeDistanceMeters) > 100_000 ||
    website === undefined ||
    (!deliveryEnabled &&
      (deliveryFeeCents !== 0 || deliveryFreeDistanceMeters !== 0)) ||
    (deliveryEnabled && deliveryFeeMode === 'FIXED' &&
      (deliveryFeeCents <= 0 || deliveryFreeDistanceMeters !== 0)) ||
    (deliveryEnabled && deliveryFeeMode === 'ABSORB_UP_TO_DISTANCE' &&
      deliveryFeeCents !== 0)
  ) {
    return response(json, { error: 'Confira os dados da loja.' }, 400);
  }

  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "Store" SET "name"=?,"description"=?,"whatsapp"=?,
         "bookingEnabled"=?,"pickupEnabled"=?,"brandColor"=?,"logoImage"=?,
         "heroImage"=?,"coverImage"=?,"searchHint"=?,"searchFields"=?,
         "deliveryEnabled"=?,"hasPreparedFoodMenu"=?,
         "deliveryFeeCents"=?,"deliveryFeeMode"=?,
         "deliveryFreeDistanceMeters"=?,"updatedAt"=? WHERE "id"=?`,
    ).bind(
      name.trim(),
      description,
      whatsapp,
      bookingEnabled ? 1 : 0,
      pickupEnabled ? 1 : 0,
      brandColor.toLowerCase(),
      logoImage,
      heroImage,
      coverImage,
      searchHint,
      searchFields.join(','),
      deliveryEnabled ? 1 : 0,
      hasPreparedFoodMenu ? 1 : 0,
      deliveryEnabled && deliveryFeeMode === 'FIXED' ? deliveryFeeCents : 0,
      deliveryEnabled ? deliveryFeeMode : 'FIXED',
      deliveryEnabled && deliveryFeeMode === 'ABSORB_UP_TO_DISTANCE'
        ? deliveryFreeDistanceMeters
        : 0,
      now,
      store.id,
    ),
    env.DB.prepare(
      `UPDATE "ImportedPlace" SET "name"=?,"address"=?,"whatsapp"=?,"website"=? WHERE "id"=?`,
    ).bind(name.trim(), address.trim(), whatsapp, website, store.placeId),
  ]);
  return response(json, serializeManagedStore({
    ...store,
    id: store.id,
    slug: store.slug,
    name: name.trim(),
    address: address.trim(),
    description,
    searchHint,
    searchFields: searchFields.join(','),
    whatsapp,
    bookingEnabled,
    pickupEnabled,
    brandColor: brandColor.toLowerCase(),
    logoImage,
    heroImage,
    coverImage,
    deliveryEnabled,
    hasPreparedFoodMenu,
    deliveryFeeCents: deliveryEnabled && deliveryFeeMode === 'FIXED'
      ? deliveryFeeCents
      : 0,
    deliveryFeeMode: deliveryEnabled ? deliveryFeeMode : 'FIXED',
    deliveryFreeDistanceMeters: deliveryEnabled &&
        deliveryFeeMode === 'ABSORB_UP_TO_DISTANCE'
      ? deliveryFreeDistanceMeters
      : 0,
    website,
    instagram: null,
    facebook: null,
  }));
}

type ProductInput = {
  name: string;
  description: string | null;
  priceCents: number;
  imageUrl: string | null;
  categoryId: string | null;
  featured: boolean;
  active: boolean;
  trackInventory: boolean;
  stockQuantity: number;
  compareAtPriceCents: number | null;
};

function parseProductInput(
  input: Record<string, unknown>,
  current?: Record<string, unknown>,
): ProductInput | null {
  const currentString = (value: unknown): string | null | undefined => {
    if (value === undefined || value === null) return null;
    return typeof value === 'string' ? value : undefined;
  };
  const name = input.name === undefined ? current?.name : optionalText(input.name, 120);
  const description = input.description === undefined
    ? currentString(current?.description)
    : optionalText(input.description, 2000);
  const priceCents = input.priceCents === undefined
    ? current?.priceCents
    : input.priceCents;
  const imageUrl = input.imageUrl === undefined
    ? currentString(current?.imageUrl)
    : optionalHttpsUrl(input.imageUrl);
  const categoryId = input.categoryId === undefined
    ? currentString(current?.categoryId)
    : optionalText(input.categoryId, 200);
  const featured = input.featured === undefined ? current?.featured ?? false : input.featured;
  const active = input.active === undefined ? current?.active ?? true : input.active;
  const trackInventory = input.trackInventory === undefined
    ? current?.trackInventory ?? false
    : input.trackInventory;
  const stockQuantity = input.stockQuantity === undefined
    ? current?.stockQuantity ?? 0
    : input.stockQuantity;
  const compareAtPriceCents = input.compareAtPriceCents === undefined
    ? current?.compareAtPriceCents ?? null
    : input.compareAtPriceCents;

  if (
    typeof name !== 'string' || name.trim().length === 0 ||
    description === undefined || !isMoney(priceCents) ||
    imageUrl === undefined || categoryId === undefined ||
    typeof featured !== 'boolean' || typeof active !== 'boolean' ||
    typeof trackInventory !== 'boolean' ||
    !Number.isSafeInteger(stockQuantity) || Number(stockQuantity) < 0 ||
    Number(stockQuantity) > 1_000_000 ||
    (compareAtPriceCents !== null &&
      (!isMoney(compareAtPriceCents) || compareAtPriceCents <= priceCents))
  ) {
    return null;
  }
  return {
    name: name.trim(),
    description,
    priceCents,
    imageUrl,
    categoryId,
    featured,
    active,
    trackInventory,
    stockQuantity: Number(stockQuantity),
    compareAtPriceCents: compareAtPriceCents as number | null,
  };
}

type VariantInput = {
  name: string;
  sku: string | null;
  priceCents: number | null;
  stockQuantity: number;
};

function parseVariants(value: unknown): VariantInput[] | null {
  if (value === undefined) return [];
  if (!Array.isArray(value) || value.length > 50) return null;
  const variants: VariantInput[] = [];
  const skus = new Set<string>();
  for (const raw of value) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
    const variant = raw as Record<string, unknown>;
    const name = optionalText(variant.name, 100);
    const sku = variant.sku === undefined
      ? null
      : optionalText(variant.sku, 80);
    const priceCents = variant.priceCents === undefined || variant.priceCents === null
      ? null
      : variant.priceCents;
    const stockQuantity = variant.stockQuantity ?? 0;
    if (
      !name || name.length === 0 || sku === undefined ||
      (priceCents !== null && !isMoney(priceCents)) ||
      !Number.isSafeInteger(stockQuantity) || Number(stockQuantity) < 0 ||
      Number(stockQuantity) > 1_000_000
    ) return null;
    const normalizedSku = sku?.toUpperCase() ?? null;
    if (normalizedSku && skus.has(normalizedSku)) return null;
    if (normalizedSku) skus.add(normalizedSku);
    variants.push({
      name,
      sku: normalizedSku,
      priceCents: priceCents as number | null,
      stockQuantity: Number(stockQuantity),
    });
  }
  return variants;
}

async function validateCategory(
  env: StoreManagementEnvironment,
  storeId: string,
  categoryId: string | null,
): Promise<boolean> {
  if (categoryId === null) return true;
  const category = await env.DB.prepare(
    `SELECT "id" FROM "StoreCategory"
     WHERE "id"=? AND "storeId"=? AND "active"=1 LIMIT 1`,
  )
    .bind(categoryId, storeId)
    .first<{ id: string }>();
  return category !== null;
}

type StoreNetworkProductPeer = {
  storeId: string;
  productId: string;
  categoryId: string | null;
};

async function getStoreNetworkRole(
  env: StoreManagementEnvironment,
  storeId: string,
): Promise<'MATRIX' | 'BRANCH' | null> {
  const member = await env.DB.prepare(
    `SELECT "role" FROM "StoreNetworkMember" WHERE "storeId"=? LIMIT 1`,
  )
    .bind(storeId)
    .first<{ role: 'MATRIX' | 'BRANCH' }>();
  return member?.role ?? null;
}

async function getSharedProductPeers(
  env: StoreManagementEnvironment,
  storeId: string,
  productId: string,
  categoryId: string | null,
): Promise<StoreNetworkProductPeer[]> {
  const result = await env.DB.prepare(
    `SELECT targetProduct."storeId",targetProduct."productId",
            targetCategory."categoryId"
     FROM "StoreNetworkProduct" sourceProduct
     JOIN "StoreNetworkMember" sourceMember
       ON sourceMember."networkId"=sourceProduct."networkId"
       AND sourceMember."storeId"=sourceProduct."storeId"
       AND sourceMember."role"='MATRIX'
     JOIN "StoreNetworkProduct" targetProduct
       ON targetProduct."networkId"=sourceProduct."networkId"
       AND targetProduct."productKey"=sourceProduct."productKey"
       AND targetProduct."storeId"<>sourceProduct."storeId"
     LEFT JOIN "StoreNetworkCategory" sourceCategory
       ON sourceCategory."networkId"=sourceProduct."networkId"
       AND sourceCategory."storeId"=sourceProduct."storeId"
       AND sourceCategory."categoryId"=?
     LEFT JOIN "StoreNetworkCategory" targetCategory
       ON targetCategory."networkId"=sourceCategory."networkId"
       AND targetCategory."categoryKey"=sourceCategory."categoryKey"
       AND targetCategory."storeId"=targetProduct."storeId"
     WHERE sourceProduct."storeId"=? AND sourceProduct."productId"=?`,
  )
    .bind(categoryId, storeId, productId)
    .all<StoreNetworkProductPeer>();
  return result.results ?? [];
}

async function sharedProductCreationStatements(
  env: StoreManagementEnvironment,
  storeId: string,
  productId: string,
  product: ProductInput,
  variants: VariantInput[],
  variantIds: string[],
  now: string,
): Promise<Array<ReturnType<D1Database['prepare']>>> {
  const network = await env.DB.prepare(
    `SELECT "networkId" FROM "StoreNetworkMember"
     WHERE "storeId"=? AND "role"='MATRIX' LIMIT 1`,
  )
    .bind(storeId)
    .first<{ networkId: string }>();
  if (!network) return [];

  const branchResult = await env.DB.prepare(
    `SELECT "storeId" FROM "StoreNetworkMember"
     WHERE "networkId"=? AND "role"='BRANCH'`,
  )
    .bind(network.networkId)
    .all<{ storeId: string }>();
  const branches = branchResult.results ?? [];
  if (branches.length === 0) return [];

  const categoryResult = product.categoryId
    ? await env.DB.prepare(
      `SELECT targetCategory."storeId",targetCategory."categoryId"
       FROM "StoreNetworkCategory" sourceCategory
       JOIN "StoreNetworkCategory" targetCategory
         ON targetCategory."networkId"=sourceCategory."networkId"
         AND targetCategory."categoryKey"=sourceCategory."categoryKey"
       WHERE sourceCategory."networkId"=? AND sourceCategory."storeId"=?
         AND sourceCategory."categoryId"=?`,
    )
      .bind(network.networkId, storeId, product.categoryId)
      .all<{ storeId: string; categoryId: string }>()
    : { results: [] };
  const categoryIds = new Map(
    (categoryResult.results ?? []).map(({ storeId: branchId, categoryId }) => [
      branchId,
      categoryId,
    ]),
  );
  const statements: Array<ReturnType<D1Database['prepare']>> = [
    env.DB.prepare(
      `INSERT INTO "StoreNetworkProduct"
         ("networkId","productKey","storeId","productId")
       VALUES (?,?,?,?)`,
    ).bind(network.networkId, productId, storeId, productId),
    ...variants.map((_, index) =>
      env.DB.prepare(
        `INSERT INTO "StoreNetworkVariant"
           ("networkId","productKey","variantKey","storeId","variantId")
         VALUES (?,?,?,?,?)`,
      ).bind(
        network.networkId,
        productId,
        variantIds[index],
        storeId,
        variantIds[index],
      ),
    ),
  ];

  for (const branch of branches) {
    const branchProductId = crypto.randomUUID();
    const branchVariantIds = variants.map(() => crypto.randomUUID());
    statements.push(
      env.DB.prepare(
        `INSERT INTO "StoreProduct"
           ("id","storeId","categoryId","name","description","priceCents",
            "imageUrl","featured","active","createdAt","updatedAt",
            "trackInventory","stockQuantity","compareAtPriceCents")
         VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
      ).bind(
        branchProductId,
        branch.storeId,
        categoryIds.get(branch.storeId) ?? null,
        product.name,
        product.description,
        product.priceCents,
        product.imageUrl,
        product.featured ? 1 : 0,
        product.active ? 1 : 0,
        now,
        now,
        variants.length > 0 || product.trackInventory ? 1 : 0,
        product.stockQuantity,
        product.compareAtPriceCents,
      ),
      env.DB.prepare(
        `INSERT INTO "StoreNetworkProduct"
           ("networkId","productKey","storeId","productId")
         VALUES (?,?,?,?)`,
      ).bind(network.networkId, productId, branch.storeId, branchProductId),
      ...variants.flatMap((variant, index) => [
        env.DB.prepare(
          `INSERT INTO "StoreProductVariant"
             ("id","storeId","productId","name","sku","priceCents",
              "stockQuantity","active","createdAt","updatedAt")
           VALUES (?,?,?,?,?,?,?,1,?,?)`,
        ).bind(
          branchVariantIds[index],
          branch.storeId,
          branchProductId,
          variant.name,
          variant.sku,
          variant.priceCents,
          variant.stockQuantity,
          now,
          now,
        ),
        env.DB.prepare(
          `INSERT INTO "StoreNetworkVariant"
             ("networkId","productKey","variantKey","storeId","variantId")
           VALUES (?,?,?,?,?)`,
        ).bind(
          network.networkId,
          productId,
          variantIds[index],
          branch.storeId,
          branchVariantIds[index],
        ),
      ]),
    );
  }
  return statements;
}

function categorySlug(name: string): string {
  return name
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 80);
}

async function categorySlugForStore(
  env: StoreManagementEnvironment,
  storeId: string,
  name: string,
  categoryId: string | null,
): Promise<string> {
  const base = categorySlug(name) || 'categoria';
  let slug = base;
  for (let suffix = 2; suffix <= 100; suffix += 1) {
    const existing = await env.DB.prepare(
      `SELECT "id" FROM "StoreCategory"
       WHERE "storeId"=? AND "slug"=? AND (? IS NULL OR "id"<>?)
       LIMIT 1`,
    )
      .bind(storeId, slug, categoryId, categoryId)
      .first<{ id: string }>();
    if (!existing) return slug;
    slug = `${base.slice(0, 75)}-${suffix}`;
  }
  return `${base.slice(0, 68)}-${crypto.randomUUID().slice(0, 10)}`;
}

async function syncSharedCategory(
  env: StoreManagementEnvironment,
  storeId: string,
  categoryId: string,
  detachProducts = false,
): Promise<void> {
  const source = await env.DB.prepare(
    `SELECT "name","slug","order","active","imageUrl","imageCredit",
            "imageLicense","imageLicenseUrl","imageSourceUrl","imageObjectKey"
     FROM "StoreCategory" WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(categoryId, storeId)
    .first<Record<string, unknown>>();
  if (!source || await getStoreNetworkRole(env, storeId) !== 'MATRIX') return;

  const network = await env.DB.prepare(
    `SELECT "networkId" FROM "StoreNetworkMember"
     WHERE "storeId"=? AND "role"='MATRIX' LIMIT 1`,
  )
    .bind(storeId)
    .first<{ networkId: string }>();
  if (!network) return;
  const branchResult = await env.DB.prepare(
    `SELECT "storeId" FROM "StoreNetworkMember"
     WHERE "networkId"=? AND "role"='BRANCH'`,
  )
    .bind(network.networkId)
    .all<{ storeId: string }>();

  const statements = [
    env.DB.prepare(
      `INSERT OR IGNORE INTO "StoreNetworkCategory"
         ("networkId","categoryKey","storeId","categoryId")
       VALUES (?,?,?,?)`,
    ).bind(network.networkId, categoryId, storeId, categoryId),
  ];
  for (const branch of branchResult.results ?? []) {
    const mappedCategory = await env.DB.prepare(
      `SELECT "categoryId" FROM "StoreNetworkCategory"
       WHERE "networkId"=? AND "categoryKey"=? AND "storeId"=? LIMIT 1`,
    )
      .bind(network.networkId, categoryId, branch.storeId)
      .first<{ categoryId: string }>();
    const existingCategory = mappedCategory
      ? null
      : await env.DB.prepare(
        `SELECT "id" FROM "StoreCategory"
         WHERE "storeId"=? AND "slug"=? LIMIT 1`,
      )
        .bind(branch.storeId, source.slug)
        .first<{ id: string }>();
    const targetCategoryId = mappedCategory?.categoryId ??
      existingCategory?.id ?? crypto.randomUUID();

    if (mappedCategory || existingCategory) {
      statements.push(
        env.DB.prepare(
          `UPDATE "StoreCategory"
           SET "name"=?,"slug"=?,"order"=?,"active"=?,"imageUrl"=?,
               "imageCredit"=?,"imageLicense"=?,"imageLicenseUrl"=?,
               "imageSourceUrl"=?,"imageObjectKey"=?,"updatedAt"=?
           WHERE "id"=? AND "storeId"=?`,
        ).bind(
          source.name,
          source.slug,
          source.order,
          Number(source.active) === 1 ? 1 : 0,
          source.imageUrl,
          source.imageCredit,
          source.imageLicense,
          source.imageLicenseUrl,
          source.imageSourceUrl,
          source.imageObjectKey,
          new Date().toISOString(),
          targetCategoryId,
          branch.storeId,
        ),
      );
    } else {
      statements.push(
        env.DB.prepare(
          `INSERT INTO "StoreCategory"
             ("id","storeId","name","slug","order","active","imageUrl",
              "imageCredit","imageLicense","imageLicenseUrl","imageSourceUrl",
              "imageObjectKey","createdAt","updatedAt")
           VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
        ).bind(
          targetCategoryId,
          branch.storeId,
          source.name,
          source.slug,
          source.order,
          Number(source.active) === 1 ? 1 : 0,
          source.imageUrl,
          source.imageCredit,
          source.imageLicense,
          source.imageLicenseUrl,
          source.imageSourceUrl,
          source.imageObjectKey,
          new Date().toISOString(),
          new Date().toISOString(),
        ),
      );
    }

    statements.push(
      env.DB.prepare(
        `INSERT OR IGNORE INTO "StoreNetworkCategory"
           ("networkId","categoryKey","storeId","categoryId")
         VALUES (?,?,?,?)`,
      ).bind(network.networkId, categoryId, branch.storeId, targetCategoryId),
    );
    if (detachProducts) {
      statements.push(
        env.DB.prepare(
          `UPDATE "StoreProduct" SET "categoryId"=NULL,"updatedAt"=?
           WHERE "storeId"=? AND "categoryId"=?`,
        ).bind(new Date().toISOString(), branch.storeId, targetCategoryId),
      );
    }
  }
  await env.DB.batch(statements);
}

async function listCategories(
  request: Request,
  env: StoreManagementEnvironment,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `SELECT c."id",c."name",c."slug",c."order",c."active",
            c."imageUrl",c."imageCredit",c."imageLicense",
            c."imageLicenseUrl",c."imageSourceUrl","imageObjectKey",
            COUNT(p."id") AS "productCount"
     FROM "StoreCategory" c
     LEFT JOIN "StoreProduct" p ON p."categoryId"=c."id" AND p."active"=1
     WHERE c."storeId"=?
     GROUP BY c."id"
     ORDER BY c."order" ASC,c."name" ASC LIMIT 500`,
  )
    .bind(storeId)
    .all();
  return response(json, (result.results ?? []).map((category) => ({
    ...category,
    imageUrl: category.imageObjectKey
      ? `${new URL(request.url).origin}/api/v1/store-category-images/${category.imageObjectKey}`
      : category.imageUrl,
    isUploadedImage: Boolean(category.imageObjectKey),
    imageObjectKey: undefined,
    active: Number(category.active) === 1,
    productCount: Number(category.productCount ?? 0),
  })));
}

async function saveCategory(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  categoryId: string | null,
  json: JsonResponse,
): Promise<Response> {
  if (await getStoreNetworkRole(env, store.id) === 'BRANCH') {
    return response(json, {
      error: 'Gerencie as categorias compartilhadas pela loja matriz.',
    }, 409);
  }
  let existing: Record<string, unknown> | null = null;
  if (categoryId) {
    existing = await env.DB.prepare(
      `SELECT "id","name","order","active","imageUrl","imageCredit",
              "imageLicense","imageLicenseUrl","imageSourceUrl","imageObjectKey"
       FROM "StoreCategory"
       WHERE "id"=? AND "storeId"=? LIMIT 1`,
    )
      .bind(categoryId, store.id)
      .first<Record<string, unknown>>();
    if (!existing) return response(json, { error: 'Categoria não encontrada.' }, 404);
  }

  const input = await readJson(request);
  if (!input) return response(json, { error: 'Dados inválidos.' }, 400);
  const name = input.name === undefined
    ? existing?.name
    : optionalText(input.name, 80);
  const order = input.order === undefined ? existing?.order ?? 0 : input.order;
  const active = input.active === undefined
    ? Number(existing?.active ?? 1) === 1
    : input.active;
  const imageUrl = input.imageUrl === undefined
    ? existing?.imageUrl ?? null
    : optionalHttpsUrl(input.imageUrl);
  const imageCredit = input.imageUrl === undefined
    ? existing?.imageCredit ?? null
    : optionalText(input.imageCredit, 240);
  const imageLicense = input.imageUrl === undefined
    ? existing?.imageLicense ?? null
    : optionalText(input.imageLicense, 120);
  const imageLicenseUrl = input.imageUrl === undefined
    ? existing?.imageLicenseUrl ?? null
    : optionalHttpsUrl(input.imageLicenseUrl);
  const imageSourceUrl = input.imageUrl === undefined
    ? existing?.imageSourceUrl ?? null
    : optionalHttpsUrl(input.imageSourceUrl);
  const oldObjectKey = typeof existing?.imageObjectKey === 'string'
    ? existing.imageObjectKey
    : null;
  const imageObjectKey = input.imageUrl === undefined ? oldObjectKey : null;
  if (
    typeof name !== 'string' || name.trim().length === 0 ||
    !Number.isSafeInteger(order) || Number(order) < 0 || Number(order) > 10_000 ||
    typeof active !== 'boolean' || imageUrl === undefined ||
    imageCredit === undefined || imageLicense === undefined ||
    imageLicenseUrl === undefined || imageSourceUrl === undefined
  ) {
    return response(json, { error: 'Confira o nome, a posição e o status da categoria.' }, 400);
  }

  const now = new Date().toISOString();
  const slug = await categorySlugForStore(
    env,
    store.id,
    name.trim(),
    categoryId,
  );
  if (categoryId) {
    await env.DB.prepare(
      `UPDATE "StoreCategory"
       SET "name"=?,"slug"=?,"order"=?,"active"=?,"imageUrl"=?,
           "imageCredit"=?,"imageLicense"=?,"imageLicenseUrl"=?,
           "imageSourceUrl"=?,"imageObjectKey"=?,"updatedAt"=?
       WHERE "id"=? AND "storeId"=?`,
    )
      .bind(
        name.trim(),
        slug,
        order,
        active ? 1 : 0,
        imageUrl,
        imageUrl ? imageCredit : null,
        imageUrl ? imageLicense : null,
        imageUrl ? imageLicenseUrl : null,
        imageUrl ? imageSourceUrl : null,
        imageObjectKey,
        now,
        categoryId,
        store.id,
      )
      .run();
    await syncSharedCategory(env, store.id, categoryId);
    if (input.imageUrl !== undefined && oldObjectKey && env.ASSETS_BUCKET) {
      await env.ASSETS_BUCKET.delete(oldObjectKey);
    }
    return response(json, {
      id: categoryId,
      name: name.trim(),
      slug,
      order,
      active,
      imageUrl,
      imageCredit: imageUrl ? imageCredit : null,
      imageLicense: imageUrl ? imageLicense : null,
      imageLicenseUrl: imageUrl ? imageLicenseUrl : null,
      imageSourceUrl: imageUrl ? imageSourceUrl : null,
      isUploadedImage: false,
    });
  }

  const id = crypto.randomUUID();
  await env.DB.prepare(
    `INSERT INTO "StoreCategory"
       ("id","storeId","name","slug","order","active","imageUrl",
        "imageCredit","imageLicense","imageLicenseUrl","imageSourceUrl",
        "createdAt","updatedAt")
     VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`,
  )
    .bind(
      id,
      store.id,
      name.trim(),
      slug,
      order,
      active ? 1 : 0,
      imageUrl,
      imageUrl ? imageCredit : null,
      imageUrl ? imageLicense : null,
      imageUrl ? imageLicenseUrl : null,
      imageUrl ? imageSourceUrl : null,
      now,
      now,
    )
    .run();
  await syncSharedCategory(env, store.id, id);
  return response(json, {
    id,
    name: name.trim(),
    slug,
    order,
    active,
    imageUrl,
    imageCredit: imageUrl ? imageCredit : null,
    imageLicense: imageUrl ? imageLicense : null,
    imageLicenseUrl: imageUrl ? imageLicenseUrl : null,
    imageSourceUrl: imageUrl ? imageSourceUrl : null,
    isUploadedImage: false,
  }, 201);
}

function matchesImageSignature(bytes: Uint8Array, contentType: string): boolean {
  if (contentType === 'image/jpeg') {
    return bytes.length >= 3 &&
      bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  }
  if (contentType === 'image/png') {
    return bytes.length >= 8 &&
      bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e &&
      bytes[3] === 0x47 && bytes[4] === 0x0d && bytes[5] === 0x0a &&
      bytes[6] === 0x1a && bytes[7] === 0x0a;
  }
  return contentType === 'image/webp' &&
    bytes.length >= 12 &&
    String.fromCharCode(...bytes.slice(0, 4)) === 'RIFF' &&
    String.fromCharCode(...bytes.slice(8, 12)) === 'WEBP';
}

async function readImageUpload(
  request: Request,
  json: JsonResponse,
): Promise<{ bytes: Uint8Array; contentType: string } | Response> {
  const contentType = request.headers.get('content-type')?.toLowerCase() ?? '';
  if (!['image/jpeg', 'image/png', 'image/webp'].includes(contentType)) {
    return response(json, { error: 'Use uma imagem JPG, PNG ou WEBP.' }, 415);
  }
  const declaredSize = Number(request.headers.get('content-length'));
  if (
    !request.body ||
    !Number.isSafeInteger(declaredSize) ||
    declaredSize < 1 ||
    declaredSize > 5 * 1024 * 1024
  ) {
    return response(json, { error: 'A imagem deve ter até 5 MB.' }, 413);
  }

  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let totalSize = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    totalSize += value.byteLength;
    if (totalSize > 5 * 1024 * 1024 || totalSize > declaredSize) {
      await reader.cancel();
      return response(json, { error: 'O tamanho da imagem é inválido.' }, 413);
    }
    chunks.push(value);
  }
  if (totalSize !== declaredSize) {
    return response(json, { error: 'O tamanho da imagem é inválido.' }, 400);
  }
  const bytes = new Uint8Array(totalSize);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  if (!matchesImageSignature(bytes, contentType)) {
    return response(json, { error: 'O conteúdo não corresponde ao formato da imagem.' }, 415);
  }
  return { bytes, contentType };
}

type CategoryImageFile = {
  bytes: Uint8Array;
  contentType: string;
};

type CategoryImageTarget = {
  imageObjectKey: string | null;
};

type CategoryImageAttribution = {
  imageCredit: string | null;
  imageLicense: string | null;
  imageLicenseUrl: string | null;
  imageSourceUrl: string | null;
};

async function categoryImageTarget(
  env: StoreManagementEnvironment,
  store: ManagedStore,
  categoryId: string,
  json: JsonResponse,
): Promise<CategoryImageTarget | Response> {
  const category = await env.DB.prepare(
    `SELECT "imageObjectKey" FROM "StoreCategory"
     WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(categoryId, store.id)
    .first<CategoryImageTarget>();
  return category ?? response(json, { error: 'Categoria não encontrada.' }, 404);
}

async function saveCategoryImage(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  categoryId: string,
  target: CategoryImageTarget,
  image: CategoryImageFile,
  attribution: CategoryImageAttribution,
  json: JsonResponse,
): Promise<Response> {
  if (await getStoreNetworkRole(env, store.id) === 'BRANCH') {
    return response(json, {
      error: 'Edite as imagens das categorias compartilhadas pela loja matriz.',
    }, 409);
  }
  const bucket = env.ASSETS_BUCKET;
  if (!bucket) {
    return response(json, { error: 'Armazenamento de imagens indisponível.' }, 503);
  }

  const key = crypto.randomUUID();
  const objectKey = `store-category-images/${key}`;
  await bucket.put(objectKey, image.bytes, {
    httpMetadata: {
      contentType: image.contentType,
      cacheControl: 'public, max-age=31536000, immutable',
    },
  });
  let uploaded: Awaited<ReturnType<R2Bucket['head']>>;
  try {
    uploaded = await bucket.head(objectKey);
  } catch (error) {
    await bucket.delete(objectKey);
    throw error;
  }
  if (
    !uploaded ||
    uploaded.size !== image.bytes.length ||
    uploaded.httpMetadata?.contentType !== image.contentType
  ) {
    await bucket.delete(objectKey);
    return response(json, { error: 'Não foi possível confirmar a imagem enviada.' }, 502);
  }

  const imageUrl = `${new URL(request.url).origin}/api/v1/store-category-images/${key}`;
  const now = new Date().toISOString();
  let updated = false;
  try {
    const result = await env.DB.prepare(
      `UPDATE "StoreCategory"
       SET "imageUrl"=?,"imageCredit"=?,"imageLicense"=?,
           "imageLicenseUrl"=?,"imageSourceUrl"=?,"imageObjectKey"=?,
           "updatedAt"=?
       WHERE "id"=? AND "storeId"=?`,
    )
      .bind(
        imageUrl,
        attribution.imageCredit,
        attribution.imageLicense,
        attribution.imageLicenseUrl,
        attribution.imageSourceUrl,
        objectKey,
        now,
        categoryId,
        store.id,
      )
      .run();
    updated = (result.meta?.changes ?? 0) > 0;
  } catch (error) {
    await bucket.delete(objectKey);
    throw error;
  }
  if (!updated) {
    await bucket.delete(objectKey);
    return response(json, { error: 'A categoria foi alterada. Atualize e tente novamente.' }, 409);
  }
  await syncSharedCategory(env, store.id, categoryId);
  if (target.imageObjectKey) {
    await bucket.delete(target.imageObjectKey);
  }
  return response(json, {
    imageUrl,
    isUploadedImage: true,
    ...attribution,
  }, 201);
}

async function uploadCategoryImage(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  categoryId: string,
  json: JsonResponse,
): Promise<Response> {
  const target = await categoryImageTarget(env, store, categoryId, json);
  if (target instanceof Response) return target;
  const image = await readImageUpload(request, json);
  if (image instanceof Response) return image;
  return saveCategoryImage(
    request,
    env,
    store,
    categoryId,
    target,
    image,
    {
      imageCredit: null,
      imageLicense: null,
      imageLicenseUrl: null,
      imageSourceUrl: null,
    },
    json,
  );
}

async function importCommonsCategoryImage(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  categoryId: string,
  json: JsonResponse,
): Promise<Response> {
  const target = await categoryImageTarget(env, store, categoryId, json);
  if (target instanceof Response) return target;
  const input = await readJson(request);
  const pageId = input?.pageId;
  if (!Number.isSafeInteger(pageId) || Number(pageId) < 1) {
    return response(json, { error: 'A imagem selecionada é inválida.' }, 400);
  }

  const commonsUrl = new URL('https://commons.wikimedia.org/w/api.php');
  commonsUrl.search = new URLSearchParams({
    action: 'query',
    pageids: String(pageId),
    prop: 'imageinfo',
    iiprop: 'url|extmetadata',
    iiurlwidth: '1024',
    format: 'json',
    origin: '*',
  }).toString();
  let commonsResponse: Response;
  try {
    commonsResponse = await fetch(commonsUrl, {
      headers: {
        'User-Agent': 'VeloDiretoApp/1.0 (https://velodireto.com.br)',
      },
      signal: AbortSignal.timeout(8000),
    });
  } catch (error) {
    console.error('Falha ao consultar a imagem no Wikimedia Commons', error);
    return response(json, { error: 'Não foi possível verificar a imagem selecionada.' }, 503);
  }
  if (!commonsResponse.ok) {
    console.error('Wikimedia Commons respondeu com erro', commonsResponse.status);
    return response(json, { error: 'Não foi possível verificar a imagem selecionada.' }, 503);
  }

  let commonsPayload: CommonsSearchResponse;
  try {
    commonsPayload = (await commonsResponse.json()) as CommonsSearchResponse;
  } catch (error) {
    console.error('Resposta inválida ao verificar imagem do Commons', error);
    return response(json, { error: 'Não foi possível verificar a imagem selecionada.' }, 502);
  }
  const illustration = commonsImages(commonsPayload).find(
    (image) => image.pageId === Number(pageId),
  );
  if (!illustration) {
    return response(
      json,
      { error: 'A imagem não possui formato ou licença reutilizável.' },
      422,
    );
  }

  let imageResponse: Response;
  try {
    imageResponse = await fetch(illustration.imageUrl, {
      redirect: 'manual',
      headers: {
        'User-Agent': 'VeloDiretoApp/1.0 (https://velodireto.com.br)',
      },
      signal: AbortSignal.timeout(8000),
    });
  } catch (error) {
    console.error('Falha ao baixar imagem do Wikimedia Commons', error);
    return response(json, { error: 'Não foi possível baixar a imagem selecionada.' }, 502);
  }
  if (!imageResponse.ok) {
    console.error('Wikimedia Commons respondeu com erro de imagem', imageResponse.status);
    return response(json, { error: 'Não foi possível baixar a imagem selecionada.' }, 502);
  }

  const contentType = imageResponse.headers
    .get('Content-Type')
    ?.split(';')[0]
    ?.trim()
    .toLowerCase();
  const maxSize = 5 * 1024 * 1024;
  const declaredSizeHeader = imageResponse.headers.get('Content-Length');
  const declaredSize = declaredSizeHeader === null
    ? null
    : Number(declaredSizeHeader);
  if (
    !contentType ||
    !['image/jpeg', 'image/png', 'image/webp'].includes(contentType)
  ) {
    return response(json, { error: 'O formato da imagem selecionada não é suportado.' }, 415);
  }
  if (
    declaredSize !== null &&
    (!Number.isSafeInteger(declaredSize) || declaredSize < 1 || declaredSize > maxSize)
  ) {
    return response(json, { error: 'A imagem selecionada deve ter até 5 MB.' }, 413);
  }
  const reader = imageResponse.body?.getReader();
  if (!reader) {
    return response(json, { error: 'Não foi possível ler a imagem selecionada.' }, 502);
  }
  const chunks: Uint8Array[] = [];
  let totalSize = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      totalSize += value.byteLength;
      if (totalSize > maxSize) {
        await reader.cancel();
        return response(json, { error: 'A imagem selecionada deve ter até 5 MB.' }, 413);
      }
      chunks.push(value);
    }
  } catch (error) {
    console.error('Falha ao ler imagem do Wikimedia Commons', error);
    return response(json, { error: 'Não foi possível ler a imagem selecionada.' }, 502);
  }
  if (totalSize === 0) {
    return response(json, { error: 'A imagem selecionada está vazia.' }, 415);
  }
  const bytes = new Uint8Array(totalSize);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  if (!matchesImageSignature(bytes, contentType)) {
    return response(json, { error: 'O conteúdo baixado não é uma imagem válida.' }, 415);
  }

  return saveCategoryImage(
    request,
    env,
    store,
    categoryId,
    target,
    { bytes, contentType },
    {
      imageCredit: illustration.artist || null,
      imageLicense: illustration.license || null,
      imageLicenseUrl: illustration.licenseUrl || null,
      imageSourceUrl: illustration.sourceUrl,
    },
    json,
  );
}

async function reorderCategories(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  json: JsonResponse,
): Promise<Response> {
  const networkRole = await getStoreNetworkRole(env, store.id);
  if (networkRole === 'BRANCH') {
    return response(json, {
      error: 'Gerencie a ordem das categorias compartilhadas pela loja matriz.',
    }, 409);
  }
  const input = await readJson(request);
  const categoryIds = input?.categoryIds;
  if (
    !Array.isArray(categoryIds) ||
    categoryIds.length === 0 ||
    categoryIds.length > 500 ||
    categoryIds.some((id) => typeof id !== 'string' || id.length === 0) ||
    new Set(categoryIds).size !== categoryIds.length
  ) {
    return response(json, { error: 'A ordem das categorias é inválida.' }, 400);
  }

  const existing = await env.DB.prepare(
    `SELECT "id" FROM "StoreCategory" WHERE "storeId"=?`,
  )
    .bind(store.id)
    .all<{ id: string }>();
  const existingIds = (existing.results ?? []).map((category) => category.id);
  const requestedIds = new Set(categoryIds as string[]);
  if (
    existingIds.length !== categoryIds.length ||
    existingIds.some((id) => !requestedIds.has(id))
  ) {
    return response(
      json,
      { error: 'As categorias foram alteradas. Atualize a lista e tente novamente.' },
      409,
    );
  }

  const now = new Date().toISOString();
  const statements = (categoryIds as string[]).map((id, order) =>
    env.DB.prepare(
        `UPDATE "StoreCategory" SET "order"=?,"updatedAt"=?
         WHERE "id"=? AND "storeId"=?`,
      ).bind(order, now, id, store.id),
  );
  if (networkRole === 'MATRIX') {
    const network = await env.DB.prepare(
      `SELECT "networkId" FROM "StoreNetworkMember"
       WHERE "storeId"=? AND "role"='MATRIX' LIMIT 1`,
    )
      .bind(store.id)
      .first<{ networkId: string }>();
    if (network) {
      const placeholders = categoryIds.map(() => '?').join(',');
      const sharedCategories = await env.DB.prepare(
        `SELECT sourceCategory."categoryId" AS "sourceCategoryId",
                targetCategory."storeId",targetCategory."categoryId"
         FROM "StoreNetworkCategory" sourceCategory
         JOIN "StoreNetworkCategory" targetCategory
           ON targetCategory."networkId"=sourceCategory."networkId"
           AND targetCategory."categoryKey"=sourceCategory."categoryKey"
         WHERE sourceCategory."networkId"=? AND sourceCategory."storeId"=?
           AND sourceCategory."categoryId" IN (${placeholders})`,
      )
        .bind(network.networkId, store.id, ...(categoryIds as string[]))
        .all<{
          sourceCategoryId: string;
          storeId: string;
          categoryId: string;
        }>();
      const orderBySourceCategory = new Map(
        (categoryIds as string[]).map((id, order) => [id, order]),
      );
      for (const category of sharedCategories.results ?? []) {
        const order = orderBySourceCategory.get(category.sourceCategoryId);
        if (order === undefined || category.storeId === store.id) continue;
        statements.push(
          env.DB.prepare(
            `UPDATE "StoreCategory" SET "order"=?,"updatedAt"=?
             WHERE "id"=? AND "storeId"=?`,
          ).bind(order, now, category.categoryId, category.storeId),
        );
      }
    }
  }
  await env.DB.batch(statements);
  return response(json, { categoryIds });
}

function managedStoreImageObjectKey(
  imageUrl: string | null,
  origin: string,
): string | null {
  if (!imageUrl) return null;
  try {
    const url = new URL(imageUrl);
    if (url.origin !== origin) return null;
    const match = url.pathname.match(/^\/api\/v1\/store-images\/([0-9a-f-]{36})$/i);
    return match ? `store-images/${match[1]}` : null;
  } catch {
    return null;
  }
}

async function uploadStoreLogoImage(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  json: JsonResponse,
): Promise<Response> {
  if (!env.ASSETS_BUCKET) {
    return response(json, { error: 'Armazenamento de imagens indisponível.' }, 503);
  }
  const image = await readImageUpload(request, json);
  if (image instanceof Response) return image;
  const { bytes, contentType } = image;
  const key = crypto.randomUUID();
  const objectKey = `store-images/${key}`;
  await env.ASSETS_BUCKET.put(objectKey, bytes, {
    httpMetadata: {
      contentType,
      cacheControl: 'public, max-age=31536000, immutable',
    },
  });
  const uploaded = await env.ASSETS_BUCKET.head(objectKey);
  if (
    !uploaded ||
    uploaded.size !== bytes.length ||
    uploaded.httpMetadata?.contentType !== contentType
  ) {
    await env.ASSETS_BUCKET.delete(objectKey);
    return response(json, { error: 'Não foi possível confirmar a imagem enviada.' }, 502);
  }

  const origin = new URL(request.url).origin;
  const logoImage = `${origin}/api/v1/store-images/${key}`;
  const now = new Date().toISOString();
  let updated = false;
  try {
    const result = await env.DB.prepare(
      `UPDATE "Store" SET "logoImage"=?,"updatedAt"=? WHERE "id"=?`,
    )
      .bind(logoImage, now, store.id)
      .run();
    updated = (result.meta?.changes ?? 0) > 0;
  } catch (error) {
    await env.ASSETS_BUCKET.delete(objectKey);
    throw error;
  }
  if (!updated) {
    await env.ASSETS_BUCKET.delete(objectKey);
    return response(json, { error: 'A loja foi alterada. Atualize e tente novamente.' }, 409);
  }

  const previousObjectKey = managedStoreImageObjectKey(store.logoImage, origin);
  if (previousObjectKey) await env.ASSETS_BUCKET.delete(previousObjectKey);
  return response(json, { ...store, logoImage }, 201);
}

async function uploadProductImage(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  json: JsonResponse,
): Promise<Response> {
  if (await getStoreNetworkRole(env, store.id) === 'BRANCH') {
    return response(json, {
      error: 'Edite as imagens dos produtos compartilhados pela loja matriz.',
    }, 409);
  }
  if (!env.ASSETS_BUCKET) {
    return response(json, { error: 'Armazenamento de imagens indisponível.' }, 503);
  }
  const product = await env.DB.prepare(
    `SELECT "id","imageUrl","categoryId" FROM "StoreProduct"
     WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(productId, store.id)
    .first<{ id: string; imageUrl: string | null; categoryId: string | null }>();
  if (!product) return response(json, { error: 'Produto não encontrado.' }, 404);
  const peers = await getSharedProductPeers(
    env,
    store.id,
    productId,
    product.categoryId,
  );

  const image = await readImageUpload(request, json);
  if (image instanceof Response) return image;
  const origin = new URL(request.url).origin;
  const previousObjectKey = managedStoreImageObjectKey(product.imageUrl, origin);

  const key = crypto.randomUUID();
  const objectKey = `store-images/${key}`;
  await env.ASSETS_BUCKET.put(objectKey, image.bytes, {
    httpMetadata: {
      contentType: image.contentType,
      cacheControl: 'public, max-age=31536000, immutable',
    },
  });
  const uploaded = await env.ASSETS_BUCKET.head(objectKey);
  if (
    !uploaded ||
    uploaded.size !== image.bytes.length ||
    uploaded.httpMetadata?.contentType !== image.contentType
  ) {
    await env.ASSETS_BUCKET.delete(objectKey);
    return response(json, { error: 'Não foi possível confirmar a imagem enviada.' }, 502);
  }

  const imageUrl = `${origin}/api/v1/store-images/${key}`;
  let updated = false;
  try {
    const now = new Date().toISOString();
    const statements = [
      env.DB.prepare(
      `UPDATE "StoreProduct" SET "imageUrl"=?,"updatedAt"=?
       WHERE "id"=? AND "storeId"=? AND "imageUrl" IS ?`,
      ).bind(imageUrl, now, productId, store.id, product.imageUrl),
      env.DB.prepare(
        `UPDATE "StoreProductMedia" SET "url"=?,"objectKey"=?,"updatedAt"=?
         WHERE "productId"=? AND "mediaType"='IMAGE' AND "position"=0`,
      ).bind(imageUrl, objectKey, now, productId),
    ];
    for (const peer of peers) {
      statements.push(
        env.DB.prepare(
          `UPDATE "StoreProduct" SET "imageUrl"=?,"updatedAt"=?
           WHERE "id"=? AND "storeId"=? AND "archivedAt" IS NULL`,
        ).bind(imageUrl, now, peer.productId, peer.storeId),
        env.DB.prepare(
          `UPDATE "StoreProductMedia" SET "url"=?,"objectKey"=NULL,
             "updatedAt"=?
           WHERE "productId"=? AND "mediaType"='IMAGE' AND "position"=0`,
        ).bind(imageUrl, now, peer.productId),
      );
    }
    const results = peers.length > 0
      ? await env.DB.batch(statements)
      : [await statements[0]!.run()];
    updated = (results[0]?.meta?.changes ?? 0) > 0;
  } catch (error) {
    await env.ASSETS_BUCKET.delete(objectKey);
    throw error;
  }
  if (!updated) {
    await env.ASSETS_BUCKET.delete(objectKey);
    return response(json, { error: 'O produto foi alterado. Atualize e tente novamente.' }, 409);
  }

  if (previousObjectKey) {
    const references = await env.DB.prepare(
      `SELECT
         (SELECT COUNT(*) FROM "Store" WHERE "logoImage"=?) +
         (SELECT COUNT(*) FROM "StoreProduct" WHERE "imageUrl"=?) AS "referenceCount"`,
    )
      .bind(product.imageUrl, product.imageUrl)
      .first<{ referenceCount: number }>();
    const previousImageReferences = Number(references?.referenceCount ?? 0);
    if (previousImageReferences === 0) {
    try {
      await env.ASSETS_BUCKET.delete(previousObjectKey);
    } catch (error) {
      console.warn('Não foi possível remover a imagem substituída do produto.', {
        productId,
        error,
      });
    }
    }
  }
  return response(json, { id: productId, imageUrl }, 201);
}

const PRODUCT_MEDIA_PART_SIZE = 8 * 1024 * 1024;
const PRODUCT_MEDIA_MAX_ITEMS = 10;
const PRODUCT_VIDEO_MAX_BYTES = 1024 * 1024 * 1024;
const PRODUCT_VIDEO_MAX_DURATION_MS = 120_000;

type ProductMediaUpload = {
  id: string;
  objectKey: string;
  uploadId: string;
  mediaType: 'IMAGE' | 'VIDEO';
  contentType: string;
  expectedSizeBytes: number;
  expiresAt: string;
};

function isProductMediaContentType(
  mediaType: unknown,
  contentType: unknown,
): mediaType is 'IMAGE' | 'VIDEO' {
  if (mediaType === 'IMAGE') {
    return ['image/jpeg', 'image/png', 'image/webp'].includes(
      String(contentType),
    );
  }
  return mediaType === 'VIDEO' &&
    ['video/mp4', 'video/quicktime'].includes(String(contentType));
}

async function createProductMediaUpload(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  json: JsonResponse,
): Promise<Response> {
  if (!env.ASSETS_BUCKET) {
    return response(json, { error: 'Armazenamento de mídia indisponível.' }, 503);
  }
  const product = await env.DB.prepare(
    `SELECT "id" FROM "StoreProduct" WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(productId, store.id)
    .first<{ id: string }>();
  if (!product) return response(json, { error: 'Produto não encontrado.' }, 404);

  const input = await readJson(request);
  const mediaType = input?.mediaType;
  const contentType = String(input?.contentType ?? '').toLowerCase();
  const sizeBytes = Number(input?.sizeBytes);
  const maxBytes =
    mediaType === 'VIDEO' ? PRODUCT_VIDEO_MAX_BYTES : 5 * 1024 * 1024;
  if (
    !input ||
    !isProductMediaContentType(mediaType, contentType) ||
    !Number.isSafeInteger(sizeBytes) ||
    sizeBytes < 1 ||
    sizeBytes > maxBytes
  ) {
    return response(json, { error: 'Tipo, tamanho ou duração da mídia inválido.' }, 400);
  }

  const sessionId = crypto.randomUUID();
  const objectKey = `store-media/${crypto.randomUUID()}`;
  const now = new Date();
  const expiresAt = new Date(now.getTime() + 24 * 60 * 60 * 1000).toISOString();
  const upload = await env.ASSETS_BUCKET.createMultipartUpload(objectKey, {
    httpMetadata: {
      contentType,
      cacheControl: 'public, max-age=31536000, immutable',
    },
  });
  const inserted = await env.DB.prepare(
    `INSERT INTO "StoreProductMediaUpload"
       ("id","storeId","productId","objectKey","uploadId","mediaType",
        "contentType","expectedSizeBytes","durationMs","status","createdAt","expiresAt")
     SELECT ?,?,?,?,?,?,?,?,NULL,'OPEN',?,?
     WHERE
       (SELECT COUNT(*) FROM "StoreProductMedia" WHERE "productId"=?) +
       (SELECT COUNT(*) FROM "StoreProductMediaUpload"
        WHERE "productId"=? AND "status"='OPEN' AND "expiresAt">?) < ?`,
  )
    .bind(
      sessionId,
      store.id,
      productId,
      objectKey,
      upload.uploadId,
      mediaType,
      contentType,
      sizeBytes,
      now.toISOString(),
      expiresAt,
      productId,
      productId,
      now.toISOString(),
      PRODUCT_MEDIA_MAX_ITEMS,
    )
    .run();
  if (!inserted.meta.changes) {
    await upload.abort();
    return response(
      json,
      { error: 'Um produto pode ter no máximo 10 mídias.' },
      409,
    );
  }
  return response(
    json,
    {
      sessionId,
      partSizeBytes: PRODUCT_MEDIA_PART_SIZE,
      expiresAt,
    },
    201,
  );
}

async function findProductMediaUpload(
  env: StoreManagementEnvironment,
  storeId: string,
  productId: string,
  sessionId: string,
): Promise<ProductMediaUpload | null> {
  return env.DB.prepare(
    `SELECT "id","objectKey","uploadId","contentType","expectedSizeBytes",
          "mediaType","expiresAt"
     FROM "StoreProductMediaUpload"
     WHERE "id"=? AND "storeId"=? AND "productId"=? AND "status"='OPEN'
     LIMIT 1`,
  )
    .bind(sessionId, storeId, productId)
    .first<ProductMediaUpload>();
}

async function uploadProductMediaPart(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  sessionId: string,
  partNumber: number,
  json: JsonResponse,
): Promise<Response> {
  if (!env.ASSETS_BUCKET || !request.body) {
    return response(json, { error: 'O envio da mídia não está disponível.' }, 503);
  }
  const upload = await findProductMediaUpload(env, store.id, productId, sessionId);
  if (!upload) return response(json, { error: 'Envio de mídia não encontrado.' }, 404);
  if (Date.parse(upload.expiresAt) <= Date.now()) {
    return response(json, { error: 'O envio expirou. Selecione a mídia novamente.' }, 410);
  }

  const partCount = Math.ceil(upload.expectedSizeBytes / PRODUCT_MEDIA_PART_SIZE);
  const expectedPartSize =
    partNumber === partCount
      ? upload.expectedSizeBytes - PRODUCT_MEDIA_PART_SIZE * (partCount - 1)
      : PRODUCT_MEDIA_PART_SIZE;
  const contentLength = Number(request.headers.get('content-length'));
  if (
    !Number.isInteger(partNumber) ||
    partNumber < 1 ||
    partNumber > partCount ||
    contentLength !== expectedPartSize
  ) {
    return response(json, { error: 'O trecho enviado tem tamanho inválido.' }, 400);
  }

  const bytes = new Uint8Array(expectedPartSize);
  const reader = request.body.getReader();
  let receivedBytes = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    if (value.byteLength > expectedPartSize - receivedBytes) {
      await reader.cancel();
      return response(json, { error: 'O trecho enviado tem tamanho inválido.' }, 400);
    }
    bytes.set(value, receivedBytes);
    receivedBytes += value.byteLength;
  }
  if (receivedBytes !== expectedPartSize) {
    return response(json, { error: 'O trecho enviado tem tamanho inválido.' }, 400);
  }

  const part = await env.ASSETS_BUCKET
    .resumeMultipartUpload(upload.objectKey, upload.uploadId)
    .uploadPart(partNumber, bytes);
  await env.DB.prepare(
    `INSERT INTO "StoreProductMediaUploadPart"
       ("uploadSessionId","partNumber","etag","sizeBytes")
     VALUES (?,?,?,?)
     ON CONFLICT("uploadSessionId","partNumber")
     DO UPDATE SET "etag"=excluded."etag","sizeBytes"=excluded."sizeBytes"`,
  )
    .bind(sessionId, partNumber, part.etag, expectedPartSize)
    .run();
  return response(json, { partNumber, receivedBytes: expectedPartSize });
}

export function hasExpectedMediaSignature(
  prefix: Uint8Array,
  mediaType: string,
  contentType: string,
): boolean {
  if (mediaType === 'IMAGE') return matchesImageSignature(prefix, contentType);
  return (
    mediaType === 'VIDEO' &&
    prefix.length >= 12 &&
    String.fromCharCode(...prefix.slice(4, 8)) === 'ftyp'
  );
}

async function readR2Range(
  bucket: R2Bucket,
  key: string,
  offset: number,
  length: number,
): Promise<Uint8Array | null> {
  const object = await bucket.get(key, { range: { offset, length } });
  return object ? new Uint8Array(await object.arrayBuffer()) : null;
}

function readUint32(bytes: Uint8Array, offset: number): number {
  return new DataView(
    bytes.buffer,
    bytes.byteOffset,
    bytes.byteLength,
  ).getUint32(offset);
}

function readUint64(bytes: Uint8Array, offset: number): number | null {
  const value =
    (BigInt(readUint32(bytes, offset)) << 32n) |
    BigInt(readUint32(bytes, offset + 4));
  return value <= BigInt(Number.MAX_SAFE_INTEGER) ? Number(value) : null;
}

export async function readMp4DurationMs(
  bucket: R2Bucket,
  key: string,
  fileSize: number,
): Promise<number | null> {
  let atomOffset = 0;
  for (let scanned = 0; scanned < 256 && atomOffset < fileSize; scanned += 1) {
    const header = await readR2Range(bucket, key, atomOffset, 16);
    if (!header || header.length < 8) return null;
    const size32 = readUint32(header, 0);
    const type = String.fromCharCode(...header.slice(4, 8));
    let headerSize = 8;
    let atomSize = size32;
    if (size32 === 1) {
      if (header.length < 16) return null;
      atomSize = readUint64(header, 8) ?? 0;
      headerSize = 16;
    } else if (size32 === 0) {
      atomSize = fileSize - atomOffset;
    }
    if (
      atomSize < headerSize ||
      atomOffset + atomSize > fileSize ||
      atomSize <= 0
    ) {
      return null;
    }

    if (type === 'moov') {
      const moovEnd = atomOffset + atomSize;
      let childOffset = atomOffset + headerSize;
      for (let childCount = 0; childCount < 256 && childOffset < moovEnd; childCount += 1) {
        const childHeader = await readR2Range(bucket, key, childOffset, 16);
        if (!childHeader || childHeader.length < 8) return null;
        const childSize32 = readUint32(childHeader, 0);
        const childType = String.fromCharCode(...childHeader.slice(4, 8));
        let childHeaderSize = 8;
        let childSize = childSize32;
        if (childSize32 === 1) {
          if (childHeader.length < 16) return null;
          childSize = readUint64(childHeader, 8) ?? 0;
          childHeaderSize = 16;
        } else if (childSize32 === 0) {
          childSize = moovEnd - childOffset;
        }
        if (
          childSize < childHeaderSize ||
          childOffset + childSize > moovEnd ||
          childSize <= 0
        ) {
          return null;
        }
        if (childType === 'mvhd') {
          const payload = await readR2Range(
            bucket,
            key,
            childOffset + childHeaderSize,
            Math.min(childSize - childHeaderSize, 32),
          );
          if (!payload) return null;
          const version = payload[0];
          if (version !== 0 && version !== 1) return null;
          if (payload.length < (version === 1 ? 32 : 20)) return null;
          const timeScale = readUint32(payload, version === 1 ? 20 : 12);
          const duration =
            version === 1
              ? readUint64(payload, 24)
              : readUint32(payload, 16);
          if (!timeScale || duration === null || duration <= 0) return null;
          return Math.round((duration / timeScale) * 1000);
        }
        childOffset += childSize;
      }
      return null;
    }
    atomOffset += atomSize;
  }
  return null;
}

async function completeProductMediaUpload(
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  sessionId: string,
  request: Request,
  json: JsonResponse,
): Promise<Response> {
  if (!env.ASSETS_BUCKET) {
    return response(json, { error: 'Armazenamento de mídia indisponível.' }, 503);
  }
  const upload = await findProductMediaUpload(env, store.id, productId, sessionId);
  if (!upload) return response(json, { error: 'Envio de mídia não encontrado.' }, 404);
  if (Date.parse(upload.expiresAt) <= Date.now()) {
    return response(json, { error: 'O envio expirou. Selecione a mídia novamente.' }, 410);
  }

  const partsResult = await env.DB.prepare(
    `SELECT "partNumber","etag","sizeBytes"
     FROM "StoreProductMediaUploadPart"
     WHERE "uploadSessionId"=? ORDER BY "partNumber" ASC`,
  )
    .bind(sessionId)
    .all<{ partNumber: number; etag: string; sizeBytes: number }>();
  const parts = partsResult.results ?? [];
  const expectedCount = Math.ceil(upload.expectedSizeBytes / PRODUCT_MEDIA_PART_SIZE);
  const completeParts: R2UploadedPart[] = [];
  if (parts.length !== expectedCount) {
    return response(json, { error: 'Ainda faltam trechos da mídia.' }, 409);
  }
  for (let index = 0; index < parts.length; index += 1) {
    const part = parts[index]!;
    const expectedSize =
      index === parts.length - 1
        ? upload.expectedSizeBytes - PRODUCT_MEDIA_PART_SIZE * index
        : PRODUCT_MEDIA_PART_SIZE;
    if (part.partNumber !== index + 1 || part.sizeBytes !== expectedSize) {
      return response(json, { error: 'A sequência de trechos está inválida.' }, 409);
    }
    completeParts.push({ partNumber: part.partNumber, etag: part.etag });
  }

  const multipart = env.ASSETS_BUCKET.resumeMultipartUpload(
    upload.objectKey,
    upload.uploadId,
  );
  const object = await multipart.complete(completeParts);
  if (
    object.size !== upload.expectedSizeBytes ||
    object.httpMetadata?.contentType !== upload.contentType
  ) {
    await env.ASSETS_BUCKET.delete(upload.objectKey);
    await env.DB.prepare(
      `UPDATE "StoreProductMediaUpload" SET "status"='CANCELLED' WHERE "id"=?`,
    )
      .bind(sessionId)
      .run();
    return response(json, { error: 'O arquivo recebido não corresponde ao tamanho ou tipo informado.' }, 400);
  }

  const prefixObject = await env.ASSETS_BUCKET.get(upload.objectKey, {
    range: { offset: 0, length: 16 },
  });
  const prefix = prefixObject
    ? new Uint8Array(await prefixObject.arrayBuffer())
    : new Uint8Array();
  const mediaType = upload.mediaType;
  if (!hasExpectedMediaSignature(prefix, mediaType, upload.contentType)) {
    await env.ASSETS_BUCKET.delete(upload.objectKey);
    await env.DB.prepare(
      `UPDATE "StoreProductMediaUpload" SET "status"='CANCELLED' WHERE "id"=?`,
    )
      .bind(sessionId)
      .run();
    return response(json, { error: 'O conteúdo do arquivo não corresponde ao formato selecionado.' }, 415);
  }
  const durationMs =
    mediaType === 'VIDEO'
      ? await readMp4DurationMs(
          env.ASSETS_BUCKET,
          upload.objectKey,
          upload.expectedSizeBytes,
        )
      : null;
  if (
    mediaType === 'VIDEO' &&
    (durationMs === null || durationMs > PRODUCT_VIDEO_MAX_DURATION_MS)
  ) {
    await env.ASSETS_BUCKET.delete(upload.objectKey);
    await env.DB.prepare(
      `UPDATE "StoreProductMediaUpload" SET "status"='CANCELLED' WHERE "id"=?`,
    )
      .bind(sessionId)
      .run();
    return response(json, { error: 'O vídeo precisa ter até 2 minutos.' }, 422);
  }

  const mediaId = crypto.randomUUID();
  const now = new Date().toISOString();
  const url = `${new URL(request.url).origin}/api/v1/store-media/${mediaId}`;
  const stored = await env.DB.prepare(
    `INSERT INTO "StoreProductMedia"
       ("id","storeId","productId","mediaType","url","contentType",
        "sizeBytes","durationMs","position","objectKey","createdAt","updatedAt")
     SELECT ?,?,?,?, ?,?,?,?,
       (SELECT COUNT(*) FROM "StoreProductMedia" WHERE "productId"=?),?,?,?
     WHERE
       (SELECT COUNT(*) FROM "StoreProductMedia" WHERE "productId"=?) +
       (SELECT COUNT(*) FROM "StoreProductMediaUpload"
        WHERE "productId"=? AND "status"='OPEN' AND "expiresAt">?) <= ?`,
  )
    .bind(
      mediaId,
      store.id,
      productId,
      mediaType,
      url,
      upload.contentType,
      upload.expectedSizeBytes,
      durationMs,
      productId,
      upload.objectKey,
      now,
      now,
      productId,
      productId,
      now,
      PRODUCT_MEDIA_MAX_ITEMS,
    )
    .run();
  if (!stored.meta.changes) {
    await env.ASSETS_BUCKET.delete(upload.objectKey);
    await env.DB.prepare(
      `UPDATE "StoreProductMediaUpload" SET "status"='CANCELLED' WHERE "id"=?`,
    )
      .bind(sessionId)
      .run();
    return response(json, { error: 'Um produto pode ter no máximo 10 mídias.' }, 409);
  }

  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "StoreProduct" SET "imageUrl"=COALESCE(
         "imageUrl",
         (SELECT "url" FROM "StoreProductMedia"
          WHERE "productId"=? AND "mediaType"='IMAGE'
          ORDER BY "position" ASC LIMIT 1)
       ),"updatedAt"=? WHERE "id"=? AND "storeId"=?`,
    ).bind(productId, now, productId, store.id),
    env.DB.prepare(
      `UPDATE "StoreProductMediaUpload" SET "status"='COMPLETED' WHERE "id"=?`,
    ).bind(sessionId),
    env.DB.prepare(
      `DELETE FROM "StoreProductMediaUploadPart" WHERE "uploadSessionId"=?`,
    ).bind(sessionId),
  ]);
  return response(
    json,
    {
      id: mediaId,
      mediaType,
      url,
      contentType: upload.contentType,
      sizeBytes: upload.expectedSizeBytes,
      durationMs,
      position: 0,
    },
    201,
  );
}

async function cancelProductMediaUpload(
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  sessionId: string,
  json: JsonResponse,
): Promise<Response> {
  if (!env.ASSETS_BUCKET) {
    return response(json, { error: 'Armazenamento de mídia indisponível.' }, 503);
  }
  const upload = await env.DB.prepare(
    `SELECT "id","objectKey","uploadId","status"
     FROM "StoreProductMediaUpload"
     WHERE "id"=? AND "storeId"=? AND "productId"=? LIMIT 1`,
  )
    .bind(sessionId, store.id, productId)
    .first<{
      id: string;
      objectKey: string;
      uploadId: string;
      status: 'OPEN' | 'COMPLETED' | 'CANCELLED';
    }>();
  if (!upload) return response(json, { error: 'Envio de mídia não encontrado.' }, 404);
  if (upload.status !== 'OPEN') {
    return response(json, { sessionId, cancelled: false });
  }
  await env.ASSETS_BUCKET
    .resumeMultipartUpload(upload.objectKey, upload.uploadId)
    .abort();
  await env.DB.prepare(
    `UPDATE "StoreProductMediaUpload" SET "status"='CANCELLED' WHERE "id"=?`,
  )
    .bind(sessionId)
    .run();
  return response(json, { sessionId, cancelled: true });
}

async function reorderProductMedia(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  json: JsonResponse,
): Promise<Response> {
  const product = await env.DB.prepare(
    `SELECT "id" FROM "StoreProduct" WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(productId, store.id)
    .first<{ id: string }>();
  if (!product) return response(json, { error: 'Produto não encontrado.' }, 404);

  const input = await readJson(request);
  const mediaIds = input?.mediaIds;
  if (
    !Array.isArray(mediaIds) ||
    mediaIds.length > PRODUCT_MEDIA_MAX_ITEMS ||
    mediaIds.some((id) => typeof id !== 'string') ||
    new Set(mediaIds).size !== mediaIds.length
  ) {
    return response(json, { error: 'A ordem das mídias é inválida.' }, 400);
  }

  const currentResult = await env.DB.prepare(
    `SELECT "id","url","objectKey","mediaType"
     FROM "StoreProductMedia"
     WHERE "storeId"=? AND "productId"=?`,
  )
    .bind(store.id, productId)
    .all<{
      id: string;
      url: string;
      objectKey: string | null;
      mediaType: 'IMAGE' | 'VIDEO';
    }>();
  const current = currentResult.results ?? [];
  const currentById = new Map(current.map((item) => [item.id, item]));
  if (mediaIds.some((id) => !currentById.has(id as string))) {
    return response(json, { error: 'Uma mídia não pertence a este produto.' }, 422);
  }

  const now = new Date().toISOString();
  const statements = mediaIds.map((id, position) =>
    env.DB.prepare(
      `UPDATE "StoreProductMedia" SET "position"=?,"updatedAt"=?
       WHERE "id"=? AND "productId"=? AND "storeId"=?`,
    ).bind(position, now, id, productId, store.id),
  );
  const removed = current.filter((item) => !mediaIds.includes(item.id));
  if (removed.length > 0) {
    const placeholders = removed.map(() => '?').join(',');
    statements.push(
      env.DB.prepare(
        `DELETE FROM "StoreProductMedia"
         WHERE "productId"=? AND "storeId"=? AND "id" IN (${placeholders})`,
      ).bind(productId, store.id, ...removed.map((item) => item.id)),
    );
  }
  statements.push(
    env.DB.prepare(
      `UPDATE "StoreProduct" SET "imageUrl"=(
         SELECT "url" FROM "StoreProductMedia"
         WHERE "productId"=? AND "mediaType"='IMAGE'
         ORDER BY "position" ASC LIMIT 1
       ),"updatedAt"=? WHERE "id"=? AND "storeId"=?`,
    ).bind(productId, now, productId, store.id),
  );
  await env.DB.batch(statements);
  if (env.ASSETS_BUCKET) {
    const objectKeys = removed
      .map((item) => item.objectKey)
      .filter((key): key is string => key !== null);
    if (objectKeys.length > 0) await env.ASSETS_BUCKET.delete(objectKeys);
  }
  return response(json, { productId, mediaIds });
}

async function deactivateCategory(
  env: StoreManagementEnvironment,
  storeId: string,
  categoryId: string,
  json: JsonResponse,
): Promise<Response> {
  if (await getStoreNetworkRole(env, storeId) === 'BRANCH') {
    return response(json, {
      error: 'Gerencie as categorias compartilhadas pela loja matriz.',
    }, 409);
  }
  const now = new Date().toISOString();
  const results = await env.DB.batch([
    env.DB.prepare(
      `UPDATE "StoreCategory" SET "active"=0,"updatedAt"=?
       WHERE "id"=? AND "storeId"=? AND "active"=1`,
    ).bind(now, categoryId, storeId),
    env.DB.prepare(
      `UPDATE "StoreProduct" SET "categoryId"=NULL,"updatedAt"=?
       WHERE "categoryId"=? AND "storeId"=?`,
    ).bind(now, categoryId, storeId),
  ]);
  if (!results[0]?.meta.changes) {
    return response(json, { error: 'Categoria não encontrada ou já inativa.' }, 404);
  }
  await syncSharedCategory(env, storeId, categoryId, true);
  return response(json, { id: categoryId, active: false });
}

async function createProduct(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  json: JsonResponse,
): Promise<Response> {
  if (await getStoreNetworkRole(env, store.id) === 'BRANCH') {
    return response(json, {
      error: 'Cadastre novos itens do cardápio pela loja matriz.',
    }, 409);
  }
  const input = await readJson(request);
  if (!input) return response(json, { error: 'Dados inválidos.' }, 400);
  const product = parseProductInput(input);
  const variants = parseVariants(input.variants);
  if (!product || !variants) {
    return response(json, { error: 'Confira os dados do produto e das variantes.' }, 400);
  }
  if (!(await validateCategory(env, store.id, product.categoryId))) {
    return response(json, { error: 'A categoria não pertence a esta loja.' }, 422);
  }
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const variantIds = variants.map(() => crypto.randomUUID());
  const statements = [
    env.DB.prepare(
      `INSERT INTO "StoreProduct"
        ("id","storeId","categoryId","name","description","priceCents",
         "imageUrl","featured","active","createdAt","updatedAt",
         "trackInventory","stockQuantity","compareAtPriceCents")
       VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
    ).bind(
      id,
      store.id,
      product.categoryId,
      product.name,
      product.description,
      product.priceCents,
      product.imageUrl,
      product.featured ? 1 : 0,
      product.active ? 1 : 0,
      now,
      now,
      variants.length > 0 || product.trackInventory ? 1 : 0,
      product.stockQuantity,
      product.compareAtPriceCents,
    ),
    ...variants.map((variant, index) =>
      env.DB.prepare(
        `INSERT INTO "StoreProductVariant"
          ("id","storeId","productId","name","sku","priceCents",
           "stockQuantity","active","createdAt","updatedAt")
         VALUES (?,?,?,?,?,?,?,1,?,?)`,
      ).bind(
        variantIds[index],
        store.id,
        id,
        variant.name,
        variant.sku,
        variant.priceCents,
        variant.stockQuantity,
        now,
        now,
      ),
    ),
    ...await sharedProductCreationStatements(
      env,
      store.id,
      id,
      product,
      variants,
      variantIds,
      now,
    ),
  ];
  await env.DB.batch(statements);
  return response(json, {
    id,
    ...product,
    trackInventory: variants.length > 0 || product.trackInventory,
    variants: variants.map((variant) => ({ ...variant, active: true })),
  }, 201);
}

async function updateProduct(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  json: JsonResponse,
): Promise<Response> {
  const existing = await env.DB.prepare(
    `SELECT "id","categoryId","name","description","priceCents","imageUrl",
            "featured","active","trackInventory","stockQuantity","compareAtPriceCents"
     FROM "StoreProduct"
     WHERE "id"=? AND "storeId"=? AND "archivedAt" IS NULL LIMIT 1`,
  )
    .bind(productId, store.id)
    .first<Record<string, unknown>>();
  if (!existing) return response(json, { error: 'Produto não encontrado.' }, 404);
  const input = await readJson(request);
  if (!input) return response(json, { error: 'Dados inválidos.' }, 400);
  const product = parseProductInput(input, {
    ...existing,
    featured: Number(existing.featured) === 1,
    active: Number(existing.active) === 1,
    trackInventory: Number(existing.trackInventory) === 1,
  });
  if (!product) return response(json, { error: 'Confira os dados do produto.' }, 400);
  if (
    await getStoreNetworkRole(env, store.id) === 'BRANCH' &&
    (
      product.categoryId !== existing.categoryId ||
      product.name !== existing.name ||
      product.description !== existing.description ||
      product.imageUrl !== existing.imageUrl ||
      Number(product.featured) !== Number(existing.featured)
    )
  ) {
    return response(json, {
      error: 'Edite o conteúdo compartilhado do cardápio pela loja matriz.',
    }, 409);
  }
  if (!(await validateCategory(env, store.id, product.categoryId))) {
    return response(json, { error: 'A categoria não pertence a esta loja.' }, 422);
  }
  const now = new Date().toISOString();
  const peers = await getSharedProductPeers(
    env,
    store.id,
    productId,
    product.categoryId,
  );
  const updateStatement = env.DB.prepare(
    `UPDATE "StoreProduct" SET "categoryId"=?,"name"=?,"description"=?,
       "priceCents"=?,"imageUrl"=?,"featured"=?,"active"=?,"updatedAt"=?,
       "trackInventory"=?,"stockQuantity"=?,"compareAtPriceCents"=?
     WHERE "id"=? AND "storeId"=? AND "archivedAt" IS NULL`,
  )
    .bind(
      product.categoryId,
      product.name,
      product.description,
      product.priceCents,
      product.imageUrl,
      product.featured ? 1 : 0,
      product.active ? 1 : 0,
      now,
      product.trackInventory ? 1 : 0,
      product.stockQuantity,
      product.compareAtPriceCents,
      productId,
      store.id,
    );
  const statements = [updateStatement];
  for (const peer of peers) {
    statements.push(
      env.DB.prepare(
        `UPDATE "StoreProduct" SET "categoryId"=?,"name"=?,
           "description"=?,"imageUrl"=?,"featured"=?,"updatedAt"=?
         WHERE "id"=? AND "storeId"=? AND "archivedAt" IS NULL`,
      ).bind(
        peer.categoryId,
        product.name,
        product.description,
        product.imageUrl,
        product.featured ? 1 : 0,
        now,
        peer.productId,
        peer.storeId,
      ),
      product.imageUrl
        ? env.DB.prepare(
          `UPDATE "StoreProductMedia" SET "url"=?,"objectKey"=NULL,
             "updatedAt"=?
           WHERE "productId"=? AND "mediaType"='IMAGE' AND "position"=0`,
        ).bind(product.imageUrl, now, peer.productId)
        : env.DB.prepare(
          `DELETE FROM "StoreProductMedia"
           WHERE "productId"=? AND "mediaType"='IMAGE' AND "position"=0`,
        ).bind(peer.productId),
    );
  }
  const results = peers.length > 0
    ? await env.DB.batch(statements)
    : [await updateStatement.run()];
  if (Number(results[0]?.meta.changes ?? 0) === 0) {
    return response(json, { error: 'Produto não encontrado.' }, 404);
  }
  return response(json, { id: productId, ...product });
}

async function removeProduct(
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  json: JsonResponse,
): Promise<Response> {
  const now = new Date().toISOString();
  const product = await env.DB.prepare(
    `SELECT "categoryId" FROM "StoreProduct"
     WHERE "id"=? AND "storeId"=? AND "archivedAt" IS NULL LIMIT 1`,
  )
    .bind(productId, store.id)
    .first<{ categoryId: string | null }>();
  if (!product) return response(json, { error: 'Produto não encontrado.' }, 404);
  const peers = await getSharedProductPeers(
    env,
    store.id,
    productId,
    product.categoryId,
  );
  const archiveStatement = env.DB.prepare(
    `UPDATE "StoreProduct" SET "active"=0,"archivedAt"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "archivedAt" IS NULL`,
  ).bind(now, now, productId, store.id);
  const statements = [
    archiveStatement,
    env.DB.prepare(
    `UPDATE "StoreProductVariant" SET "active"=0,"updatedAt"=?
     WHERE "productId"=? AND "storeId"=? AND "active"=1`,
    ).bind(now, productId, store.id),
  ];
  for (const peer of peers) {
    statements.push(
      env.DB.prepare(
        `UPDATE "StoreProduct" SET "active"=0,"archivedAt"=?,"updatedAt"=?
         WHERE "id"=? AND "storeId"=? AND "archivedAt" IS NULL`,
      ).bind(now, now, peer.productId, peer.storeId),
      env.DB.prepare(
        `UPDATE "StoreProductVariant" SET "active"=0,"updatedAt"=?
         WHERE "productId"=? AND "storeId"=? AND "active"=1`,
      ).bind(now, peer.productId, peer.storeId),
    );
  }
  if (peers.length > 0) {
    const results = await env.DB.batch(statements);
    if (Number(results[0]?.meta.changes ?? 0) === 0) {
      return response(json, { error: 'Produto não encontrado.' }, 404);
    }
  } else {
    const result = await archiveStatement.run();
    if (Number(result.meta.changes ?? 0) === 0) {
      return response(json, { error: 'Produto não encontrado.' }, 404);
    }
    await statements[1]!.run();
  }
  return response(json, { deleted: true });
}

async function listProducts(
  env: StoreManagementEnvironment,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `SELECT "id","categoryId","name","description","priceCents","imageUrl",
            "featured","active","trackInventory","stockQuantity","compareAtPriceCents"
     FROM "StoreProduct"
     WHERE "storeId"=? AND "archivedAt" IS NULL
     ORDER BY "name" ASC LIMIT 500`,
  )
    .bind(storeId)
    .all<Record<string, unknown>>();
  const products = result.results ?? [];
  if (products.length === 0) return response(json, []);
  const ids = products.map((product) => String(product.id));
  const placeholders = ids.map(() => '?').join(',');
  const variants = await env.DB.prepare(
    `SELECT "id","productId","name","sku","priceCents","stockQuantity","active"
     FROM "StoreProductVariant"
     WHERE "storeId"=? AND "productId" IN (${placeholders})
     ORDER BY "name" ASC`,
  )
    .bind(storeId, ...ids)
    .all<Record<string, unknown>>();
  const variantsByProduct = new Map<string, Record<string, unknown>[]>();
  for (const variant of variants.results ?? []) {
    const productId = String(variant.productId);
    const rows = variantsByProduct.get(productId) ?? [];
    rows.push({
      ...variant,
      active: Number(variant.active) === 1,
    });
    variantsByProduct.set(productId, rows);
  }
  const mediaResult = await env.DB.prepare(
    `SELECT "id","productId","mediaType","url","contentType",
            "sizeBytes","durationMs","position"
     FROM "StoreProductMedia"
     WHERE "storeId"=? AND "productId" IN (${placeholders})
     ORDER BY "productId","position" ASC,"createdAt" ASC`,
  )
    .bind(storeId, ...ids)
    .all<Record<string, unknown>>();
  const mediaByProduct = new Map<string, Record<string, unknown>[]>();
  for (const media of mediaResult.results ?? []) {
    const productId = String(media.productId);
    const rows = mediaByProduct.get(productId) ?? [];
    rows.push({
      id: media.id,
      mediaType: media.mediaType,
      url: media.url,
      contentType: media.contentType,
      sizeBytes: media.sizeBytes,
      durationMs: media.durationMs,
      position: media.position,
    });
    mediaByProduct.set(productId, rows);
  }
  return response(json, products.map((product) => ({
    ...product,
    featured: Number(product.featured) === 1,
    active: Number(product.active) === 1,
    trackInventory: Number(product.trackInventory) === 1,
    variants: variantsByProduct.get(String(product.id)) ?? [],
    media: mediaByProduct.get(String(product.id)) ?? [],
  })));
}

async function createVariant(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  json: JsonResponse,
): Promise<Response> {
  if (await getStoreNetworkRole(env, store.id) === 'BRANCH') {
    return response(json, {
      error: 'Cadastre novas opções do cardápio pela loja matriz.',
    }, 409);
  }
  const product = await env.DB.prepare(
    `SELECT "id" FROM "StoreProduct"
     WHERE "id"=? AND "storeId"=? AND "active"=1 LIMIT 1`,
  )
    .bind(productId, store.id)
    .first<{ id: string }>();
  if (!product) return response(json, { error: 'Produto não encontrado.' }, 404);
  const input = await readJson(request);
  const variants = parseVariants(input ? [input] : null);
  if (!variants || variants.length !== 1) {
    return response(json, { error: 'Confira os dados da variante.' }, 400);
  }
  const variant = variants[0]!;
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const statements = [
    env.DB.prepare(
      `INSERT INTO "StoreProductVariant"
        ("id","storeId","productId","name","sku","priceCents",
         "stockQuantity","active","createdAt","updatedAt")
       VALUES (?,?,?,?,?,?,?,1,?,?)`,
    ).bind(
      id, store.id, productId, variant.name, variant.sku,
      variant.priceCents, variant.stockQuantity, now, now,
    ),
    env.DB.prepare(
      `UPDATE "StoreProduct" SET "trackInventory"=1,"updatedAt"=?
       WHERE "id"=? AND "storeId"=?`,
    ).bind(now, productId, store.id),
  ];
  const sharedProduct = await env.DB.prepare(
    `SELECT "networkId","productKey" FROM "StoreNetworkProduct"
     WHERE "storeId"=? AND "productId"=? LIMIT 1`,
  )
    .bind(store.id, productId)
    .first<{ networkId: string; productKey: string }>();
  if (sharedProduct) {
    const peers = await env.DB.prepare(
      `SELECT "storeId","productId" FROM "StoreNetworkProduct"
       WHERE "networkId"=? AND "productKey"=? AND "storeId"<>?`,
    )
      .bind(sharedProduct.networkId, sharedProduct.productKey, store.id)
      .all<{ storeId: string; productId: string }>();
    statements.push(
      env.DB.prepare(
        `INSERT INTO "StoreNetworkVariant"
           ("networkId","productKey","variantKey","storeId","variantId")
         VALUES (?,?,?,?,?)`,
      ).bind(sharedProduct.networkId, sharedProduct.productKey, id, store.id, id),
      ...(peers.results ?? []).flatMap((peer) => {
        const peerVariantId = crypto.randomUUID();
        return [
          env.DB.prepare(
            `INSERT INTO "StoreProductVariant"
               ("id","storeId","productId","name","sku","priceCents",
                "stockQuantity","active","createdAt","updatedAt")
             VALUES (?,?,?,?,?,?,?,1,?,?)`,
          ).bind(
            peerVariantId,
            peer.storeId,
            peer.productId,
            variant.name,
            variant.sku,
            variant.priceCents,
            variant.stockQuantity,
            now,
            now,
          ),
          env.DB.prepare(
            `UPDATE "StoreProduct" SET "trackInventory"=1,"updatedAt"=?
             WHERE "id"=? AND "storeId"=?`,
          ).bind(now, peer.productId, peer.storeId),
          env.DB.prepare(
            `INSERT INTO "StoreNetworkVariant"
               ("networkId","productKey","variantKey","storeId","variantId")
             VALUES (?,?,?,?,?)`,
          ).bind(
            sharedProduct.networkId,
            sharedProduct.productKey,
            id,
            peer.storeId,
            peerVariantId,
          ),
        ];
      }),
    );
  }
  await env.DB.batch(statements);
  return response(json, { id, ...variant, active: true }, 201);
}

async function updateVariant(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  variantId: string,
  json: JsonResponse,
): Promise<Response> {
  const existing = await env.DB.prepare(
    `SELECT "id","name","sku","priceCents","stockQuantity"
     FROM "StoreProductVariant"
     WHERE "id"=? AND "productId"=? AND "storeId"=? AND "active"=1 LIMIT 1`,
  )
    .bind(variantId, productId, store.id)
    .first<Record<string, unknown>>();
  if (!existing) return response(json, { error: 'Variante não encontrada.' }, 404);
  const input = await readJson(request);
  const parsed = parseVariants(input ? [{
    name: input.name ?? existing.name,
    sku: input.sku === undefined ? existing.sku : input.sku,
    priceCents: input.priceCents === undefined
      ? existing.priceCents
      : input.priceCents,
    stockQuantity: input.stockQuantity ?? existing.stockQuantity,
  }] : null);
  if (!parsed || parsed.length !== 1) {
    return response(json, { error: 'Confira os dados da variante.' }, 400);
  }
  const variant = parsed[0]!;
  const networkRole = await getStoreNetworkRole(env, store.id);
  if (
    networkRole === 'BRANCH' &&
    (variant.name !== existing.name || variant.sku !== existing.sku)
  ) {
    return response(json, {
      error: 'Edite o nome e o código das opções pela loja matriz.',
    }, 409);
  }
  const updateStatement = env.DB.prepare(
    `UPDATE "StoreProductVariant" SET "name"=?,"sku"=?,"priceCents"=?,
       "stockQuantity"=?,"updatedAt"=?
     WHERE "id"=? AND "productId"=? AND "storeId"=? AND "active"=1`,
  ).bind(
    variant.name, variant.sku, variant.priceCents, variant.stockQuantity,
    new Date().toISOString(), variantId, productId, store.id,
  );
  const sharedVariant = networkRole === 'MATRIX'
    ? await env.DB.prepare(
      `SELECT "networkId","productKey","variantKey"
       FROM "StoreNetworkVariant"
       WHERE "storeId"=? AND "variantId"=? LIMIT 1`,
    )
      .bind(store.id, variantId)
      .first<{
        networkId: string;
        productKey: string;
        variantKey: string;
      }>()
    : null;
  const peers = sharedVariant
    ? await env.DB.prepare(
      `SELECT "storeId","variantId" FROM "StoreNetworkVariant"
       WHERE "networkId"=? AND "productKey"=? AND "variantKey"=?
         AND "storeId"<>?`,
    )
      .bind(
        sharedVariant.networkId,
        sharedVariant.productKey,
        sharedVariant.variantKey,
        store.id,
      )
      .all<{ storeId: string; variantId: string }>()
    : { results: [] };
  const statements = [
    updateStatement,
    ...(peers.results ?? []).map((peer) =>
      env.DB.prepare(
        `UPDATE "StoreProductVariant" SET "name"=?,"sku"=?,"updatedAt"=?
         WHERE "id"=? AND "storeId"=? AND "active"=1`,
      ).bind(
        variant.name,
        variant.sku,
        new Date().toISOString(),
        peer.variantId,
        peer.storeId,
      ),
    ),
  ];
  if (statements.length > 1) await env.DB.batch(statements);
  else await updateStatement.run();
  return response(json, { id: variantId, ...variant, active: true });
}

async function removeVariant(
  env: StoreManagementEnvironment,
  store: ManagedStore,
  productId: string,
  variantId: string,
  json: JsonResponse,
): Promise<Response> {
  const networkRole = await getStoreNetworkRole(env, store.id);
  const sharedVariant = networkRole === 'MATRIX'
    ? await env.DB.prepare(
      `SELECT "networkId","productKey","variantKey"
       FROM "StoreNetworkVariant"
       WHERE "storeId"=? AND "variantId"=? LIMIT 1`,
    )
      .bind(store.id, variantId)
      .first<{
        networkId: string;
        productKey: string;
        variantKey: string;
      }>()
    : null;
  const peers = sharedVariant
    ? await env.DB.prepare(
      `SELECT "storeId","variantId" FROM "StoreNetworkVariant"
       WHERE "networkId"=? AND "productKey"=? AND "variantKey"=?
         AND "storeId"<>?`,
    )
      .bind(
        sharedVariant.networkId,
        sharedVariant.productKey,
        sharedVariant.variantKey,
        store.id,
      )
      .all<{ storeId: string; variantId: string }>()
    : { results: [] };
  const updateStatement = env.DB.prepare(
    `UPDATE "StoreProductVariant" SET "active"=0,"updatedAt"=?
     WHERE "id"=? AND "productId"=? AND "storeId"=? AND "active"=1`,
  ).bind(new Date().toISOString(), variantId, productId, store.id);
  const statements = [
    updateStatement,
    ...(peers.results ?? []).map((peer) =>
      env.DB.prepare(
        `UPDATE "StoreProductVariant" SET "active"=0,"updatedAt"=?
         WHERE "id"=? AND "storeId"=? AND "active"=1`,
      ).bind(new Date().toISOString(), peer.variantId, peer.storeId),
    ),
  ];
  const results = statements.length > 1
    ? await env.DB.batch(statements)
    : [await updateStatement.run()];
  if (Number(results[0]?.meta.changes ?? 0) === 0) {
    return response(json, { error: 'Variante não encontrada.' }, 404);
  }
  return response(json, { deleted: true });
}

async function listOrders(
  request: Request,
  env: StoreManagementEnvironment,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const url = new URL(request.url);
  const status = url.searchParams.get('status')?.trim() ?? '';
  if (
    url.searchParams.getAll('status').length > 1 ||
    (status && !/^(PENDING|ACCEPTED|PREPARING|READY_FOR_PICKUP|OUT_FOR_DELIVERY|COMPLETED|CANCELLED|CANCELLATION_PENDING)$/.test(status))
  ) {
    return response(json, { error: 'Filtro de pedidos inválido.' }, 400);
  }
  const rows = await env.DB.prepare(
    `SELECT o."id",o."userId",o."status",o."totalCents",o."deliveryMethod",
            o."deliveryAddress",o."notes",o."paymentMethod",o."paymentStatus",
            o."orderChannel",t."label" AS "tableLabel",
            o."cancellationRequestedFromStatus" IS NOT NULL
              AS "cancellationApprovalRequired",
            o."courierFeeCents",
            (SELECT a."settlementStatus" FROM "StoreDeliveryAssignment" a
             WHERE a."orderId"=o."id" AND a."status"='DELIVERED'
             ORDER BY a."updatedAt" DESC LIMIT 1) AS "courierSettlementStatus",
            (SELECT a."settlementMethod" FROM "StoreDeliveryAssignment" a
             WHERE a."orderId"=o."id" AND a."status"='DELIVERED'
             ORDER BY a."updatedAt" DESC LIMIT 1) AS "courierSettlementMethod",
            o."createdAt",u."name" AS "customerName",
            u."phone" AS "customerPhone"
     FROM "StoreOrder" o
     JOIN "User" u ON u."id"=o."userId"
     LEFT JOIN "StoreDiningTable" t ON t."id"=o."diningTableId"
     WHERE o."storeId"=? ${status ? 'AND o."status"=?' : ''}
     ORDER BY o."createdAt" DESC LIMIT 100`,
  );
  const orders = status
    ? await rows.bind(storeId, status).all<Record<string, unknown>>()
    : await rows.bind(storeId).all<Record<string, unknown>>();
  const results = orders.results ?? [];
  if (results.length === 0) return response(json, []);
  const ids = results.map((order) => String(order.id));
  const placeholders = ids.map(() => '?').join(',');
  const itemRows = await env.DB.prepare(
    `SELECT i."orderId",i."productId",i."productName",i."variantId",
            i."variantName",i."quantity",i."unitPriceCents",i."notes",
            p."name" AS "currentProductName"
     FROM "StoreOrderItem" i
     LEFT JOIN "StoreProduct" p ON p."id"=i."productId"
     WHERE i."orderId" IN (${placeholders})
     ORDER BY i."createdAt" ASC`,
  )
    .bind(...ids)
    .all<Record<string, unknown>>();
  const itemsByOrder = new Map<string, Record<string, unknown>[]>();
  for (const item of itemRows.results ?? []) {
    const orderId = String(item.orderId);
    const items = itemsByOrder.get(orderId) ?? [];
    items.push({
      productId: item.productId,
      productName: item.productName ?? item.currentProductName ?? 'Produto indisponível',
      variantId: item.variantId,
      variantName: item.variantName,
      quantity: item.quantity,
      unitPriceCents: item.unitPriceCents,
      notes: item.notes,
    });
    itemsByOrder.set(orderId, items);
  }
  return response(json, results.map((order) => ({
    ...order,
    cancellationApprovalRequired:
      Number(order.cancellationApprovalRequired) === 1,
    items: itemsByOrder.get(String(order.id)) ?? [],
  })));
}

const nextOrderStatuses: Record<string, string[]> = {
  PENDING: ['ACCEPTED', 'CANCELLED'],
  ACCEPTED: ['PREPARING', 'CANCELLED'],
  PREPARING: ['READY_FOR_PICKUP', 'OUT_FOR_DELIVERY', 'CANCELLED'],
  READY_FOR_PICKUP: ['COMPLETED', 'CANCELLED'],
  OUT_FOR_DELIVERY: ['COMPLETED'],
};

async function updateOrderStatus(
  request: Request,
  env: StoreManagementEnvironment,
  store: ManagedStore,
  orderId: string,
  json: JsonResponse,
  notifyUser?: StoreOrderNotificationHandler,
): Promise<Response> {
  const input = await readJson(request);
  const nextStatus = input?.status;
  if (typeof nextStatus !== 'string') {
    return response(json, { error: 'Informe o novo status do pedido.' }, 400);
  }
  const order = await env.DB.prepare(
    `SELECT "userId","status","paymentMethod","paymentStatus","deliveryMethod" FROM "StoreOrder"
     WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(orderId, store.id)
    .first<{
      userId: string;
      status: string;
      paymentMethod: string;
      paymentStatus: string;
      deliveryMethod: string;
    }>();
  if (!order) return response(json, { error: 'Pedido não encontrado.' }, 404);
  if (
    nextStatus === 'ACCEPTED' &&
    order.paymentMethod === 'PIX' &&
    order.paymentStatus !== 'PAID'
  ) {
    return response(json, { error: 'O pedido só pode ser aceito após a confirmação do Pix.' }, 409);
  }
  if (nextStatus === 'CANCELLED' && order.paymentStatus === 'PAID') {
    return response(json, { error: 'Reembolse o pagamento antes de cancelar o pedido.' }, 409);
  }
  if (
    order.deliveryMethod === 'DELIVERY' &&
    nextStatus === 'OUT_FOR_DELIVERY'
  ) {
    return response(json, { error: 'Pedidos com entrega própria devem ser retirados por um entregador vinculado.' }, 409);
  }
  if (
    order.deliveryMethod === 'DELIVERY' &&
    nextStatus === 'COMPLETED'
  ) {
    return response(json, { error: 'O entregador precisa confirmar a entrega com o PIN do cliente.' }, 409);
  }
  if (nextStatus === 'CANCELLED') {
    const pickedUp = await env.DB.prepare(
      `SELECT 1 AS "found" FROM "StoreDeliveryAssignment"
       WHERE "orderId"=? AND "status"='PICKED_UP' LIMIT 1`,
    )
      .bind(orderId)
      .first();
    if (pickedUp) {
      return response(json, { error: 'A loja deve resolver manualmente problemas após a retirada.' }, 409);
    }
  }
  if (!nextOrderStatuses[order.status]?.includes(nextStatus)) {
    return response(json, { error: 'Esta mudança de status não é permitida.' }, 409);
  }
  const result = await env.DB.prepare(
    `UPDATE "StoreOrder" SET "status"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "status"=?`,
  )
    .bind(nextStatus, new Date().toISOString(), orderId, store.id, order.status)
    .run();
  if (Number(result.meta.changes ?? 0) !== 1) {
    return response(json, { error: 'O pedido mudou. Atualize e tente novamente.' }, 409);
  }
  if (nextStatus === 'CANCELLED') {
    await env.DB.prepare(
      `UPDATE "StoreDeliveryAssignment" SET "status"='RELEASED',"updatedAt"=?
       WHERE "orderId"=? AND "status" IN ('OFFERED','ASSIGNED')`,
    )
      .bind(new Date().toISOString(), orderId)
      .run();
  }
  if (notifyUser) {
    try {
      const statusText: Record<string, string> = {
        ACCEPTED: 'A loja aceitou seu pedido.',
        PREPARING: 'A loja começou a preparar seu pedido.',
        READY_FOR_PICKUP: 'Seu pedido está pronto para retirada.',
        OUT_FOR_DELIVERY: 'Seu pedido saiu para entrega.',
        COMPLETED: 'Seu pedido foi concluído.',
        CANCELLED: 'A loja cancelou seu pedido.',
      };
      await notifyUser(order.userId, {
        type: 'STORE_ORDER_STATUS',
        title: `Pedido ${store.name}`,
        body: statusText[nextStatus] ?? 'O status do seu pedido foi atualizado.',
        serviceId: orderId,
        dedupeKey: `STORE_ORDER_STATUS:${orderId}:${nextStatus}`,
        metadata: { orderId, storeId: store.id, status: nextStatus },
        extraData: {
          type: 'STORE_ORDER_STATUS',
          orderId,
          storeId: store.id,
          status: nextStatus,
        },
      });
    } catch (error) {
      console.error('Não foi possível notificar o cliente sobre o pedido', {
        orderId,
        userId: order.userId,
        status: nextStatus,
        error,
      });
    }
  }
  return response(json, { id: orderId, status: nextStatus });
}

async function confirmOrderPayment(
  env: StoreManagementEnvironment,
  store: ManagedStore,
  orderId: string,
  json: JsonResponse,
  notifyUser?: StoreOrderNotificationHandler,
): Promise<Response> {
  const order = await env.DB.prepare(
    `SELECT "userId","status","paymentMethod","paymentStatus" FROM "StoreOrder"
     WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(orderId, store.id)
    .first<{
      userId: string;
      status: string;
      paymentMethod: string;
      paymentStatus: string;
    }>();
  if (!order) return response(json, { error: 'Pedido não encontrado.' }, 404);
  if (
    order.paymentMethod === 'CARD_ON_DELIVERY' ||
    !['CASH_ON_DELIVERY', 'CASH_AT_PICKUP', 'CARD_AT_PICKUP']
      .includes(order.paymentMethod) ||
    order.status !== 'COMPLETED' ||
    order.paymentStatus !== 'UNPAID'
  ) {
    return response(
      json,
      { error: 'Só é possível confirmar o pagamento no recebimento após concluir o pedido.' },
      409,
    );
  }
  const result = await env.DB.prepare(
    `UPDATE "StoreOrder" SET "paymentStatus"='PAID',"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "status"='COMPLETED'
       AND "paymentStatus"='UNPAID'
       AND "paymentMethod" IN (
         'CASH_ON_DELIVERY','CASH_AT_PICKUP','CARD_AT_PICKUP'
       )`,
  )
    .bind(new Date().toISOString(), orderId, store.id)
    .run();
  if (Number(result.meta.changes ?? 0) !== 1) {
    return response(json, { error: 'O pagamento mudou. Atualize e tente novamente.' }, 409);
  }
  if (notifyUser) {
    try {
      await notifyUser(order.userId, {
        type: 'STORE_ORDER_PAYMENT',
        title: `Pagamento confirmado • ${store.name}`,
        body: 'A loja confirmou o recebimento do pagamento.',
        serviceId: orderId,
        dedupeKey: `STORE_ORDER_PAYMENT:${orderId}:PAID`,
        metadata: { orderId, storeId: store.id, paymentStatus: 'PAID' },
        extraData: {
          type: 'STORE_ORDER_PAYMENT',
          orderId,
          storeId: store.id,
          paymentStatus: 'PAID',
        },
      });
    } catch (error) {
      console.error('Não foi possível notificar o cliente sobre o pagamento', {
        orderId,
        userId: order.userId,
        error,
      });
    }
  }
  return response(json, { id: orderId, paymentStatus: 'PAID' });
}

async function handleDeliveryDriverRoute(
  request: Request,
  env: StoreManagementEnvironment,
  path: string,
  user: StoreManagementUser,
  json: JsonResponse,
  notifyUser?: StoreOrderNotificationHandler,
): Promise<Response | null> {
  if (!path.startsWith('/delivery-driver/')) return null;
  if (user.role !== 'DELIVERY_DRIVER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  if (!env.JWT_SECRET) {
    return response(json, { error: 'Serviço de entregas indisponível.' }, 503);
  }
  const rest = path.slice('/delivery-driver/'.length);
  if (rest === 'profile' && ['GET', 'PATCH'].includes(request.method)) {
    await env.DB.prepare(
      `INSERT OR IGNORE INTO "StoreDeliveryCourier" ("userId","available","createdAt")
       SELECT "id",0,? FROM "User" WHERE "id"=? AND "role"='DELIVERY_DRIVER'`,
    )
      .bind(new Date().toISOString(), user.id)
      .run();
  }
  if (rest === 'earnings' && request.method === 'GET') {
    const url = new URL(request.url);
    const dayStartValue = url.searchParams.get('dayStart');
    const dayEndValue = url.searchParams.get('dayEnd');
    const dayStart = dayStartValue ? new Date(dayStartValue) : null;
    const dayEnd = dayEndValue ? new Date(dayEndValue) : null;
    if (
      dayStart === null ||
      dayEnd === null ||
      !Number.isFinite(dayStart.getTime()) ||
      !Number.isFinite(dayEnd.getTime()) ||
      dayEnd <= dayStart ||
      dayEnd.getTime() - dayStart.getTime() > 27 * 60 * 60 * 1000
    ) {
      return response(json, { error: 'Informe um período diário válido.' }, 400);
    }
    const earnings = await env.DB.prepare(
      `SELECT COALESCE(SUM(o."courierFeeCents"),0) AS "confirmedCents",
              COUNT(*) AS "confirmedDeliveries"
       FROM "StoreDeliveryAssignment" a
       JOIN "StoreOrder" o ON o."id"=a."orderId"
       WHERE a."courierId"=? AND a."status"='DELIVERED'
         AND a."settlementStatus"='PAID' AND a."updatedAt">=? AND a."updatedAt"<?`,
    )
      .bind(user.id, dayStart.toISOString(), dayEnd.toISOString())
      .first();
    return response(json, {
      confirmedCents: Number(earnings?.confirmedCents ?? 0),
      confirmedDeliveries: Number(earnings?.confirmedDeliveries ?? 0),
    });
  }
  if (rest === 'profile' && request.method === 'GET') {
    const profile = await env.DB.prepare(
      `SELECT u."name",u."email",u."phone",c."available",
              c."vehicleType",c."vehicleBrand",c."vehicleModel",c."vehicleColor",
              c."vehicleYear",c."vehiclePlate",c."vehicleVerificationStatus",
              c."vehicleVerificationRejectionReason",c."vehicleVerificationReviewedAt",
              v."status" AS "identityVerificationStatus",
              v."rejectionReason" AS "identityVerificationRejectionReason",
              v."reviewedAt" AS "identityVerificationReviewedAt"
       FROM "User" u
       JOIN "StoreDeliveryCourier" c ON c."userId"=u."id"
       LEFT JOIN "VerificationCase" v ON v."userId"=u."id"
       WHERE u."id"=? LIMIT 1`,
    )
      .bind(user.id)
      .first();
    if (!profile) return response(json, { error: 'Perfil de entregador não encontrado.' }, 404);
    return response(json, profile);
  }
  if (rest === 'profile' && request.method === 'PATCH') {
    const vehicle = courierVehicleInput(await readJson(request));
    if (!vehicle) {
      return response(
        json,
        { error: 'Informe o tipo, marca, modelo, cor e ano do veículo; moto e carro também precisam da placa.' },
        400,
      );
    }
    const activeDelivery = await env.DB.prepare(
      `SELECT 1 AS "active" FROM "StoreDeliveryAssignment"
       WHERE "courierId"=? AND "status" IN ('ASSIGNED','PICKED_UP') LIMIT 1`,
    )
      .bind(user.id)
      .first();
    if (activeDelivery) {
      return response(json, { error: 'Conclua ou libere a entrega ativa antes de alterar o veículo.' }, 409);
    }
    const now = new Date().toISOString();
    const results = await env.DB.batch([
      env.DB.prepare(
        `UPDATE "StoreDeliveryCourier" SET "available"=0,
           "vehicleType"=?,"vehicleBrand"=?,"vehicleModel"=?,"vehicleColor"=?,
           "vehicleYear"=?,"vehiclePlate"=?,"vehicleVerificationStatus"='PENDING',
           "vehicleVerificationRejectionReason"=NULL,"vehicleVerificationReviewedAt"=NULL
         WHERE "userId"=?`,
      ).bind(
        vehicle.vehicleType, vehicle.vehicleBrand, vehicle.vehicleModel,
        vehicle.vehicleColor, vehicle.vehicleYear, vehicle.vehiclePlate, user.id,
      ),
      env.DB.prepare(
        `UPDATE "StoreDeliveryAssignment" SET "status"='EXPIRED',"updatedAt"=?
         WHERE "courierId"=? AND "status"='OFFERED'`,
      ).bind(now, user.id),
    ]);
    if (!results[0]?.meta.changes) {
      return response(json, { error: 'Perfil de entregador não encontrado.' }, 404);
    }
    return response(json, {
      ...vehicle,
      vehicleVerificationStatus: 'PENDING',
      vehicleVerificationRejectionReason: null,
      vehicleVerificationReviewedAt: null,
      available: false,
    });
  }
  if (rest === 'availability' && request.method === 'GET') {
    const courier = await env.DB.prepare(
      `SELECT "available" FROM "StoreDeliveryCourier" WHERE "userId"=? LIMIT 1`,
    )
      .bind(user.id)
      .first<{ available: number }>();
    if (!courier) return response(json, { error: 'Perfil de entregador não encontrado.' }, 404);
    return response(json, { available: Number(courier.available) === 1 });
  }
  if (rest === 'availability' && request.method === 'PATCH') {
    const input = await readJson(request);
    if (typeof input?.available !== 'boolean') {
      return response(json, { error: 'Informe se deseja ficar disponível para entregas.' }, 400);
    }
    if (input.available) {
      const ready = await env.DB.prepare(
        `SELECT 1 AS "ready"
         FROM "StoreDeliveryCourier" c
         JOIN "VerificationCase" v ON v."userId"=c."userId"
         WHERE c."userId"=? AND v."status"='APPROVED'
           AND c."vehicleVerificationStatus"='APPROVED'
           AND c."vehicleType" IS NOT NULL AND c."vehicleBrand" IS NOT NULL
           AND c."vehicleModel" IS NOT NULL AND c."vehicleColor" IS NOT NULL
           AND c."vehicleYear" IS NOT NULL
           AND (c."vehicleType"='bicicleta' OR c."vehiclePlate" IS NOT NULL)
         LIMIT 1`,
      )
        .bind(user.id)
        .first();
      if (!ready) {
        return response(json, { error: 'Aprove sua identidade e seu veículo antes de ficar disponível.' }, 409);
      }
    }
    const result = await env.DB.prepare(
      `UPDATE "StoreDeliveryCourier" SET "available"=?
       WHERE "userId"=?`,
    )
      .bind(input.available ? 1 : 0, user.id)
      .run();
    if (!result.meta.changes) return response(json, { error: 'Perfil de entregador não encontrado.' }, 404);
    if (!input.available) {
      await env.DB.prepare(
        `UPDATE "StoreDeliveryAssignment" SET "status"='EXPIRED',"updatedAt"=?
         WHERE "courierId"=? AND "status"='OFFERED'`,
      )
        .bind(new Date().toISOString(), user.id)
        .run();
    }
    return response(json, { available: input.available });
  }
  if (rest === 'invitations' && request.method === 'GET') {
    const result = await env.DB.prepare(
      `SELECT i."id",i."status",i."createdAt",s."id" AS "storeId",
              s."name" AS "storeName",s."type" AS "storeType",
              s."status" AS "storeStatus",p."address",p."city",p."state",
              p."lat",p."lng",p."category",p."openNow",p."openingHours"
       FROM "StoreDeliveryInvitation" i
       JOIN "Store" s ON s."id"=i."storeId"
       JOIN "ImportedPlace" p ON p."id"=s."placeId"
       WHERE i."courierId"=? ORDER BY i."createdAt" DESC LIMIT 100`,
    )
      .bind(user.id)
      .all();
    return response(json, result.results ?? []);
  }
  const invitationMatch = rest.match(/^invitations\/([^/]+)$/);
  if (invitationMatch && request.method === 'PATCH') {
    const input = await readJson(request);
    const status = input?.status;
    if (status !== 'ACCEPTED' && status !== 'DECLINED') {
      return response(json, { error: 'Escolha aceitar ou recusar o convite.' }, 400);
    }
    const result = await env.DB.prepare(
      `UPDATE "StoreDeliveryInvitation" SET "status"=?,"updatedAt"=?
       WHERE "id"=? AND "courierId"=? AND "status"='PENDING'`,
    )
      .bind(status, new Date().toISOString(), decodeURIComponent(invitationMatch[1]!), user.id)
      .run();
    if (!result.meta.changes) {
      return response(json, { error: 'Convite não encontrado ou já respondido.' }, 409);
    }
    return response(json, { status });
  }
  if (rest === 'deliveries' && request.method === 'GET') {
    await env.DB.prepare(
      `UPDATE "StoreDeliveryAssignment" SET "status"='EXPIRED',"updatedAt"=?
       WHERE "courierId"=? AND "status"='OFFERED' AND "offerExpiresAt"<=?`,
    )
      .bind(new Date().toISOString(), user.id, new Date().toISOString())
      .run();
    const result = await env.DB.prepare(
      `SELECT a."id" AS "assignmentId",a."orderId",a."status",
              a."offerExpiresAt",
              CASE WHEN a."status"='DELIVERED' THEN a."settlementStatus" ELSE NULL END
                AS "settlementStatus",
              CASE WHEN a."status"='OFFERED' THEN NULL ELSE o."deliveryAddress" END
                AS "deliveryAddress",
              CASE WHEN a."status"='OFFERED' THEN o."courierFeeCents" ELSE NULL END
                AS "courierFeeCents",
              CASE WHEN a."status"='OFFERED' THEN o."deliveryDistanceMeters" ELSE NULL END
                AS "deliveryDistanceMeters",
              o."status" AS "orderStatus",s."name" AS "storeName",
              p."address" AS "storeAddress",p."lat" AS "storeLat",
              p."lng" AS "storeLng",
              CASE WHEN a."status"='OFFERED' THEN NULL ELSE o."deliveryDestinationLat" END
                AS "destinationLat",
              CASE WHEN a."status"='OFFERED' THEN NULL ELSE o."deliveryDestinationLng" END
                AS "destinationLng"
       FROM "StoreDeliveryAssignment" a
       JOIN "StoreOrder" o ON o."id"=a."orderId"
       JOIN "Store" s ON s."id"=a."storeId"
       JOIN "ImportedPlace" p ON p."id"=s."placeId"
       WHERE a."courierId"=? AND a."status" IN ('OFFERED','ASSIGNED','PICKED_UP','DELIVERED')
       ORDER BY a."createdAt" DESC LIMIT 100`,
    )
      .bind(user.id)
      .all();
    const deliveries = result.results ?? [];
    if (deliveries.length === 0) return response(json, []);
    const orderIds = [
      ...new Set(deliveries.map((delivery) => String(delivery.orderId))),
    ];
    const itemRows = await env.DB.prepare(
      `SELECT i."orderId",
              COALESCE(NULLIF(i."productName",''),p."name",s."name",'Produto indisponível')
                AS "productName",
              i."quantity",i."variantName",i."notes",
              p."description",p."imageUrl"
       FROM "StoreOrderItem" i
       LEFT JOIN "StoreProduct" p ON p."id"=i."productId"
       LEFT JOIN "StoreService" s ON s."id"=i."serviceId"
       WHERE i."orderId" IN (${orderIds.map(() => '?').join(',')})
       ORDER BY i."createdAt" ASC`,
    )
      .bind(...orderIds)
      .all<Record<string, unknown>>();
    const itemsByOrder = new Map<string, Record<string, unknown>[]>();
    for (const item of itemRows.results ?? []) {
      const orderId = String(item.orderId);
      const items = itemsByOrder.get(orderId) ?? [];
      items.push({
        productName: item.productName,
        quantity: item.quantity,
        variantName: item.variantName,
        notes: item.notes,
        description: item.description,
        imageUrl: item.imageUrl,
      });
      itemsByOrder.set(orderId, items);
    }
    return response(json, deliveries.map((delivery) => ({
      ...delivery,
      items: itemsByOrder.get(String(delivery.orderId)) ?? [],
    })));
  }
  const assignmentMatch = rest.match(/^deliveries\/([^/]+)\/(accept|decline|release|pickup|complete)$/);
  if (assignmentMatch && request.method === 'POST') {
    const assignmentId = decodeURIComponent(assignmentMatch[1]!);
    const action = assignmentMatch[2]!;
    const assignment = await env.DB.prepare(
      `SELECT a."id",a."orderId",a."storeId",a."status",o."userId",
              o."pickupPinHash",o."deliveryPinHash",o."status" AS "orderStatus",
              o."paymentMethod",o."paymentStatus"
       FROM "StoreDeliveryAssignment" a JOIN "StoreOrder" o ON o."id"=a."orderId"
       WHERE a."id"=? AND a."courierId"=? LIMIT 1`,
    )
      .bind(assignmentId, user.id)
      .first<{
        id: string;
        orderId: string;
        storeId: string;
        status: string;
        userId: string;
        pickupPinHash: string | null;
        deliveryPinHash: string | null;
        orderStatus: string;
        paymentMethod: string;
        paymentStatus: string;
      }>();
    if (!assignment) return response(json, { error: 'Entrega não encontrada.' }, 404);
    const now = new Date().toISOString();
    if (action === 'decline') {
      const result = await env.DB.prepare(
        `UPDATE "StoreDeliveryAssignment" SET "status"='EXPIRED',"updatedAt"=?
         WHERE "id"=? AND "courierId"=? AND "status"='OFFERED'`,
      )
        .bind(now, assignmentId, user.id)
        .run();
      return result.meta.changes
        ? response(json, { status: 'DECLINED' })
        : response(json, { error: 'Esta oferta já foi respondida ou expirou.' }, 409);
    }
    if (action === 'accept') {
      const itemStatus = await env.DB.prepare(
        `SELECT COUNT(*) AS "itemCount",
                SUM(CASE WHEN COALESCE(
                  NULLIF(TRIM(i."productName"),''),
                  NULLIF(TRIM(p."name"),''),
                  NULLIF(TRIM(s."name"),'')
                ) IS NULL THEN 1 ELSE 0 END) AS "unidentifiedItemCount"
         FROM "StoreOrderItem" i
         LEFT JOIN "StoreProduct" p ON p."id"=i."productId"
         LEFT JOIN "StoreService" s ON s."id"=i."serviceId"
         WHERE i."orderId"=?`,
      )
        .bind(assignment.orderId)
        .first<{ itemCount: number; unidentifiedItemCount: number | null }>();
      if (
        !itemStatus?.itemCount ||
        (itemStatus.unidentifiedItemCount ?? 0) > 0
      ) {
        return response(
          json,
          {
            error:
              'Os itens do pedido não estão disponíveis para conferência. Peça à loja para revisar o pedido antes de aceitar.',
          },
          409,
        );
      }
      const verified = await env.DB.prepare(
        `SELECT 1 AS "ready"
         FROM "StoreDeliveryCourier" c
         JOIN "VerificationCase" v ON v."userId"=c."userId"
         WHERE c."userId"=? AND v."status"='APPROVED'
           AND c."vehicleVerificationStatus"='APPROVED'
         LIMIT 1`,
      )
        .bind(user.id)
        .first();
      if (!verified) {
        return response(json, { error: 'Sua identidade e seu veículo precisam estar aprovados para aceitar entregas.' }, 403);
      }
      const eligible = await env.DB.prepare(
        `SELECT 1 AS "ok" FROM "StoreDeliveryInvitation"
         WHERE "storeId"=? AND "courierId"=? AND "status"='ACCEPTED' LIMIT 1`,
      )
        .bind(assignment.storeId, user.id)
        .first();
      if (!eligible) return response(json, { error: 'Esta entrega não pertence a uma loja vinculada.' }, 403);
      try {
        const result = await env.DB.prepare(
          `UPDATE "StoreDeliveryAssignment" SET "status"='ASSIGNED',"updatedAt"=?
           WHERE "id"=? AND "courierId"=? AND "status"='OFFERED'
             AND "offerExpiresAt">?
             AND NOT EXISTS (
               SELECT 1 FROM "StoreDeliveryAssignment" active
               WHERE active."orderId"="StoreDeliveryAssignment"."orderId"
                 AND active."status" IN ('ASSIGNED','PICKED_UP')
             )`,
        )
          .bind(now, assignmentId, user.id, now)
          .run();
        if (!result.meta.changes) {
          return response(json, { error: 'A oferta expirou ou já foi aceita por outro entregador.' }, 409);
        }
        await env.DB.prepare(
          `UPDATE "StoreDeliveryAssignment" SET "status"='EXPIRED',"updatedAt"=?
           WHERE "orderId"=? AND "id"<>? AND "status"='OFFERED'`,
        )
          .bind(now, assignment.orderId, assignmentId)
          .run();
      } catch (error) {
        if (error instanceof Error && /UNIQUE constraint failed/.test(error.message)) {
          return response(json, { error: 'Outro entregador já aceitou esta entrega.' }, 409);
        }
        throw error;
      }
      if (notifyUser) {
        const owner = await env.DB.prepare(
          `SELECT sa."userId" FROM "Store" s
           JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
           WHERE s."id"=? LIMIT 1`,
        )
          .bind(assignment.storeId)
          .first<{ userId: string }>();
        if (owner) {
          try {
            await notifyUser(owner.userId, {
              type: 'STORE_DELIVERY_ACCEPTED',
              title: 'Entregador aceitou a entrega',
              body: 'Um entregador vinculado aceitou o pedido para retirada.',
              serviceId: assignment.orderId,
              dedupeKey: `STORE_DELIVERY_ACCEPTED:${assignment.orderId}`,
              metadata: { orderId: assignment.orderId },
              extraData: { type: 'STORE_DELIVERY_ACCEPTED', orderId: assignment.orderId },
            });
          } catch (error) {
            console.error('Não foi possível notificar a loja sobre o aceite', {
              orderId: assignment.orderId,
              error,
            });
          }
        }
      }
      return response(json, { status: 'ASSIGNED' });
    }
    if (action === 'release') {
      const result = await env.DB.prepare(
        `UPDATE "StoreDeliveryAssignment" SET "status"='RELEASED',"updatedAt"=?
         WHERE "id"=? AND "courierId"=? AND "status"='ASSIGNED'`,
      )
        .bind(now, assignmentId, user.id)
        .run();
      return result.meta.changes
        ? response(json, { status: 'RELEASED' })
        : response(json, { error: 'A entrega já foi retirada ou não pode ser liberada.' }, 409);
    }
    const input = await readJson(request);
    const suppliedPin = input?.pin;
    if (!isPin(suppliedPin)) return response(json, { error: 'Informe o PIN de seis dígitos.' }, 400);
    if (action === 'pickup') {
      const attempts = await env.DB.prepare(
        `UPDATE "StoreOrder" SET "pickupPinAttempts"="pickupPinAttempts"+1
         WHERE "id"=? AND "status"='READY_FOR_PICKUP' AND "pickupPinAttempts"<5
           AND EXISTS (
             SELECT 1 FROM "StoreDeliveryAssignment" a
             WHERE a."id"=? AND a."courierId"=? AND a."status"='ASSIGNED'
           )`,
      )
        .bind(assignment.orderId, assignmentId, user.id)
        .run();
      if (!attempts.meta.changes) {
        return response(json, { error: 'Limite de tentativas do PIN de retirada atingido.' }, 429);
      }
      const expected = await pinHash(env.JWT_SECRET, suppliedPin);
      if (!assignment.pickupPinHash || expected !== assignment.pickupPinHash) {
        return response(json, { error: 'PIN de retirada incorreto.' }, 403);
      }
      const results = await env.DB.batch([
        env.DB.prepare(
          `UPDATE "StoreDeliveryAssignment" SET "status"='PICKED_UP',"updatedAt"=?
           WHERE "id"=? AND "courierId"=? AND "status"='ASSIGNED'
             AND EXISTS (SELECT 1 FROM "StoreOrder" o WHERE o."id"=? AND o."status"='READY_FOR_PICKUP')`,
        ).bind(now, assignmentId, user.id, assignment.orderId),
        env.DB.prepare(
          `UPDATE "StoreOrder" SET "status"='OUT_FOR_DELIVERY',"updatedAt"=?
           WHERE "id"=? AND "status"='READY_FOR_PICKUP'`,
        ).bind(now, assignment.orderId),
      ]);
      if (!results[0]?.meta.changes || !results[1]?.meta.changes) {
        return response(json, { error: 'Esta entrega não está aguardando retirada.' }, 409);
      }
      if (notifyUser) {
        try {
          await notifyUser(assignment.userId, {
            type: 'STORE_ORDER_STATUS',
            title: 'Pedido saiu para entrega',
            body: 'O entregador retirou seu pedido.',
            serviceId: assignment.orderId,
            dedupeKey: `STORE_ORDER_STATUS:${assignment.orderId}:OUT_FOR_DELIVERY`,
            metadata: { orderId: assignment.orderId, status: 'OUT_FOR_DELIVERY' },
            extraData: { type: 'STORE_ORDER_STATUS', orderId: assignment.orderId, status: 'OUT_FOR_DELIVERY' },
          });
        } catch (error) {
          console.error('Não foi possível notificar o cliente sobre a retirada', {
            orderId: assignment.orderId,
            error,
          });
        }
      }
      await notifyStoreDeliveryStatus(
        env,
        assignment.storeId,
        assignment.orderId,
        {
          type: 'STORE_DELIVERY_PICKED_UP',
          title: 'Pedido retirado pelo entregador',
          body: 'O pedido está a caminho do cliente.',
        },
        notifyUser,
      );
      return response(json, { status: 'PICKED_UP' });
    }
    if (
      assignment.paymentMethod === 'CARD_ON_DELIVERY' &&
      assignment.paymentStatus !== 'PAID'
    ) {
      return response(
        json,
        {
          code: 'POINT_PAYMENT_NOT_CONFIRMED',
          error: 'Confirme o pagamento na maquininha Point antes de concluir a entrega.',
        },
        409,
      );
    }
    const attempts = await env.DB.prepare(
      `UPDATE "StoreOrder" SET "deliveryPinAttempts"="deliveryPinAttempts"+1
       WHERE "id"=? AND "status"='OUT_FOR_DELIVERY' AND "deliveryPinAttempts"<5
         AND EXISTS (
           SELECT 1 FROM "StoreDeliveryAssignment" a
           WHERE a."id"=? AND a."courierId"=? AND a."status"='PICKED_UP'
         )`,
    )
      .bind(assignment.orderId, assignmentId, user.id)
      .run();
    if (!attempts.meta.changes) {
      return response(json, { error: 'Limite de tentativas do PIN de entrega atingido.' }, 429);
    }
    const expected = await customerDeliveryPin(env.JWT_SECRET, assignment.orderId);
    if (suppliedPin !== expected || !assignment.deliveryPinHash) {
      return response(json, { error: 'PIN de entrega incorreto.' }, 403);
    }
    const completionResults = await env.DB.batch([
      env.DB.prepare(
        `UPDATE "StoreDeliveryAssignment" SET "status"='DELIVERED',"updatedAt"=?
         WHERE "id"=? AND "courierId"=? AND "status"='PICKED_UP'
           AND EXISTS (SELECT 1 FROM "StoreOrder" o WHERE o."id"=? AND o."status"='OUT_FOR_DELIVERY')`,
      ).bind(now, assignmentId, user.id, assignment.orderId),
      env.DB.prepare(
        `UPDATE "StoreOrder" SET "status"='COMPLETED',"updatedAt"=?
         WHERE "id"=? AND "status"='OUT_FOR_DELIVERY'
           AND ("paymentMethod"<>'CARD_ON_DELIVERY' OR "paymentStatus"='PAID')`,
      ).bind(now, assignment.orderId),
    ]);
    if (
      !completionResults[0]?.meta.changes ||
      !completionResults[1]?.meta.changes
    ) {
      return response(json, { error: 'Esta entrega ainda não pode ser concluída.' }, 409);
    }
    if (notifyUser) {
      try {
        await notifyUser(assignment.userId, {
          type: 'STORE_ORDER_STATUS',
          title: 'Pedido entregue',
          body: 'Seu pedido foi entregue.',
          serviceId: assignment.orderId,
          dedupeKey: `STORE_ORDER_STATUS:${assignment.orderId}:COMPLETED`,
          metadata: { orderId: assignment.orderId, status: 'COMPLETED' },
          extraData: { type: 'STORE_ORDER_STATUS', orderId: assignment.orderId, status: 'COMPLETED' },
        });
      } catch (error) {
        console.error('Não foi possível notificar o cliente sobre a entrega', {
          orderId: assignment.orderId,
          error,
        });
      }
    }
    await notifyStoreDeliveryStatus(
      env,
      assignment.storeId,
      assignment.orderId,
      {
        type: 'STORE_DELIVERY_DELIVERED',
        title: 'Pedido entregue ao cliente',
        body: 'Registre o acerto direto do frete com o entregador.',
      },
      notifyUser,
    );
    return response(json, { status: 'DELIVERED', settlementStatus: 'PENDING' });
  }
  if (rest === 'location' && request.method === 'POST') {
    const input = await readJson(request);
    if (!env.RIDE_ROOMS) {
      return response(json, { error: 'Canal ao vivo de entregas indisponível.' }, 503);
    }
    const now = new Date().toISOString();
    const capturedAt = typeof input?.capturedAt === 'string'
      ? input.capturedAt
      : now;
    const capturedAtMs = Date.parse(capturedAt);
    const rawSequence = input?.sequence;
    const sequence = typeof rawSequence === 'number' && Number.isSafeInteger(rawSequence)
      ? rawSequence
      : capturedAtMs;
    const streamId = typeof input?.streamId === 'string'
      ? input.streamId
      : `legacy:${user.id}`;
    const accuracyM = input?.accuracyM == null ? 100 : Number(input.accuracyM);
    const speedMps = input?.speedMps == null
      ? input?.speedKmh == null
        ? undefined
        : Number(input.speedKmh) / 3.6
      : Number(input.speedMps);
    const headingDeg = input?.headingDeg == null
      ? input?.heading == null
        ? undefined
        : Number(input.heading)
      : Number(input.headingDeg);
    const locationPoint = parseLiveLocationPoint({
      scopeType: 'STORE_DELIVERY',
      trackingId: 'courier-presence',
      role: 'DELIVERY_DRIVER',
      streamId,
      sequence,
      capturedAt,
      lat: input?.lat,
      lng: input?.lng,
      accuracyM,
      ...(speedMps === undefined ? {} : { speedMps }),
      ...(headingDeg === undefined ? {} : { headingDeg }),
    });
    if (!locationPoint) {
      return response(json, { error: 'Coordenadas inválidas.' }, 400);
    }
    const deliveries = await env.DB.prepare(
      `SELECT a."id",a."orderId",a."proximityNotifiedAt",o."userId",
              o."deliveryDestinationLat",o."deliveryDestinationLng"
       FROM "StoreDeliveryAssignment" a JOIN "StoreOrder" o ON o."id"=a."orderId"
       WHERE a."courierId"=? AND a."status"='PICKED_UP'`,
    )
      .bind(user.id)
      .all<{
        id: string;
        orderId: string;
        proximityNotifiedAt: string | null;
        userId: string;
        deliveryDestinationLat: number | null;
        deliveryDestinationLng: number | null;
      }>();
    let liveUpdates = 0;
    for (const delivery of deliveries.results ?? []) {
      const livePoint = parseLiveLocationPoint({
        ...locationPoint,
        trackingId: delivery.orderId,
      });
      if (!livePoint) {
        return response(json, { error: 'Localização da entrega inválida ou expirada.' }, 400);
      }
      try {
        const room = env.RIDE_ROOMS.get(
          env.RIDE_ROOMS.idFromName(
            liveLocationRoomName('STORE_DELIVERY', delivery.orderId),
          ),
        );
        const liveResponse = await room.fetch('https://ride-room/location', {
          method: 'POST',
          body: JSON.stringify({ ...livePoint, userId: user.id }),
        });
        if (!liveResponse.ok) {
          console.error(
            'RideRoom rejeitou localização de entrega',
            delivery.orderId,
            liveResponse.status,
            await liveResponse.text(),
          );
          return response(json, { error: 'Canal ao vivo rejeitou a localização.' }, 502);
        }
        const liveResult = await liveResponse.json() as { accepted?: boolean };
        if (liveResult.accepted) liveUpdates += 1;
      } catch (error) {
        console.error('Falha ao encaminhar localização ao RideRoom de entrega', error);
        return response(json, { error: 'Canal ao vivo indisponível; tente novamente.' }, 502);
      }
      if (
        delivery.proximityNotifiedAt ||
        delivery.deliveryDestinationLat === null ||
        delivery.deliveryDestinationLng === null ||
        distanceMeters(
          locationPoint.lat,
          locationPoint.lng,
          delivery.deliveryDestinationLat,
          delivery.deliveryDestinationLng,
        ) > 500
      ) {
        continue;
      }
      const changed = await env.DB.prepare(
        `UPDATE "StoreDeliveryAssignment" SET "proximityNotifiedAt"=?,"updatedAt"=?
         WHERE "id"=? AND "proximityNotifiedAt" IS NULL AND "status"='PICKED_UP'`,
      )
        .bind(now, now, delivery.id)
        .run();
      if (changed.meta.changes && notifyUser) {
        await notifyUser(delivery.userId, {
          type: 'STORE_DELIVERY_NEARBY',
          title: 'Seu pedido está chegando',
          body: 'O entregador está a menos de 500 metros.',
          serviceId: delivery.orderId,
          dedupeKey: `STORE_DELIVERY_NEARBY:${delivery.orderId}`,
          metadata: { orderId: delivery.orderId },
          extraData: { type: 'STORE_DELIVERY_NEARBY', orderId: delivery.orderId },
        });
      }
    }
    await env.DB.prepare(
      `INSERT INTO "StoreDeliveryCourierLocation" ("courierId","lat","lng","updatedAt")
       VALUES (?,?,?,?) ON CONFLICT("courierId") DO UPDATE SET
       "lat"=excluded."lat","lng"=excluded."lng","updatedAt"=excluded."updatedAt"`,
    )
      .bind(user.id, locationPoint.lat, locationPoint.lng, locationPoint.capturedAt)
      .run();
    return response(json, { ok: true, liveUpdates });
  }
  return response(json, { error: 'Rota de entregador não encontrada.' }, 404);
}

async function handleProviderRoute(
  request: Request,
  env: StoreManagementEnvironment,
  path: string,
  user: StoreManagementUser,
  json: JsonResponse,
  notifyUser?: StoreOrderNotificationHandler,
): Promise<Response | null> {
  const onboardingResponse = await handleStoreOnboardingRequest(
    request,
    env,
    path,
    user,
    json,
  );
  if (onboardingResponse) return onboardingResponse;
  const serviceRequestResponse = await handleStoreServiceRequest(
    request,
    env,
    path,
    user,
    json,
    notifyUser,
  );
  if (serviceRequestResponse) return serviceRequestResponse;

  if (path === '/provider/store-link-requests') {
    if (user.role !== 'PROVIDER' && user.role !== 'STORE_OWNER') {
      return response(json, { error: 'Acesso negado.' }, 403);
    }

    if (request.method === 'GET') {
      const linkRequest = await env.DB.prepare(`
        SELECT "id","storeName","storeAddress","storePhone","status",
               "requestType","sourcePlaceId","businessCategoryId",
               "reviewReason","createdAt","reviewedAt"
        FROM "StoreLinkRequest"
        WHERE "userId"=?
        ORDER BY "createdAt" DESC
        LIMIT 1
      `)
        .bind(user.id)
        .first<Record<string, unknown>>();
      return response(json, { request: linkRequest });
    }

    if (request.method === 'POST') {
      let input: Record<string, unknown> | null;
      try {
        const body: unknown = await request.json();
        input =
          body !== null && typeof body === 'object' && !Array.isArray(body)
            ? (body as Record<string, unknown>)
            : null;
      } catch {
        input = null;
      }

      const storeName =
        typeof input?.storeName === 'string' ? input.storeName.trim() : '';
      const storeAddress =
        typeof input?.storeAddress === 'string'
          ? input.storeAddress.trim()
          : '';
      const storePhone =
        typeof input?.storePhone === 'string' ? input.storePhone.trim() : '';
      const phoneDigits = storePhone.replace(/\D/g, '');
      if (
        storeName.length < 2 ||
        storeName.length > 120 ||
        storeAddress.length < 5 ||
        storeAddress.length > 240 ||
        phoneDigits.length < 8 ||
        phoneDigits.length > 20
      ) {
        return response(
          json,
          {
            error:
              'Informe nome, endereço e telefone válidos da loja para solicitar o vínculo.',
          },
          400,
        );
      }

      const existingStore = await env.DB.prepare(
        'SELECT "storeId" FROM "StoreAdmin" WHERE "userId"=? LIMIT 1',
      )
        .bind(user.id)
        .first<{ storeId: string }>();
      if (existingStore) {
        return response(
          json,
          { error: 'Este perfil já tem uma loja vinculada.' },
          409,
        );
      }

      const existingRequest = await env.DB.prepare(
        `SELECT "id" FROM "StoreLinkRequest"
         WHERE "userId"=? AND "status"='PENDING' LIMIT 1`,
      )
        .bind(user.id)
        .first<{ id: string }>();
      if (existingRequest) {
        return response(
          json,
          { error: 'Você já tem uma solicitação de vínculo em análise.' },
          409,
        );
      }

      const id = crypto.randomUUID();
      const now = new Date().toISOString();
      const result = await env.DB.prepare(`
        INSERT OR IGNORE INTO "StoreLinkRequest"
          ("id","userId","storeName","storeAddress","storePhone","status","createdAt","updatedAt")
        VALUES (?,?,?,?,?,'PENDING',?,?)
      `)
        .bind(id, user.id, storeName, storeAddress, storePhone, now, now)
        .run();
      if (!result.meta.changes) {
        return response(
          json,
          { error: 'Já existe uma solicitação de vínculo em análise.' },
          409,
        );
      }

      return response(
        json,
        {
          id,
          storeName,
          storeAddress,
          storePhone,
          status: 'PENDING',
          reviewReason: null,
          createdAt: now,
          reviewedAt: null,
        },
        201,
      );
    }
    return response(json, { error: 'Método não permitido.' }, 405);
  }

  if (!path.startsWith('/provider/stores')) return null;
  if (
    user.role !== 'PROVIDER' &&
    user.role !== 'STORE_OWNER' &&
    user.role !== 'STORE_ADMIN'
  ) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  if (path === '/provider/stores' && request.method === 'GET') {
    return listStores(env, user.id, json);
  }

  const storeMatch = path.match(/^\/provider\/stores\/([^/]+)(?:\/(.*))?$/);
  if (!storeMatch) return response(json, { error: 'Rota de loja inválida.' }, 404);
  const storeId = decodeURIComponent(storeMatch[1]!);
  const store = await managedStore(env, user.id, storeId);
  if (!store) return response(json, { error: 'Loja não encontrada.' }, 404);
  const rest = storeMatch[2] ?? '';
  if (
    request.method !== 'GET' &&
    /^products\/[^/]+\/media(?:\/.*)?$/.test(rest) &&
    await getStoreNetworkRole(env, store.id) === 'BRANCH'
  ) {
    return response(json, {
      error: 'Edite as mídias dos produtos compartilhados pela loja matriz.',
    }, 409);
  }

  if (!rest && request.method === 'GET') {
    return response(json, serializeManagedStore(store));
  }
  if (!rest && request.method === 'PATCH') {
    return updateStore(request, env, store, json);
  }
  if (rest === 'logo-image' && request.method === 'PUT') {
    return uploadStoreLogoImage(request, env, store, json);
  }
  if (rest === 'categories' && request.method === 'GET') {
    return listCategories(request, env, store.id, json);
  }
  if (rest === 'categories/order' && request.method === 'PUT') {
    return reorderCategories(request, env, store, json);
  }
  if (rest === 'categories' && request.method === 'POST') {
    return saveCategory(request, env, store, null, json);
  }
  const categoryImageMatch = rest.match(/^categories\/([^/]+)\/image$/);
  if (categoryImageMatch && request.method === 'POST') {
    return importCommonsCategoryImage(
      request,
      env,
      store,
      decodeURIComponent(categoryImageMatch[1]!),
      json,
    );
  }
  if (categoryImageMatch && request.method === 'PUT') {
    return uploadCategoryImage(
      request,
      env,
      store,
      decodeURIComponent(categoryImageMatch[1]!),
      json,
    );
  }
  const categoryMatch = rest.match(/^categories\/([^/]+)$/);
  if (categoryMatch) {
    const categoryId = decodeURIComponent(categoryMatch[1]!);
    if (request.method === 'PATCH') {
      return saveCategory(request, env, store, categoryId, json);
    }
    if (request.method === 'DELETE') {
      return deactivateCategory(env, store.id, categoryId, json);
    }
  }
  if (rest === 'products' && request.method === 'GET') {
    return listProducts(env, store.id, json);
  }
  if (rest === 'products' && request.method === 'POST') {
    return createProduct(request, env, store, json);
  }
  if (rest === 'orders' && request.method === 'GET') {
    return listOrders(request, env, store.id, json);
  }
  if (rest === 'couriers' && request.method === 'GET') {
    const result = await env.DB.prepare(
      `SELECT u."id",u."name",u."email",i."status" AS "linkStatus",
              i."createdAt" AS "invitedAt"
       FROM "StoreDeliveryInvitation" i
       JOIN "User" u ON u."id"=i."courierId"
       WHERE i."storeId"=? ORDER BY i."createdAt" DESC LIMIT 100`,
    )
      .bind(store.id)
      .all();
    return response(json, result.results ?? []);
  }
  if (rest === 'couriers' && request.method === 'POST') {
    const input = await readJson(request);
    const email = typeof input?.email === 'string'
      ? input.email.trim().toLowerCase()
      : '';
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) {
      return response(json, { error: 'Informe um e-mail válido do entregador.' }, 400);
    }
    const courier = await env.DB.prepare(
      `SELECT u."id",u."name" FROM "User" u
       JOIN "StoreDeliveryCourier" c ON c."userId"=u."id"
       WHERE lower(u."email")=? AND u."role"='DELIVERY_DRIVER' AND u."active"=1
       LIMIT 1`,
    )
      .bind(email)
      .first<{ id: string; name: string }>();
    if (!courier) {
      return response(json, { error: 'Nenhum entregador ativo foi encontrado com esse e-mail.' }, 404);
    }
    const existing = await env.DB.prepare(
      `SELECT "status" FROM "StoreDeliveryInvitation"
       WHERE "storeId"=? AND "courierId"=? LIMIT 1`,
    )
      .bind(store.id, courier.id)
      .first<{ status: string }>();
    if (existing?.status === 'ACCEPTED') {
      return response(json, { error: 'Este entregador já está vinculado à loja.' }, 409);
    }
    const now = new Date().toISOString();
    const invitationId = crypto.randomUUID();
    await env.DB.prepare(
      `INSERT INTO "StoreDeliveryInvitation"
         ("id","storeId","courierId","invitedBy","status","createdAt","updatedAt")
       VALUES (?,?,?,?,'PENDING',?,?)
       ON CONFLICT("storeId","courierId") DO UPDATE SET
         "invitedBy"=excluded."invitedBy","status"='PENDING',
         "updatedAt"=excluded."updatedAt"`,
    )
      .bind(invitationId, store.id, courier.id, user.id, now, now)
      .run();
    if (notifyUser) {
      try {
        await notifyUser(courier.id, {
          type: 'STORE_DELIVERY_INVITATION',
          title: `Convite de entrega • ${store.name}`,
          body: 'Uma loja convidou você para fazer entregas próprias.',
          serviceId: store.id,
          dedupeKey: `STORE_DELIVERY_INVITATION:${store.id}:${courier.id}:${now}`,
          metadata: { storeId: store.id },
          extraData: { type: 'STORE_DELIVERY_INVITATION', storeId: store.id },
        });
      } catch (error) {
        console.error('Não foi possível notificar o entregador sobre o convite', {
          storeId: store.id,
          courierId: courier.id,
          error,
        });
      }
    }
    return response(json, { id: invitationId, status: 'PENDING' }, 201);
  }
  const dispatchMatch = rest.match(/^orders\/([^/]+)\/dispatch$/);
  if (dispatchMatch && request.method === 'POST') {
    if (!env.JWT_SECRET) {
      return response(json, { error: 'Serviço de entregas indisponível.' }, 503);
    }
    const orderId = decodeURIComponent(dispatchMatch[1]!);
    const order = await env.DB.prepare(
      `SELECT "id","userId","status","deliveryMethod","deliveryAddress",
              "deliveryDistanceMeters","deliveryDestinationLat",
              "deliveryDestinationLng"
       FROM "StoreOrder" WHERE "id"=? AND "storeId"=? LIMIT 1`,
    )
      .bind(orderId, store.id)
      .first<{
        id: string;
        userId: string;
        status: string;
        deliveryMethod: string;
        deliveryAddress: string | null;
        deliveryDistanceMeters: number | null;
        deliveryDestinationLat: number | null;
        deliveryDestinationLng: number | null;
      }>();
    if (!order) return response(json, { error: 'Pedido não encontrado.' }, 404);
    if (
      order.status !== 'READY_FOR_PICKUP' ||
      order.deliveryMethod !== 'DELIVERY' ||
      order.deliveryDestinationLat === null ||
      order.deliveryDestinationLng === null
    ) {
      return response(json, { error: 'O pedido ainda não está pronto para despacho.' }, 409);
    }
    const config = await env.DB.prepare(
      `SELECT "pricePerKmCents","maxFeeCents"
       FROM "StoreDeliveryPlatformConfig" WHERE "id"='default' LIMIT 1`,
    ).first<{ pricePerKmCents: number; maxFeeCents: number }>();
    if (!config) {
      return response(json, { error: 'A tarifa de entrega ainda não foi configurada.' }, 503);
    }
    const couriers = await env.DB.prepare(
      `SELECT i."courierId" FROM "StoreDeliveryInvitation" i
       JOIN "StoreDeliveryCourier" c ON c."userId"=i."courierId" AND c."available"=1
       JOIN "User" u ON u."id"=i."courierId" AND u."active"=1
       JOIN "VerificationCase" v ON v."userId"=i."courierId" AND v."status"='APPROVED'
       WHERE i."storeId"=? AND i."status"='ACCEPTED'
         AND c."vehicleVerificationStatus"='APPROVED'
      `,
    )
      .bind(store.id)
      .all<{ courierId: string }>();
    const eligible = couriers.results ?? [];
    if (!eligible.length) {
      return response(json, { error: 'Vincule um entregador ativo antes de despachar.' }, 409);
    }
    const pickupPin = await storePickupPin(env.JWT_SECRET, orderId);
    const customerPin = await customerDeliveryPin(env.JWT_SECRET, orderId);
    const [pickupPinHash, deliveryPinHash] = await Promise.all([
      pinHash(env.JWT_SECRET, pickupPin),
      pinHash(env.JWT_SECRET, customerPin),
    ]);
    const now = new Date().toISOString();
    const expiresAt = new Date(Date.now() + 10 * 60_000).toISOString();
    const courierFeeCents = Math.min(
      config.maxFeeCents,
      Math.ceil((Math.max(0, order.deliveryDistanceMeters ?? 0) / 1000) * config.pricePerKmCents),
    );
    const pickedUp = await env.DB.prepare(
      `SELECT 1 AS "found" FROM "StoreDeliveryAssignment"
       WHERE "orderId"=? AND "status"='PICKED_UP' LIMIT 1`,
    )
      .bind(orderId)
      .first();
    if (pickedUp) {
      return response(json, { error: 'O pedido já foi retirado e não pode ser redespachado.' }, 409);
    }
    await env.DB.prepare(
      `UPDATE "StoreDeliveryAssignment" SET "status"='EXPIRED',"updatedAt"=?
       WHERE "orderId"=? AND "status"='OFFERED' AND "offerExpiresAt"<=?`,
    )
      .bind(now, orderId, now)
      .run();
    await env.DB.prepare(
      `UPDATE "StoreDeliveryAssignment" SET "status"='RELEASED',"updatedAt"=?
       WHERE "orderId"=? AND "status" IN ('OFFERED','ASSIGNED')`,
    )
      .bind(now, orderId)
      .run();
    const statements = [
      env.DB.prepare(
        `UPDATE "StoreOrder" SET "courierFeeCents"=?,"pickupPinHash"=?,
           "deliveryPinHash"=?,"updatedAt"=?
         WHERE "id"=? AND "status"='READY_FOR_PICKUP'`,
      ).bind(courierFeeCents, pickupPinHash, deliveryPinHash, now, orderId),
      ...eligible.map(({ courierId }) =>
        env.DB.prepare(
          `INSERT INTO "StoreDeliveryAssignment"
             ("id","orderId","storeId","courierId","status","offerExpiresAt","createdAt","updatedAt")
           SELECT ?,?,?,?,'OFFERED',?,?,?
           WHERE EXISTS (
             SELECT 1 FROM "StoreOrder"
             WHERE "id"=? AND "status"='READY_FOR_PICKUP'
           )
           ON CONFLICT("orderId","courierId") DO UPDATE SET
             "status"='OFFERED',"offerExpiresAt"=excluded."offerExpiresAt",
             "updatedAt"=excluded."updatedAt"
           WHERE "StoreDeliveryAssignment"."status" IN ('RELEASED','EXPIRED')`,
        ).bind(
          crypto.randomUUID(),
          orderId,
          store.id,
          courierId,
          expiresAt,
          now,
          now,
          orderId,
        ),
      ),
    ];
    const dispatchResults = await env.DB.batch(statements);
    if (
      !dispatchResults[0]?.meta.changes ||
      dispatchResults.slice(1).some((result) => !result.meta.changes)
    ) {
      return response(json, { error: 'O pedido mudou antes do despacho. Atualize e tente novamente.' }, 409);
    }
    if (notifyUser) {
      await Promise.all(eligible.map(async ({ courierId }) => {
        try {
          await notifyUser(courierId, {
            type: 'STORE_DELIVERY_OFFER',
            title: `Nova entrega • ${store.name}`,
            body: 'Uma nova entrega está disponível para os entregadores vinculados.',
            serviceId: orderId,
            dedupeKey: `STORE_DELIVERY_OFFER:${orderId}:${courierId}:${now}`,
            metadata: { orderId, storeId: store.id },
            extraData: {
              type: 'STORE_DELIVERY_OFFER',
              orderId,
              storeId: store.id,
              offerExpiresAt: expiresAt,
            },
          });
        } catch (error) {
          console.error('Não foi possível notificar o entregador sobre a oferta', {
            orderId,
            courierId,
            error,
          });
        }
      }));
    }
    return response(json, {
      orderId,
      courierCount: eligible.length,
      courierFeeCents,
      pickupPin,
      offerExpiresAt: expiresAt,
    }, 201);
  }
  const orderMatch = rest.match(/^orders\/([^/]+)$/);
  const cancellationMatch = rest.match(/^orders\/([^/]+)\/cancellation$/);
  if (cancellationMatch && request.method === 'PATCH') {
    return handleStoreOrderCancellationDecision(
      request,
      env,
      store.id,
      decodeURIComponent(cancellationMatch[1]!),
      json,
      notifyUser,
    );
  }
  if (orderMatch && request.method === 'PATCH') {
    return updateOrderStatus(
      request,
      env,
      store,
      decodeURIComponent(orderMatch[1]!),
      json,
      notifyUser,
    );
  }
  const orderPaymentMatch = rest.match(/^orders\/([^/]+)\/payment$/);
  if (orderPaymentMatch && request.method === 'PATCH') {
    return confirmOrderPayment(
      env,
      store,
      decodeURIComponent(orderPaymentMatch[1]!),
      json,
      notifyUser,
    );
  }
  const pickupPinMatch = rest.match(/^orders\/([^/]+)\/pickup-pin$/);
  if (pickupPinMatch && request.method === 'GET') {
    if (!env.JWT_SECRET) {
      return response(json, { error: 'Serviço de entregas indisponível.' }, 503);
    }
    const orderId = decodeURIComponent(pickupPinMatch[1]!);
    const order = await env.DB.prepare(
      `SELECT 1 AS "ready" FROM "StoreOrder" o
       JOIN "StoreDeliveryAssignment" a ON a."orderId"=o."id"
       WHERE o."id"=? AND o."storeId"=? AND o."status"='READY_FOR_PICKUP'
         AND a."status"='ASSIGNED' AND o."pickupPinHash" IS NOT NULL
       LIMIT 1`,
    )
      .bind(orderId, store.id)
      .first();
    if (!order) {
      return response(json, { error: 'O PIN fica disponível após um entregador aceitar.' }, 409);
    }
    return response(json, {
      orderId,
      pickupPin: await storePickupPin(env.JWT_SECRET, orderId),
    });
  }
  const settlementMatch = rest.match(/^orders\/([^/]+)\/courier-settlement$/);
  if (settlementMatch && request.method === 'PATCH') {
    const input = await readJson(request);
    const method = input?.method;
    if (method !== 'CASH' && method !== 'PIX') {
      return response(json, { error: 'Informe se o acerto do frete foi em dinheiro ou Pix.' }, 400);
    }
    const orderId = decodeURIComponent(settlementMatch[1]!);
    const result = await env.DB.prepare(
      `UPDATE "StoreDeliveryAssignment" SET "settlementMethod"=?,
         "settlementStatus"='PAID',"updatedAt"=?
       WHERE "orderId"=? AND "storeId"=? AND "status"='DELIVERED'
         AND "settlementStatus"='PENDING'`,
    )
      .bind(method, new Date().toISOString(), orderId, store.id)
      .run();
    if (!result.meta.changes) {
      return response(json, { error: 'O frete ainda não está aguardando acerto ou já foi confirmado.' }, 409);
    }
    return response(json, { orderId, settlementStatus: 'PAID', method });
  }
  const productMatch = rest.match(/^products\/([^/]+)$/);
  if (productMatch) {
    const productId = decodeURIComponent(productMatch[1]!);
    if (request.method === 'PATCH') {
      return updateProduct(request, env, store, productId, json);
    }
    if (request.method === 'DELETE') {
      return removeProduct(env, store, productId, json);
    }
  }
  const productImageMatch = rest.match(/^products\/([^/]+)\/image$/);
  if (productImageMatch && request.method === 'PUT') {
    return uploadProductImage(
      request,
      env,
      store,
      decodeURIComponent(productImageMatch[1]!),
      json,
    );
  }
  const mediaUploadMatch = rest.match(
    /^products\/([^/]+)\/media\/uploads(?:\/([^/]+))?(?:\/(parts|complete)(?:\/(\d+))?)?$/,
  );
  if (mediaUploadMatch) {
    const productId = decodeURIComponent(mediaUploadMatch[1]!);
    const sessionId = mediaUploadMatch[2]
      ? decodeURIComponent(mediaUploadMatch[2])
      : null;
    const action = mediaUploadMatch[3] ?? null;
    if (!sessionId && !action && request.method === 'POST') {
      return createProductMediaUpload(request, env, store, productId, json);
    }
    if (sessionId && action === 'parts' && request.method === 'PUT') {
      const partNumber = Number(mediaUploadMatch[4]);
      return uploadProductMediaPart(
        request,
        env,
        store,
        productId,
        sessionId,
        partNumber,
        json,
      );
    }
    if (sessionId && action === 'complete' && request.method === 'POST') {
      return completeProductMediaUpload(
        env,
        store,
        productId,
        sessionId,
        request,
        json,
      );
    }
    if (sessionId && !action && request.method === 'DELETE') {
      return cancelProductMediaUpload(
        env,
        store,
        productId,
        sessionId,
        json,
      );
    }
  }
  const productMediaMatch = rest.match(/^products\/([^/]+)\/media$/);
  if (productMediaMatch && request.method === 'PUT') {
    return reorderProductMedia(
      request,
      env,
      store,
      decodeURIComponent(productMediaMatch[1]!),
      json,
    );
  }
  const variantMatch = rest.match(
    /^products\/([^/]+)\/variants(?:\/([^/]+))?$/,
  );
  if (variantMatch) {
    const productId = decodeURIComponent(variantMatch[1]!);
    const variantId = variantMatch[2]
      ? decodeURIComponent(variantMatch[2])
      : null;
    if (!variantId && request.method === 'POST') {
      return createVariant(request, env, store, productId, json);
    }
    if (variantId && request.method === 'PATCH') {
      return updateVariant(request, env, store, productId, variantId, json);
    }
    if (variantId && request.method === 'DELETE') {
      return removeVariant(env, store, productId, variantId, json);
    }
  }
  return response(json, { error: 'Rota de gerenciamento não encontrada.' }, 404);
}

export async function handleStoreManagementRequest(
  request: Request,
  env: StoreManagementEnvironment,
  path: string,
  user: StoreManagementUser,
  json: JsonResponse,
  notifyUser?: StoreOrderNotificationHandler,
): Promise<Response | null> {
  const diningResponse = await handleStoreDiningManagementRequest(
    request,
    env,
    path,
    user,
    json,
  );
  if (diningResponse) return diningResponse;

  const storeOrderChatResponse = await handleStoreOrderChatRoute(
    request,
    env,
    path,
    user,
    json,
    notifyUser,
  );
  if (storeOrderChatResponse) return storeOrderChatResponse;

  const deliveryDriverResponse = await handleDeliveryDriverRoute(
    request,
    env,
    path,
    user,
    json,
    notifyUser,
  );
  if (deliveryDriverResponse) return deliveryDriverResponse;
  return handleProviderRoute(request, env, path, user, json, notifyUser);
}
