import type { D1Database } from '@cloudflare/workers-types';
import { mercadoPagoOAuthCallbackPage } from './lib/mercadoPagoOAuthCallbackPage';
import {
  DINING_GUEST_USER_ID,
  verifyDiningGuestOrderToken,
} from './lib/diningGuestOrderToken';

type StoreMercadoPagoEnvironment = {
  DB: D1Database;
  JWT_SECRET?: string;
  MERCADOPAGO_CLIENT_ID?: string;
  MERCADOPAGO_CLIENT_SECRET?: string;
  MERCADOPAGO_REDIRECT_URI?: string;
  MERCADOPAGO_ENCRYPTION_KEY?: string;
  MERCADOPAGO_ONLINE_WEBHOOK_SECRET?: string;
  MERCADOPAGO_ONLINE_WEBHOOK_URL?: string;
};

type StoreMercadoPagoUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;

type StoreConnection = {
  storeId: string;
  accountId: string;
  accessTokenEncrypted: string;
  refreshTokenEncrypted: string;
  expiresAt: string;
  publicKey: string | null;
};

type MercadoPagoPayment = {
  id?: string | number;
  status?: string;
  external_reference?: string;
  transaction_amount?: number;
  currency_id?: string;
  collector_id?: string | number;
  point_of_interaction?: {
    transaction_data?: {
      qr_code?: string;
      qr_code_base64?: string;
      ticket_url?: string;
    };
  };
  date_of_expiration?: string;
};

type StoreOrderPaymentSummary = {
  id: string;
  status: string;
  amountCents: number;
  applicationFeeCents: number;
  pixQrCode: string | null;
  pixQrCodeBase64: string | null;
  pixTicketUrl: string | null;
  expiresAt: string | null;
  paidAt: string | null;
};

type StoreOrderCancellationPayment = {
  id: string;
  storeId: string;
  providerPaymentId: string;
  idempotencyKey: string;
  amountCents: number;
};

export type CustomerStoreOrderCancellationState = {
  status: string;
  storeType: string;
  paymentMethod: string;
  pickedUp: boolean;
};

type StoreOrderCancellationNotification = {
  type: string;
  title: string;
  body: string;
  serviceId: string;
  dedupeKey: string;
  metadata: Record<string, unknown>;
  extraData: Record<string, string>;
};

type StoreOrderCancellationNotificationHandler = (
  userId: string,
  notification: StoreOrderCancellationNotification,
) => Promise<void>;

const authorizationEndpoint = 'https://auth.mercadopago.com.br/authorization';
const mercadoPagoApi = 'https://api.mercadopago.com';
const oauthStateLifetimeMs = 10 * 60_000;
const paymentIdempotencyPrefix = 'kelpy-store-order';
const storeApplicationFeeCents = 50;

function jsonResponse(json: JsonResponse, body: unknown, status = 200): Response {
  const result = json(body, status);
  result.headers.set('Cache-Control', 'private, no-store');
  return result;
}

function htmlResponse(
  title: string,
  message: string,
  status: number,
  storeId?: string,
): Response {
  return mercadoPagoOAuthCallbackPage({ title, message, status, storeId });
}

function isOAuthConfigured(env: StoreMercadoPagoEnvironment): boolean {
  return Boolean(
    env.MERCADOPAGO_CLIENT_ID?.trim() &&
      env.MERCADOPAGO_CLIENT_SECRET?.trim() &&
      env.MERCADOPAGO_REDIRECT_URI?.trim() &&
      /^[a-f\d]{64}$/i.test(env.MERCADOPAGO_ENCRYPTION_KEY?.trim() ?? ''),
  );
}

function decodeHex(value: string): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(value.length / 2);
  for (let index = 0; index < bytes.length; index += 1) {
    bytes[index] = Number.parseInt(value.slice(index * 2, index * 2 + 2), 16);
  }
  return bytes;
}

function toBase64Url(value: Uint8Array): string {
  let binary = '';
  for (const byte of value) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function fromBase64Url(value: string): Uint8Array<ArrayBuffer> {
  const normalized = value.replace(/-/g, '+').replace(/_/g, '/') +
    '='.repeat((4 - (value.length % 4)) % 4);
  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

async function encryptionKey(env: StoreMercadoPagoEnvironment) {
  const key = env.MERCADOPAGO_ENCRYPTION_KEY?.trim() ?? '';
  if (!/^[a-f\d]{64}$/i.test(key)) {
    throw new Error('A chave de criptografia Mercado Pago não está configurada.');
  }
  return crypto.subtle.importKey('raw', decodeHex(key), 'AES-GCM', false, [
    'encrypt',
    'decrypt',
  ]);
}

async function encryptSecret(
  env: StoreMercadoPagoEnvironment,
  value: string,
): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv },
    await encryptionKey(env),
    new TextEncoder().encode(value),
  );
  return `${toBase64Url(iv)}.${toBase64Url(new Uint8Array(encrypted))}`;
}

async function decryptSecret(
  env: StoreMercadoPagoEnvironment,
  value: string,
): Promise<string> {
  const [encodedIv, encodedCiphertext, extra] = value.split('.');
  if (!encodedIv || !encodedCiphertext || extra !== undefined) {
    throw new Error('Credencial Mercado Pago persistida inválida.');
  }
  const decrypted = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: fromBase64Url(encodedIv) },
    await encryptionKey(env),
    fromBase64Url(encodedCiphertext),
  );
  return new TextDecoder().decode(decrypted);
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(value),
  );
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
}

async function sha256Base64Url(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(value),
  );
  return toBase64Url(new Uint8Array(digest));
}

async function readJsonObject(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const body: unknown = await request.json();
    return body && typeof body === 'object' && !Array.isArray(body)
      ? body as Record<string, unknown>
      : null;
  } catch (error) {
    if (error instanceof SyntaxError) return null;
    throw error;
  }
}

async function managedStore(
  env: StoreMercadoPagoEnvironment,
  userId: string,
  storeId: string,
): Promise<{ id: string; placeId: string } | null> {
  return env.DB.prepare(
    `SELECT s."id",s."placeId"
     FROM "Store" s JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
     WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
  )
    .bind(storeId, userId)
    .first<{ id: string; placeId: string }>();
}

async function startStoreConnection(
  env: StoreMercadoPagoEnvironment,
  storeId: string,
  userId: string,
  json: JsonResponse,
): Promise<Response> {
  if (!isOAuthConfigured(env)) {
    return jsonResponse(
      json,
      { error: 'A conexão Mercado Pago não está configurada no Worker.' },
      503,
    );
  }

  const state = toBase64Url(crypto.getRandomValues(new Uint8Array(32)));
  const verifier = toBase64Url(crypto.getRandomValues(new Uint8Array(48)));
  const stateHash = await sha256Hex(state);
  const challenge = await sha256Base64Url(verifier);
  const now = new Date();
  const expiresAt = new Date(now.getTime() + oauthStateLifetimeMs).toISOString();
  await env.DB.prepare(
    `DELETE FROM "StoreMercadoPagoOAuthState"
     WHERE "expiresAt"<=? OR ("storeId"=? AND "userId"=?)`,
  )
    .bind(now.toISOString(), storeId, userId)
    .run();
  await env.DB.prepare(
    `INSERT INTO "StoreMercadoPagoOAuthState"
      ("stateHash","storeId","userId","codeVerifierEncrypted","expiresAt","createdAt")
     VALUES (?,?,?,?,?,?)`,
  )
    .bind(
      stateHash,
      storeId,
      userId,
      await encryptSecret(env, verifier),
      expiresAt,
      now.toISOString(),
    )
    .run();

  const authorizationUrl = new URL(authorizationEndpoint);
  authorizationUrl.searchParams.set('response_type', 'code');
  authorizationUrl.searchParams.set('client_id', env.MERCADOPAGO_CLIENT_ID!.trim());
  authorizationUrl.searchParams.set('platform_id', 'mp');
  authorizationUrl.searchParams.set('redirect_uri', env.MERCADOPAGO_REDIRECT_URI!.trim());
  authorizationUrl.searchParams.set('state', state);
  authorizationUrl.searchParams.set('code_challenge', challenge);
  authorizationUrl.searchParams.set('code_challenge_method', 'S256');
  return jsonResponse(json, { authorizationUrl: authorizationUrl.toString() });
}

export async function handleStoreMercadoPagoManagementRequest(
  request: Request,
  env: StoreMercadoPagoEnvironment,
  path: string,
  user: StoreMercadoPagoUser,
  json: JsonResponse,
): Promise<Response | null> {
  const match = path.match(
    /^\/provider\/stores\/([^/]+)\/mercadopago(?:\/(connect))?$/,
  );
  if (!match) return null;
  if (user.role !== 'PROVIDER' && user.role !== 'STORE_OWNER') {
    return jsonResponse(json, { error: 'Acesso negado.' }, 403);
  }
  const storeId = decodeURIComponent(match[1]!);
  const store = await managedStore(env, user.id, storeId);
  if (!store) return jsonResponse(json, { error: 'Loja não encontrada.' }, 404);
  const action = match[2] ?? '';

  if (!action && request.method === 'GET') {
    const connection = await env.DB.prepare(
      `SELECT "connectedAt" FROM "StoreMercadoPagoConnection"
       WHERE "storeId"=? LIMIT 1`,
    )
      .bind(store.id)
      .first<{ connectedAt: string }>();
    return jsonResponse(json, {
      configured: isOAuthConfigured(env),
      connected: Boolean(connection),
      connectedAt: connection?.connectedAt ?? null,
    });
  }
  if (action === 'connect' && request.method === 'POST') {
    return startStoreConnection(env, store.id, user.id, json);
  }
  return jsonResponse(json, { error: 'Rota Mercado Pago não encontrada.' }, 404);
}

export async function handleStoreMercadoPagoCallback(
  request: Request,
  env: StoreMercadoPagoEnvironment,
  path: string,
): Promise<Response | null> {
  if (path !== '/payments/mercadopago/store/callback' || request.method !== 'GET') {
    return null;
  }
  if (!isOAuthConfigured(env)) {
    return htmlResponse(
      'Conexão indisponível',
      'A configuração Mercado Pago do servidor está incompleta.',
      503,
    );
  }

  const params = new URL(request.url).searchParams;
  const states = params.getAll('state');
  const codes = params.getAll('code');
  const errors = params.getAll('error');
  const state = states[0] ?? '';
  if (
    states.length !== 1 ||
    !/^[A-Za-z0-9_-]{40,64}$/.test(state) ||
    codes.length > 1 ||
    errors.length > 1
  ) {
    return htmlResponse(
      'Conexão inválida',
      'A resposta de autorização é inválida ou expirou.',
      400,
    );
  }

  const stateHash = await sha256Hex(state);
  const pending = await env.DB.prepare(
    `SELECT "stateHash","storeId","userId","codeVerifierEncrypted","expiresAt"
     FROM "StoreMercadoPagoOAuthState" WHERE "stateHash"=? LIMIT 1`,
  )
    .bind(stateHash)
    .first<{
      stateHash: string;
      storeId: string;
      userId: string;
      codeVerifierEncrypted: string;
      expiresAt: string;
    }>();
  const now = new Date().toISOString();
  if (!pending || pending.expiresAt <= now) {
    if (pending) {
      await env.DB.prepare(
        `DELETE FROM "StoreMercadoPagoOAuthState" WHERE "stateHash"=?`,
      )
        .bind(stateHash)
        .run();
    }
    return htmlResponse(
      'Conexão expirada',
      'Inicie novamente a conexão Mercado Pago pelo painel da loja.',
      400,
      pending?.storeId,
    );
  }

  const consumed = await env.DB.prepare(
    `DELETE FROM "StoreMercadoPagoOAuthState"
     WHERE "stateHash"=? AND "expiresAt">?`,
  )
    .bind(stateHash, now)
    .run();
  if (Number(consumed.meta.changes ?? 0) !== 1) {
    return htmlResponse(
      'Conexão inválida',
      'Esta tentativa de autorização já foi usada.',
      400,
      pending.storeId,
    );
  }
  if (errors[0] || !codes[0] || codes[0].length > 2048) {
    return htmlResponse(
      'Conexão não concluída',
      'A autorização não foi concedida. Você pode tentar novamente pelo painel.',
      400,
      pending.storeId,
    );
  }

  const stillManaged = await env.DB.prepare(
    `SELECT 1 AS "allowed"
     FROM "Store" s JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
     WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
  )
    .bind(pending.storeId, pending.userId)
    .first<{ allowed: number }>();
  if (!stillManaged) {
    return htmlResponse(
      'Acesso revogado',
      'O usuário não administra mais esta loja.',
      403,
      pending.storeId,
    );
  }

  let verifier: string;
  try {
    verifier = await decryptSecret(env, pending.codeVerifierEncrypted);
  } catch (error) {
    console.error('Falha ao validar estado OAuth Mercado Pago', {
      errorName: error instanceof Error ? error.name : 'unknown',
      storeId: pending.storeId,
    });
    return htmlResponse(
      'Falha ao conectar',
      'Não foi possível validar esta autorização. Inicie novamente pelo painel da loja.',
      500,
      pending.storeId,
    );
  }
  let tokenResponse: Response;
  try {
    tokenResponse = await fetch(`${mercadoPagoApi}/oauth/token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        grant_type: 'authorization_code',
        client_id: env.MERCADOPAGO_CLIENT_ID!.trim(),
        client_secret: env.MERCADOPAGO_CLIENT_SECRET!.trim(),
        code: codes[0],
        redirect_uri: env.MERCADOPAGO_REDIRECT_URI!.trim(),
        code_verifier: verifier,
      }),
    });
  } catch (error) {
    console.error('Falha na requisição OAuth Mercado Pago', {
      errorName: error instanceof Error ? error.name : 'unknown',
      storeId: pending.storeId,
    });
    return htmlResponse(
      'Falha ao conectar',
      'Não foi possível concluir a autorização agora. Tente novamente pelo painel da loja.',
      502,
      pending.storeId,
    );
  }
  if (!tokenResponse.ok) {
    console.error('Falha ao trocar código OAuth Mercado Pago', {
      status: tokenResponse.status,
      storeId: pending.storeId,
    });
    return htmlResponse(
      'Falha ao conectar',
      'Não foi possível concluir a autorização. Tente novamente pelo painel da loja.',
      502,
      pending.storeId,
    );
  }

  let token: unknown;
  try {
    token = await tokenResponse.json();
  } catch (error) {
    console.error('Resposta OAuth inválida do Mercado Pago', {
      errorName: error instanceof Error ? error.name : 'unknown',
      storeId: pending.storeId,
    });
    return htmlResponse(
      'Falha ao conectar',
      'O Mercado Pago retornou uma resposta inválida.',
      502,
      pending.storeId,
    );
  }
  if (!token || typeof token !== 'object' || Array.isArray(token)) {
    return htmlResponse(
      'Falha ao conectar',
      'O Mercado Pago retornou uma resposta inválida.',
      502,
      pending.storeId,
    );
  }
  const tokenData = token as Record<string, unknown>;
  if (
    typeof tokenData.access_token !== 'string' ||
    !tokenData.access_token ||
    typeof tokenData.refresh_token !== 'string' ||
    !tokenData.refresh_token ||
    (typeof tokenData.user_id !== 'string' &&
      typeof tokenData.user_id !== 'number') ||
    typeof tokenData.expires_in !== 'number' ||
    !Number.isSafeInteger(tokenData.expires_in) ||
    tokenData.expires_in <= 0
  ) {
    return htmlResponse(
      'Falha ao conectar',
      'O Mercado Pago retornou credenciais inválidas.',
      502,
      pending.storeId,
    );
  }

  const accountId = String(tokenData.user_id);
  const accessTokenEncrypted = await encryptSecret(env, tokenData.access_token);
  const refreshTokenEncrypted = await encryptSecret(env, tokenData.refresh_token);
  const connectedAt = new Date().toISOString();
  const expiresAt = new Date(
    Date.now() + tokenData.expires_in * 1000,
  ).toISOString();
  await env.DB.prepare(
    `INSERT INTO "StoreMercadoPagoConnection"
      ("storeId","accountId","accessTokenEncrypted","refreshTokenEncrypted",
       "publicKey","expiresAt","connectedAt","updatedAt")
     VALUES (?,?,?,?,?,?,?,?)
     ON CONFLICT("storeId") DO UPDATE SET
       "accountId"=excluded."accountId",
       "accessTokenEncrypted"=excluded."accessTokenEncrypted",
       "refreshTokenEncrypted"=excluded."refreshTokenEncrypted",
       "publicKey"=excluded."publicKey",
       "expiresAt"=excluded."expiresAt",
       "connectedAt"=excluded."connectedAt",
       "updatedAt"=excluded."updatedAt"`,
  )
    .bind(
      pending.storeId,
      accountId,
      accessTokenEncrypted,
      refreshTokenEncrypted,
      typeof tokenData.public_key === 'string' ? tokenData.public_key : null,
      expiresAt,
      connectedAt,
      connectedAt,
    )
    .run();
  return htmlResponse(
    'Mercado Pago conectado',
    'A conta da loja foi conectada. O app será reaberto para atualizar o status.',
    200,
    pending.storeId,
  );
}

async function connectionForStore(
  env: StoreMercadoPagoEnvironment,
  storeId: string,
): Promise<StoreConnection | null> {
  return env.DB.prepare(
    `SELECT "storeId","accountId","accessTokenEncrypted",
            "refreshTokenEncrypted","expiresAt","publicKey"
     FROM "StoreMercadoPagoConnection" WHERE "storeId"=? LIMIT 1`,
  )
    .bind(storeId)
    .first<StoreConnection>();
}

async function sellerAccessToken(
  env: StoreMercadoPagoEnvironment,
  connection: StoreConnection,
): Promise<string> {
  const accessToken = await decryptSecret(env, connection.accessTokenEncrypted);
  if (Date.parse(connection.expiresAt) > Date.now() + 60_000) {
    return accessToken;
  }
  if (!isOAuthConfigured(env)) {
    throw new Error('A renovação OAuth Mercado Pago não está configurada.');
  }
  const refreshToken = await decryptSecret(
    env,
    connection.refreshTokenEncrypted,
  );
  const response = await fetch(`${mercadoPagoApi}/oauth/token`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      grant_type: 'refresh_token',
      client_id: env.MERCADOPAGO_CLIENT_ID!.trim(),
      client_secret: env.MERCADOPAGO_CLIENT_SECRET!.trim(),
      refresh_token: refreshToken,
    }),
  });
  if (!response.ok) {
    const latest = await connectionForStore(env, connection.storeId);
    if (latest && latest.refreshTokenEncrypted !== connection.refreshTokenEncrypted) {
      return sellerAccessToken(env, latest);
    }
    console.error('Falha ao renovar token Mercado Pago da loja', {
      status: response.status,
      storeId: connection.storeId,
    });
    throw new Error('A conexão Mercado Pago expirou. Reconecte a conta da loja.');
  }
  const token: unknown = await response.json();
  if (!token || typeof token !== 'object' || Array.isArray(token)) {
    throw new Error('Resposta inválida ao renovar a conexão Mercado Pago.');
  }
  const tokenData = token as Record<string, unknown>;
  if (
    typeof tokenData.access_token !== 'string' ||
    !tokenData.access_token ||
    typeof tokenData.refresh_token !== 'string' ||
    !tokenData.refresh_token ||
    typeof tokenData.expires_in !== 'number' ||
    !Number.isSafeInteger(tokenData.expires_in) ||
    tokenData.expires_in <= 0 ||
    (tokenData.user_id !== undefined &&
      String(tokenData.user_id) !== connection.accountId)
  ) {
    throw new Error('Credenciais renovadas inválidas para a conta Mercado Pago.');
  }

  const newAccessTokenEncrypted = await encryptSecret(env, tokenData.access_token);
  const newRefreshTokenEncrypted = await encryptSecret(env, tokenData.refresh_token);
  const expiresAt = new Date(
    Date.now() + tokenData.expires_in * 1000,
  ).toISOString();
  const update = await env.DB.prepare(
    `UPDATE "StoreMercadoPagoConnection"
     SET "accessTokenEncrypted"=?,"refreshTokenEncrypted"=?,
         "expiresAt"=?,"updatedAt"=?
     WHERE "storeId"=? AND "refreshTokenEncrypted"=?`,
  )
    .bind(
      newAccessTokenEncrypted,
      newRefreshTokenEncrypted,
      expiresAt,
      new Date().toISOString(),
      connection.storeId,
      connection.refreshTokenEncrypted,
    )
    .run();
  if (Number(update.meta.changes ?? 0) === 1) {
    return tokenData.access_token;
  }
  const latest = await connectionForStore(env, connection.storeId);
  if (latest) return sellerAccessToken(env, latest);
  throw new Error('A conexão Mercado Pago da loja não está mais disponível.');
}

function paymentStatus(status: string | undefined): string {
  if (status === 'approved') return 'PAID';
  if (status === 'refunded') return 'REFUNDED';
  if (status === 'charged_back') return 'DISPUTED';
  if (['rejected', 'cancelled', 'canceled'].includes(status ?? '')) {
    return 'FAILED';
  }
  return 'PENDING';
}

export function canCustomerCancelStoreOrder(
  order: CustomerStoreOrderCancellationState,
): boolean {
  return [
    'PENDING',
    'ACCEPTED',
    'PREPARING',
    'READY_FOR_PICKUP',
    'OUT_FOR_DELIVERY',
    'CANCELLATION_PENDING',
  ].includes(order.status);
}

function requiresStoreCancellationApproval(
  order: CustomerStoreOrderCancellationState,
): boolean {
  if (order.status === 'PENDING') return false;
  const pharmacy =
    String(order.storeType ?? '').trim().toLowerCase() === 'pharmacy';
  return !(pharmacy && !order.pickedUp);
}

async function finalizeCustomerStoreOrderCancellation(
  env: StoreMercadoPagoEnvironment,
  orderId: string,
  paymentStatusValue: 'FAILED' | 'REFUNDED' | null,
  notifyUser?: StoreOrderCancellationNotificationHandler,
): Promise<void> {
  const now = new Date().toISOString();
  const pickedUpAssignment = await env.DB.prepare(
    `SELECT "courierId" FROM "StoreDeliveryAssignment"
     WHERE "orderId"=? AND "status"='PICKED_UP' LIMIT 1`,
  )
    .bind(orderId)
    .first<{ courierId: string }>();
  const orderRecipient = await env.DB.prepare(
    `SELECT o."userId",s."name" AS "storeName"
     FROM "StoreOrder" o JOIN "Store" s ON s."id"=o."storeId"
     WHERE o."id"=? LIMIT 1`,
  )
    .bind(orderId)
    .first<{ userId: string; storeName: string }>();
  const statements = [];
  if (paymentStatusValue) {
    statements.push(
      env.DB.prepare(
        `UPDATE "StoreOrderPayment" SET "status"=?,"updatedAt"=?
         WHERE "orderId"=?`,
      ).bind(paymentStatusValue, now, orderId),
    );
    statements.push(
      env.DB.prepare(
        `UPDATE "StoreOrder" SET "paymentStatus"=?,"status"='CANCELLED',
         "cancellationRequestedFromStatus"=NULL,"updatedAt"=?
         WHERE "id"=? AND "status"='CANCELLATION_PENDING'`,
      ).bind(paymentStatusValue, now, orderId),
    );
  } else {
    statements.push(
      env.DB.prepare(
        `UPDATE "StoreOrder" SET "status"='CANCELLED',
         "cancellationRequestedFromStatus"=NULL,"updatedAt"=?
         WHERE "id"=? AND "status"='CANCELLATION_PENDING'`,
      ).bind(now, orderId),
    );
  }
  const orderUpdateIndex = paymentStatusValue ? 1 : 0;
  statements.push(
    env.DB.prepare(
      `UPDATE "StoreDeliveryAssignment" SET "status"='RELEASED',"updatedAt"=?
       WHERE "orderId"=? AND "status" IN ('OFFERED','ASSIGNED','PICKED_UP')
         AND EXISTS (
           SELECT 1 FROM "StoreOrder"
           WHERE "id"=? AND "status"='CANCELLED' AND "updatedAt"=?
         )`,
    ).bind(now, orderId, orderId, now),
  );
  const results = await env.DB.batch(statements);
  const cancelled = Number(results[orderUpdateIndex]?.meta.changes ?? 0) === 1;
  if (cancelled && orderRecipient && notifyUser) {
    try {
      await notifyUser(orderRecipient.userId, {
        type: 'STORE_ORDER_STATUS',
        title: `Pedido ${orderRecipient.storeName}`,
        body: 'O cancelamento do pedido foi confirmado.',
        serviceId: orderId,
        dedupeKey: `STORE_ORDER_STATUS:${orderId}:CANCELLED`,
        metadata: { orderId, status: 'CANCELLED' },
        extraData: { type: 'STORE_ORDER_STATUS', orderId, status: 'CANCELLED' },
      });
    } catch (error) {
      console.error('Não foi possível avisar o cliente sobre o cancelamento', {
        orderId,
        userId: orderRecipient.userId,
        error,
      });
    }
  }
  if (cancelled && pickedUpAssignment && notifyUser) {
    try {
      await notifyUser(pickedUpAssignment.courierId, {
        type: 'STORE_ORDER_CANCELLATION_APPROVED',
        title: 'Cancelamento aprovado pela loja',
        body: 'Combine com a loja a devolução do pedido.',
        serviceId: orderId,
        dedupeKey: `STORE_ORDER_CANCELLATION_APPROVED:${orderId}`,
        metadata: { orderId },
        extraData: { type: 'STORE_ORDER_CANCELLATION_APPROVED', orderId },
      });
    } catch (error) {
      console.error('Não foi possível avisar o entregador sobre o cancelamento', {
        orderId,
        courierId: pickedUpAssignment.courierId,
        error,
      });
    }
  }
}

async function cancelCustomerPixPayment(
  env: StoreMercadoPagoEnvironment,
  orderId: string,
  paymentRecord: StoreOrderCancellationPayment,
  json: JsonResponse,
  notifyUser?: StoreOrderCancellationNotificationHandler,
): Promise<Response> {
  const connection = await connectionForStore(env, paymentRecord.storeId);
  if (!connection) {
    return jsonResponse(
      json,
      { error: 'Não foi possível acessar a conta de pagamento da loja.' },
      503,
    );
  }
  const token = await sellerAccessToken(env, connection);
  const paymentUrl =
    `${mercadoPagoApi}/v1/payments/${encodeURIComponent(paymentRecord.providerPaymentId)}`;
  const paymentResponse = await fetch(paymentUrl, {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!paymentResponse.ok) {
    console.error('Falha ao consultar Pix durante cancelamento do pedido', {
      status: paymentResponse.status,
      orderId,
      paymentId: paymentRecord.providerPaymentId,
    });
    return jsonResponse(
      json,
      { error: 'Não foi possível confirmar o pagamento. Tente novamente.' },
      502,
    );
  }
  const remoteValue: unknown = await paymentResponse.json();
  if (!remoteValue || typeof remoteValue !== 'object' || Array.isArray(remoteValue)) {
    throw new Error('Resposta inválida ao consultar Pix para cancelamento.');
  }
  const remotePayment = remoteValue as MercadoPagoPayment;
  if (
    String(remotePayment.id ?? '') !== paymentRecord.providerPaymentId ||
    remotePayment.external_reference !== orderId ||
    moneyInCents(remotePayment.transaction_amount) !== paymentRecord.amountCents ||
    remotePayment.currency_id !== 'BRL' ||
    String(remotePayment.collector_id ?? '') !== connection.accountId
  ) {
    console.error('Pix consultado não corresponde ao pedido em cancelamento', {
      orderId,
      paymentId: paymentRecord.providerPaymentId,
    });
    return jsonResponse(
      json,
      { error: 'O pagamento não corresponde ao pedido.' },
      409,
    );
  }

  const currentStatus = paymentStatus(remotePayment.status);
  if (currentStatus === 'DISPUTED') {
    return jsonResponse(
      json,
      { error: 'Este pagamento precisa ser analisado pelo suporte.' },
      409,
    );
  }
  if (currentStatus === 'FAILED') {
    await finalizeCustomerStoreOrderCancellation(env, orderId, 'FAILED', notifyUser);
    return jsonResponse(json, { status: 'CANCELLED', paymentStatus: 'FAILED' });
  }
  if (currentStatus === 'REFUNDED') {
    await finalizeCustomerStoreOrderCancellation(env, orderId, 'REFUNDED', notifyUser);
    return jsonResponse(json, { status: 'CANCELLED', paymentStatus: 'REFUNDED' });
  }

  if (currentStatus === 'PAID') {
    const refundResponse = await fetch(`${paymentUrl}/refunds`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        'X-Idempotency-Key': `${paymentRecord.idempotencyKey}-refund`,
      },
      body: JSON.stringify({
        amount: Number((paymentRecord.amountCents / 100).toFixed(2)),
      }),
    });
    if (!refundResponse.ok) {
      console.error('Falha ao solicitar estorno Pix do pedido', {
        status: refundResponse.status,
        orderId,
        paymentId: paymentRecord.providerPaymentId,
      });
      return jsonResponse(
        json,
        { error: 'Não foi possível solicitar o estorno. Tente novamente.' },
        502,
      );
    }
    const refundValue: unknown = await refundResponse.json();
    if (!refundValue || typeof refundValue !== 'object' || Array.isArray(refundValue)) {
      throw new Error('Resposta inválida ao solicitar estorno do Pix.');
    }
    const refund = refundValue as {
      payment_id?: string | number;
      amount?: number;
      status?: string;
    };
    if (
      String(refund.payment_id ?? '') !== paymentRecord.providerPaymentId ||
      moneyInCents(refund.amount) !== paymentRecord.amountCents ||
      !['approved', 'pending'].includes(refund.status ?? '')
    ) {
      console.error('Resposta de estorno Pix não corresponde ao pedido', {
        orderId,
        paymentId: paymentRecord.providerPaymentId,
      });
      return jsonResponse(
        json,
        { error: 'Não foi possível confirmar o estorno do Pix.' },
        502,
      );
    }
    if (refund.status === 'approved') {
      await finalizeCustomerStoreOrderCancellation(env, orderId, 'REFUNDED', notifyUser);
      return jsonResponse(json, { status: 'CANCELLED', paymentStatus: 'REFUNDED' });
    }
    return jsonResponse(
      json,
      { status: 'CANCELLATION_PENDING', paymentStatus: 'PENDING' },
      202,
    );
  }

  const cancelResponse = await fetch(paymentUrl, {
    method: 'PUT',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      'X-Idempotency-Key': `${paymentRecord.idempotencyKey}-cancel`,
    },
    body: JSON.stringify({ status: 'cancelled' }),
  });
  if (!cancelResponse.ok) {
    console.error('Falha ao cancelar Pix pendente do pedido', {
      status: cancelResponse.status,
      orderId,
      paymentId: paymentRecord.providerPaymentId,
    });
    return jsonResponse(
      json,
      { error: 'Não foi possível cancelar o Pix pendente. Tente novamente.' },
      502,
    );
  }
  const cancelValue: unknown = await cancelResponse.json();
  if (!cancelValue || typeof cancelValue !== 'object' || Array.isArray(cancelValue)) {
    throw new Error('Resposta inválida ao cancelar Pix pendente.');
  }
  const cancelledPayment = cancelValue as MercadoPagoPayment;
  if (
    String(cancelledPayment.id ?? '') !== paymentRecord.providerPaymentId ||
    cancelledPayment.external_reference !== orderId ||
    paymentStatus(cancelledPayment.status) !== 'FAILED'
  ) {
    return jsonResponse(
      json,
      { status: 'CANCELLATION_PENDING', paymentStatus: 'PENDING' },
      202,
    );
  }
  await finalizeCustomerStoreOrderCancellation(env, orderId, 'FAILED', notifyUser);
  return jsonResponse(json, { status: 'CANCELLED', paymentStatus: 'FAILED' });
}

export async function handleCustomerStoreOrderCancellation(
  request: Request,
  env: StoreMercadoPagoEnvironment,
  path: string,
  user: StoreMercadoPagoUser,
  json: JsonResponse,
  notifyUser?: StoreOrderCancellationNotificationHandler,
): Promise<Response | null> {
  const match = path.match(/^\/client\/store-orders\/([^/]+)\/cancel$/);
  if (!match) return null;
  if (request.method !== 'POST') {
    return jsonResponse(json, { error: 'Método não permitido.' }, 405);
  }
  if (user.role !== 'CLIENT') {
    return jsonResponse(json, { error: 'Somente clientes podem cancelar pedidos.' }, 403);
  }
  const orderId = decodeURIComponent(match[1]!);
  const order = await env.DB.prepare(
    `SELECT o."id",o."storeId",o."status",o."paymentMethod",o."paymentStatus",
            o."cancellationRequestedFromStatus",
            o."totalCents",s."type" AS "storeType",
            EXISTS(SELECT 1 FROM "StoreDeliveryAssignment" a
                   WHERE a."orderId"=o."id" AND a."status"='PICKED_UP')
              AS "pickedUp"
     FROM "StoreOrder" o
     JOIN "Store" s ON s."id"=o."storeId"
     WHERE o."id"=? AND o."userId"=? LIMIT 1`,
  )
    .bind(orderId, user.id)
    .first<{
      id: string;
      storeId: string;
      status: string;
      paymentMethod: string;
      paymentStatus: string;
      cancellationRequestedFromStatus: string | null;
      totalCents: number;
      storeType: string;
      pickedUp: number;
    }>();
  if (!order) return jsonResponse(json, { error: 'Pedido não encontrado.' }, 404);
  if (order.status === 'CANCELLED') {
    return jsonResponse(json, { status: 'CANCELLED', paymentStatus: order.paymentStatus });
  }
  if (!canCustomerCancelStoreOrder({
    status: order.status,
    storeType: order.storeType,
    paymentMethod: order.paymentMethod,
    pickedUp: Boolean(order.pickedUp),
  })) {
    return jsonResponse(
      json,
      { error: 'Este pedido não pode mais ser cancelado pelo aplicativo.' },
      409,
    );
  }

  if (
    order.status === 'CANCELLATION_PENDING' &&
    order.cancellationRequestedFromStatus
  ) {
    return jsonResponse(
      json,
      {
        status: 'CANCELLATION_PENDING',
        cancellationApprovalRequired: true,
        paymentStatus: order.paymentStatus,
      },
      202,
    );
  }

  const approvalRequired =
    order.status !== 'CANCELLATION_PENDING' &&
    requiresStoreCancellationApproval({
      status: order.status,
      storeType: order.storeType,
      paymentMethod: order.paymentMethod,
      pickedUp: Boolean(order.pickedUp),
    });
  const payment = await env.DB.prepare(
    `SELECT "id","storeId","providerPaymentId","idempotencyKey","amountCents"
     FROM "StoreOrderPayment" WHERE "orderId"=? LIMIT 1`,
  )
    .bind(orderId)
    .first<StoreOrderCancellationPayment>();
  if (!approvalRequired && (
    order.paymentMethod === 'PIX' &&
    order.paymentStatus === 'PENDING' &&
    !payment
  )) {
    return jsonResponse(
      json,
      { error: 'O Pix está sendo iniciado. Aguarde alguns segundos e tente novamente.' },
      409,
    );
  }
  if (!approvalRequired && order.paymentStatus === 'PAID' && (order.paymentMethod !== 'PIX' || !payment)) {
    return jsonResponse(
      json,
      { error: 'Não foi possível iniciar o estorno. Entre em contato com o suporte.' },
      409,
    );
  }
  if (!approvalRequired && order.paymentStatus === 'DISPUTED') {
    return jsonResponse(
      json,
      { error: 'Este pagamento precisa ser analisado pelo suporte.' },
      409,
    );
  }

  if (order.status !== 'CANCELLATION_PENDING') {
    const reservation = await env.DB.prepare(
      `UPDATE "StoreOrder" SET "status"='CANCELLATION_PENDING',
         "cancellationRequestedFromStatus"=?,"updatedAt"=?
       WHERE "id"=? AND "userId"=? AND "status"=?
         AND (?=1 OR NOT EXISTS (
           SELECT 1 FROM "StoreDeliveryAssignment" a
           WHERE a."orderId"="StoreOrder"."id" AND a."status"='PICKED_UP'
         ))`,
    )
      .bind(
        approvalRequired ? order.status : null,
        new Date().toISOString(),
        orderId,
        user.id,
        order.status,
        Number(approvalRequired),
      )
      .run();
    if (Number(reservation.meta.changes ?? 0) !== 1) {
      return jsonResponse(
        json,
        { error: 'O pedido mudou de status. Atualize e tente novamente.' },
        409,
      );
    }
    if (approvalRequired && notifyUser) {
      try {
        const storeAdmins = await env.DB.prepare(
          `SELECT sa."userId" FROM "StoreAdmin" sa
           JOIN "Store" s ON s."placeId"=sa."storeId"
           WHERE s."id"=?`,
        )
          .bind(order.storeId)
          .all<{ userId: string }>();
        await Promise.all(
          (storeAdmins.results ?? []).map(({ userId }) =>
            notifyUser(userId, {
              type: 'STORE_ORDER_CANCELLATION_REQUESTED',
              title: 'Solicitação de cancelamento',
              body: `O cliente solicitou cancelar o pedido ${orderId.slice(0, 8)}.`,
              serviceId: orderId,
              dedupeKey: `STORE_ORDER_CANCELLATION_REQUESTED:${orderId}:${userId}`,
              metadata: { orderId, storeId: order.storeId },
              extraData: {
                type: 'STORE_ORDER_CANCELLATION_REQUESTED',
                orderId,
                storeId: order.storeId,
              },
            }),
          ),
        );
      } catch (error) {
        console.error('Não foi possível avisar a loja sobre o pedido de cancelamento', {
          orderId,
          storeId: order.storeId,
          error,
        });
      }
    }
  }

  if (order.paymentMethod === 'PIX' && payment) {
    return cancelCustomerPixPayment(env, orderId, payment, json, notifyUser);
  }
  if (approvalRequired) {
    return jsonResponse(
      json,
      {
        status: 'CANCELLATION_PENDING',
        cancellationApprovalRequired: true,
        paymentStatus: order.paymentStatus,
      },
      202,
    );
  }
  await finalizeCustomerStoreOrderCancellation(env, orderId, null, notifyUser);
  return jsonResponse(json, { status: 'CANCELLED', paymentStatus: order.paymentStatus });
}

export async function handleStoreOrderCancellationDecision(
  request: Request,
  env: StoreMercadoPagoEnvironment,
  storeId: string,
  orderId: string,
  json: JsonResponse,
  notifyUser?: StoreOrderCancellationNotificationHandler,
): Promise<Response> {
  if (request.method !== 'PATCH') {
    return jsonResponse(json, { error: 'Método não permitido.' }, 405);
  }
  const input = await readJsonObject(request);
  const decision = input?.decision;
  if (decision !== 'APPROVE' && decision !== 'REJECT') {
    return jsonResponse(json, { error: 'Decisão de cancelamento inválida.' }, 400);
  }
  const order = await env.DB.prepare(
    `SELECT "userId","status","paymentMethod","paymentStatus",
            "cancellationRequestedFromStatus"
     FROM "StoreOrder" WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(orderId, storeId)
    .first<{
      userId: string;
      status: string;
      paymentMethod: string;
      paymentStatus: string;
      cancellationRequestedFromStatus: string | null;
    }>();
  if (!order) return jsonResponse(json, { error: 'Pedido não encontrado.' }, 404);
  if (
    order.status !== 'CANCELLATION_PENDING' ||
    !order.cancellationRequestedFromStatus
  ) {
    return jsonResponse(
      json,
      { error: 'Este pedido não aguarda uma decisão de cancelamento da loja.' },
      409,
    );
  }

  if (decision === 'REJECT') {
    const result = await env.DB.prepare(
      `UPDATE "StoreOrder" SET "status"=?,
         "cancellationRequestedFromStatus"=NULL,"updatedAt"=?
       WHERE "id"=? AND "storeId"=? AND "status"='CANCELLATION_PENDING'
         AND "cancellationRequestedFromStatus"=?`,
    )
      .bind(
        order.cancellationRequestedFromStatus,
        new Date().toISOString(),
        orderId,
        storeId,
        order.cancellationRequestedFromStatus,
      )
      .run();
    if (Number(result.meta.changes ?? 0) !== 1) {
      return jsonResponse(json, { error: 'O pedido mudou. Atualize e tente novamente.' }, 409);
    }
    if (notifyUser) {
      try {
        await notifyUser(order.userId, {
          type: 'STORE_ORDER_CANCELLATION_REJECTED',
          title: 'Solicitação de cancelamento recusada',
          body: 'A loja recusou o cancelamento. O pedido seguirá na etapa anterior.',
          serviceId: orderId,
          dedupeKey: `STORE_ORDER_CANCELLATION_REJECTED:${orderId}`,
          metadata: { orderId, storeId },
          extraData: { type: 'STORE_ORDER_CANCELLATION_REJECTED', orderId, storeId },
        });
      } catch (error) {
        console.error('Não foi possível avisar o cliente sobre a recusa', {
          orderId,
          userId: order.userId,
          error,
        });
      }
    }
    return jsonResponse(json, {
      id: orderId,
      status: order.cancellationRequestedFromStatus,
      cancellationDecision: 'REJECTED',
    });
  }

  const payment = await env.DB.prepare(
    `SELECT "id","storeId","providerPaymentId","idempotencyKey","amountCents"
     FROM "StoreOrderPayment" WHERE "orderId"=? LIMIT 1`,
  )
    .bind(orderId)
    .first<StoreOrderCancellationPayment>();
  if (
    order.paymentMethod === 'PIX' &&
    order.paymentStatus === 'PENDING' &&
    !payment
  ) {
    return jsonResponse(
      json,
      { error: 'O Pix está sendo iniciado. Aguarde e tente novamente.' },
      409,
    );
  }
  if (order.paymentStatus === 'PAID' && (order.paymentMethod !== 'PIX' || !payment)) {
    return jsonResponse(
      json,
      { error: 'Não foi possível iniciar o estorno. Entre em contato com o suporte.' },
      409,
    );
  }
  if (order.paymentStatus === 'DISPUTED') {
    return jsonResponse(
      json,
      { error: 'Este pagamento precisa ser analisado pelo suporte.' },
      409,
    );
  }
  const approved = await env.DB.prepare(
    `UPDATE "StoreOrder" SET "cancellationRequestedFromStatus"=NULL,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "status"='CANCELLATION_PENDING'
       AND "cancellationRequestedFromStatus"=?`,
  )
    .bind(
      new Date().toISOString(),
      orderId,
      storeId,
      order.cancellationRequestedFromStatus,
    )
    .run();
  if (Number(approved.meta.changes ?? 0) !== 1) {
    return jsonResponse(json, { error: 'O pedido mudou. Atualize e tente novamente.' }, 409);
  }
  if (order.paymentMethod === 'PIX' && payment) {
    return cancelCustomerPixPayment(env, orderId, payment, json, notifyUser);
  }
  await finalizeCustomerStoreOrderCancellation(env, orderId, null, notifyUser);
  return jsonResponse(json, {
    id: orderId,
    status: 'CANCELLED',
    cancellationDecision: 'APPROVED',
  });
}

function paymentSummary(
  payment: StoreOrderPaymentSummary | null,
  order: {
    id: string;
    status: string;
    paymentMethod: string;
    paymentStatus: string;
    totalCents: number;
  },
) {
  return {
    id: order.id,
    status: order.status,
    paymentMethod: order.paymentMethod,
    paymentStatus: order.paymentStatus,
    totalCents: order.totalCents,
    pix: payment
      ? {
          qrCode: payment.pixQrCode,
          qrCodeBase64: payment.pixQrCodeBase64,
          ticketUrl: payment.pixTicketUrl,
          expiresAt: payment.expiresAt,
        }
      : null,
  };
}

async function orderPaymentRecord(
  env: StoreMercadoPagoEnvironment,
  orderId: string,
): Promise<StoreOrderPaymentSummary | null> {
  return env.DB.prepare(
    `SELECT "id","status","amountCents","applicationFeeCents",
            "pixQrCode","pixQrCodeBase64","pixTicketUrl","expiresAt","paidAt"
     FROM "StoreOrderPayment" WHERE "orderId"=? LIMIT 1`,
  )
    .bind(orderId)
    .first<StoreOrderPaymentSummary>();
}

async function releasePixInitiation(
  env: StoreMercadoPagoEnvironment,
  orderId: string,
): Promise<void> {
  await env.DB.prepare(
    `UPDATE "StoreOrder" SET "paymentStatus"='UNPAID',"updatedAt"=?
     WHERE "id"=? AND "status"='PENDING' AND "paymentStatus"='PENDING'
       AND NOT EXISTS (
         SELECT 1 FROM "StoreOrderPayment" WHERE "orderId"="StoreOrder"."id"
       )`,
  )
    .bind(new Date().toISOString(), orderId)
    .run();
}

function moneyInCents(value: unknown): number | null {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) {
    return null;
  }
  const cents = Math.round(value * 100);
  return Number.isSafeInteger(cents) ? cents : null;
}

async function createPixPayment(
  env: StoreMercadoPagoEnvironment,
  order: {
    id: string;
    storeId: string;
    storeName: string;
    userId: string;
    userEmail: string | null;
    status: string;
    paymentMethod: string;
    paymentStatus: string;
    totalCents: number;
  },
  json: JsonResponse,
  guestEmail?: string,
): Promise<Response> {
  if (order.paymentMethod !== 'PIX') {
    return jsonResponse(
      json,
      { error: 'Este pedido não foi configurado para pagamento Pix.' },
      409,
    );
  }
  if (order.status !== 'PENDING') {
    return jsonResponse(
      json,
      { error: 'O pagamento Pix só pode ser iniciado antes do processamento da loja.' },
      409,
    );
  }
  if (order.paymentStatus === 'PAID') {
    const existing = await orderPaymentRecord(env, order.id);
    return jsonResponse(json, paymentSummary(existing, order));
  }
  const payerEmail = (guestEmail ?? order.userEmail)?.trim().toLowerCase();
  if (
    !payerEmail ||
    payerEmail.length > 254 ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(payerEmail)
  ) {
    return jsonResponse(
      json,
      {
        error: guestEmail
          ? 'Informe um e-mail válido para receber o comprovante Pix.'
          : 'Cadastre um e-mail válido no perfil antes de pagar por Pix.',
      },
      guestEmail ? 400 : 422,
    );
  }
  if (order.totalCents <= storeApplicationFeeCents) {
    return jsonResponse(
      json,
      { error: 'O total do pedido não cobre a comissão configurada.' },
      422,
    );
  }

  const existing = await orderPaymentRecord(env, order.id);
  if (existing) return jsonResponse(json, paymentSummary(existing, order));
  if (order.paymentStatus === 'PENDING') {
    return jsonResponse(
      json,
      { error: 'O Pix está sendo iniciado. Aguarde alguns segundos e tente novamente.' },
      409,
    );
  }
  const connection = await connectionForStore(env, order.storeId);
  if (!connection) {
    return jsonResponse(
      json,
      { error: 'A loja ainda não conectou a conta Mercado Pago.' },
      409,
    );
  }
  const token = await sellerAccessToken(env, connection);
  const idempotencyKey = `${paymentIdempotencyPrefix}-${order.id}-pix`;
  const baseWebhookUrl = env.MERCADOPAGO_ONLINE_WEBHOOK_URL?.trim();
  if (!baseWebhookUrl) {
    return jsonResponse(
      json,
      { error: 'A URL de notificações do Mercado Pago não está configurada.' },
      503,
    );
  }
  const webhookUrl = new URL(baseWebhookUrl);
  if (webhookUrl.protocol !== 'https:') {
    return jsonResponse(
      json,
      { error: 'A URL de notificações do Mercado Pago precisa usar HTTPS.' },
      503,
    );
  }
  webhookUrl.pathname = '/api/v1/payments/webhooks/mercadopago/stores';
  webhookUrl.search = '';

  const initiation = await env.DB.prepare(
    `UPDATE "StoreOrder" SET "paymentStatus"='PENDING',"updatedAt"=?
     WHERE "id"=? AND "status"='PENDING' AND "paymentMethod"='PIX'
       AND "paymentStatus"='UNPAID'
       AND NOT EXISTS (
         SELECT 1 FROM "StoreOrderPayment" WHERE "orderId"="StoreOrder"."id"
       )`,
  )
    .bind(new Date().toISOString(), order.id)
    .run();
  if (Number(initiation.meta.changes ?? 0) !== 1) {
    return jsonResponse(
      json,
      { error: 'O pedido ou o pagamento mudou. Atualize e tente novamente.' },
      409,
    );
  }

  let response: Response;
  try {
    response = await fetch(`${mercadoPagoApi}/v1/payments`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        'X-Idempotency-Key': idempotencyKey,
      },
      body: JSON.stringify({
        transaction_amount: Number((order.totalCents / 100).toFixed(2)),
        description: `Pedido ${order.storeName}`.slice(0, 255),
        payment_method_id: 'pix',
        payer: { email: payerEmail },
        external_reference: order.id,
        application_fee: Number((storeApplicationFeeCents / 100).toFixed(2)),
        notification_url: webhookUrl.toString(),
      }),
    });
  } catch (error) {
    await releasePixInitiation(env, order.id);
    throw error;
  }
  if (!response.ok) {
    await releasePixInitiation(env, order.id);
    console.error('Falha ao criar pagamento Pix da loja', {
      status: response.status,
      storeId: order.storeId,
      orderId: order.id,
    });
    return jsonResponse(
      json,
      { error: 'Não foi possível iniciar o pagamento Pix. Tente novamente.' },
      502,
    );
  }

  const rawPayment: unknown = await response.json();
  if (!rawPayment || typeof rawPayment !== 'object' || Array.isArray(rawPayment)) {
    await releasePixInitiation(env, order.id);
    return jsonResponse(
      json,
      { error: 'O Mercado Pago retornou um pagamento inválido.' },
      502,
    );
  }
  const payment = rawPayment as MercadoPagoPayment;
  const paymentId = payment.id === undefined ? '' : String(payment.id);
  const amountCents = moneyInCents(payment.transaction_amount);
  const qrData = payment.point_of_interaction?.transaction_data;
  if (
    !paymentId ||
    payment.external_reference !== order.id ||
    amountCents !== order.totalCents ||
    payment.currency_id !== 'BRL' ||
    String(payment.collector_id ?? '') !== connection.accountId ||
    (paymentStatus(payment.status) === 'PENDING' && !qrData?.qr_code)
  ) {
    await releasePixInitiation(env, order.id);
    console.error('Resposta de pagamento Pix não corresponde ao pedido', {
      storeId: order.storeId,
      orderId: order.id,
    });
    return jsonResponse(
      json,
      { error: 'Não foi possível validar o pagamento retornado pelo Mercado Pago.' },
      502,
    );
  }

  const status = paymentStatus(payment.status);
  const now = new Date().toISOString();
  const paymentRecordId = crypto.randomUUID();
  try {
    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO "StoreOrderPayment"
          ("id","orderId","storeId","providerPaymentId","idempotencyKey",
           "amountCents","applicationFeeCents","status","pixQrCode",
           "pixQrCodeBase64","pixTicketUrl","expiresAt","paidAt","createdAt","updatedAt")
         VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
         ON CONFLICT("orderId") DO NOTHING`,
      ).bind(
        paymentRecordId,
        order.id,
        order.storeId,
        paymentId,
        idempotencyKey,
        order.totalCents,
        storeApplicationFeeCents,
        status,
        qrData?.qr_code ?? null,
        qrData?.qr_code_base64 ?? null,
        qrData?.ticket_url ?? null,
        payment.date_of_expiration ?? null,
        status === 'PAID' ? now : null,
        now,
        now,
      ),
      env.DB.prepare(
        `UPDATE "StoreOrder" SET "paymentStatus"=?,"updatedAt"=?
         WHERE "id"=? AND "paymentMethod"='PIX'
           AND "status"='PENDING' AND "paymentStatus"='PENDING'`,
      ).bind(status, now, order.id),
    ]);
  } catch (error) {
    await releasePixInitiation(env, order.id);
    throw error;
  }
  const saved = await orderPaymentRecord(env, order.id);
  if (!saved) throw new Error('O pagamento Pix não foi persistido no pedido.');
  return jsonResponse(
    json,
    paymentSummary(saved, { ...order, paymentStatus: status }),
    201,
  );
}

export async function handleStoreOrderPaymentRequest(
  request: Request,
  env: StoreMercadoPagoEnvironment,
  path: string,
  user: StoreMercadoPagoUser,
  json: JsonResponse,
): Promise<Response | null> {
  const match = path.match(
    /^\/stores\/([^/]+)\/orders\/([^/]+)\/(?:payments\/pix|payment)$/,
  );
  if (!match) return null;
  const slug = decodeURIComponent(match[1]!);
  const orderId = decodeURIComponent(match[2]!);
  if (user.role === 'PUBLIC') {
    if (!env.JWT_SECRET?.trim()) {
      return jsonResponse(json, { error: 'Acesso ao pedido indisponível.' }, 503);
    }
    const token = request.headers.get('X-Dining-Guest-Token')?.trim() ?? '';
    const claims = await verifyDiningGuestOrderToken(env.JWT_SECRET, token);
    if (!claims || claims.orderId !== orderId) {
      return jsonResponse(json, { error: 'Pedido não encontrado.' }, 404);
    }
    const guestOrder = await env.DB.prepare(
      `SELECT o."id",o."storeId",s."name" AS "storeName",o."userId",
              NULL AS "userEmail",o."paymentMethod",o."paymentStatus",
              o."totalCents",o."status"
       FROM "StoreDiningGuestOrder" guest
       JOIN "StoreOrder" o ON o."id"=guest."orderId"
       JOIN "Store" s ON s."id"=o."storeId"
       WHERE s."slug"=? AND o."id"=? AND o."userId"=?
         AND o."orderChannel"='QR' AND o."diningSessionId"=guest."sessionId"
         AND guest."sessionId"=? AND guest."expiresAt"=?
         AND guest."expiresAt">? LIMIT 1`,
    )
      .bind(
        slug,
        orderId,
        DINING_GUEST_USER_ID,
        claims.sessionId,
        claims.expiresAt,
        new Date().toISOString(),
      )
      .first<{
        id: string;
        storeId: string;
        storeName: string;
        userId: string;
        userEmail: string | null;
        paymentMethod: string;
        paymentStatus: string;
        totalCents: number;
        status: string;
      }>();
    if (!guestOrder) {
      return jsonResponse(json, { error: 'Pedido não encontrado.' }, 404);
    }
    if (request.method === 'GET' && path.endsWith('/payment')) {
      const payment = await orderPaymentRecord(env, guestOrder.id);
      return jsonResponse(json, paymentSummary(payment, guestOrder));
    }
    if (request.method === 'POST' && path.endsWith('/payments/pix')) {
      let body: unknown;
      try {
        body = await request.json();
      } catch {
        return jsonResponse(json, { error: 'Corpo JSON inválido.' }, 400);
      }
      const email =
        body && typeof body === 'object' && !Array.isArray(body)
          ? (body as Record<string, unknown>).email
          : null;
      if (typeof email !== 'string') {
        return jsonResponse(
          json,
          { error: 'Informe um e-mail válido para receber o comprovante Pix.' },
          400,
        );
      }
      return createPixPayment(env, guestOrder, json, email);
    }
    return jsonResponse(json, { error: 'Rota de pagamento não encontrada.' }, 404);
  }
  if (user.role !== 'CLIENT') {
    return jsonResponse(json, { error: 'Somente clientes podem acessar este pedido.' }, 403);
  }
  const order = await env.DB.prepare(
    `SELECT o."id",o."storeId",s."name" AS "storeName",o."userId",
            u."email" AS "userEmail",o."paymentMethod",o."paymentStatus",
            o."totalCents",o."status"
     FROM "StoreOrder" o
     JOIN "Store" s ON s."id"=o."storeId"
     JOIN "User" u ON u."id"=o."userId"
     WHERE s."slug"=? AND o."id"=? AND o."userId"=? LIMIT 1`,
  )
    .bind(slug, orderId, user.id)
    .first<{
      id: string;
      storeId: string;
      storeName: string;
      userId: string;
      userEmail: string | null;
      paymentMethod: string;
      paymentStatus: string;
      totalCents: number;
      status: string;
    }>();
  if (!order) {
    return jsonResponse(json, { error: 'Pedido não encontrado.' }, 404);
  }

  if (request.method === 'GET' && path.endsWith('/payment')) {
    const payment = await orderPaymentRecord(env, order.id);
    return jsonResponse(json, paymentSummary(payment, order));
  }
  if (request.method === 'POST' && path.endsWith('/payments/pix')) {
    return createPixPayment(env, order, json);
  }
  return jsonResponse(json, { error: 'Rota de pagamento não encontrada.' }, 404);
}

function decodeHexBytes(value: string): Uint8Array<ArrayBuffer> {
  if (!/^[a-f\d]+$/i.test(value) || value.length % 2 !== 0) {
    return new Uint8Array();
  }
  return decodeHex(value);
}

async function isValidWebhookSignature(
  request: Request,
  env: StoreMercadoPagoEnvironment,
  dataId: string,
): Promise<boolean> {
  const secret = env.MERCADOPAGO_ONLINE_WEBHOOK_SECRET?.trim() ?? '';
  const signature = request.headers.get('x-signature') ?? '';
  const requestId = request.headers.get('x-request-id') ?? '';
  const parts = new Map<string, string>();
  for (const part of signature.split(',')) {
    const [key, value] = part.trim().split('=', 2);
    if (!key || !value || parts.has(key)) return false;
    parts.set(key, value);
  }
  const timestamp = parts.get('ts');
  const supplied = parts.get('v1');
  if (
    !secret ||
    !requestId ||
    !timestamp ||
    !/^\d+$/.test(timestamp) ||
    Math.abs(Date.now() - Number(timestamp) * 1000) > 5 * 60_000 ||
    !supplied ||
    !/^[a-f\d]{64}$/i.test(supplied)
  ) {
    return false;
  }
  const manifest =
    `id:${dataId.toLowerCase()};request-id:${requestId};ts:${timestamp};`;
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['verify'],
  );
  return crypto.subtle.verify(
    { name: 'HMAC', hash: 'SHA-256' },
    key,
    decodeHexBytes(supplied),
    new TextEncoder().encode(manifest),
  );
}

export async function handleStoreOrderPaymentWebhook(
  request: Request,
  env: StoreMercadoPagoEnvironment,
  path: string,
  json: JsonResponse,
  notifyUser?: StoreOrderCancellationNotificationHandler,
): Promise<Response | null> {
  if (path !== '/payments/webhooks/mercadopago/stores' || request.method !== 'POST') {
    return null;
  }
  const payload = await readJsonObject(request);
  if (!payload) return jsonResponse(json, { error: 'Notificação inválida.' }, 400);
  const data = payload.data;
  const dataId = data && typeof data === 'object' && !Array.isArray(data)
    ? String((data as Record<string, unknown>).id ?? '')
    : '';
  const queryIds = new URL(request.url).searchParams.getAll('data.id');
  if (!dataId || queryIds.length > 1) {
    return jsonResponse(json, { error: 'Identificador de pagamento inválido.' }, 400);
  }
  const signedDataId = queryIds[0] ?? dataId;
  if (signedDataId !== dataId || !await isValidWebhookSignature(request, env, dataId)) {
    return jsonResponse(json, { error: 'Assinatura inválida.' }, 401);
  }

  const record = await env.DB.prepare(
    `SELECT p."orderId",p."storeId",p."amountCents",c."accountId"
     FROM "StoreOrderPayment" p
     JOIN "StoreMercadoPagoConnection" c ON c."storeId"=p."storeId"
     WHERE p."providerPaymentId"=? LIMIT 1`,
  )
    .bind(dataId)
    .first<{
      orderId: string;
      storeId: string;
      amountCents: number;
      accountId: string;
    }>();
  if (!record) {
    return jsonResponse(json, { error: 'Pagamento ainda não está associado ao pedido.' }, 503);
  }
  const connection = await connectionForStore(env, record.storeId);
  if (!connection || connection.accountId !== record.accountId) {
    throw new Error('A conta Mercado Pago vinculada ao pagamento não está disponível.');
  }
  const token = await sellerAccessToken(env, connection);
  const paymentResponse = await fetch(
    `${mercadoPagoApi}/v1/payments/${encodeURIComponent(dataId)}`,
    { headers: { Authorization: `Bearer ${token}` } },
  );
  if (!paymentResponse.ok) {
    console.error('Falha ao consultar pagamento notificado pelo Mercado Pago', {
      status: paymentResponse.status,
      storeId: record.storeId,
      paymentId: dataId,
    });
    return jsonResponse(json, { error: 'Não foi possível confirmar o pagamento.' }, 502);
  }
  const remotePayment: unknown = await paymentResponse.json();
  if (!remotePayment || typeof remotePayment !== 'object' || Array.isArray(remotePayment)) {
    throw new Error('Resposta inválida ao consultar pagamento Mercado Pago.');
  }
  const payment = remotePayment as MercadoPagoPayment;
  if (
    String(payment.id ?? '') !== dataId ||
    payment.external_reference !== record.orderId ||
    moneyInCents(payment.transaction_amount) !== Number(record.amountCents) ||
    payment.currency_id !== 'BRL' ||
    String(payment.collector_id ?? '') !== record.accountId
  ) {
    console.error('Notificação Mercado Pago não corresponde ao pedido', {
      storeId: record.storeId,
      orderId: record.orderId,
      paymentId: dataId,
    });
    return jsonResponse(json, { error: 'Pagamento não corresponde ao pedido.' }, 409);
  }

  const status = paymentStatus(payment.status);
  const now = new Date().toISOString();
  const paidAt = status === 'PAID' ? now : null;
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "StoreOrderPayment"
       SET "status"=?,"paidAt"=COALESCE(?,"paidAt"),"updatedAt"=?
       WHERE "providerPaymentId"=?`,
    ).bind(status, paidAt, now, dataId),
    env.DB.prepare(
      `UPDATE "StoreOrder" SET "paymentStatus"=?,"updatedAt"=?
       WHERE "id"=? AND "paymentMethod"='PIX'`,
    ).bind(status, now, record.orderId),
  ]);
  if (status === 'REFUNDED') {
    await finalizeCustomerStoreOrderCancellation(
      env,
      record.orderId,
      'REFUNDED',
      notifyUser,
    );
  }
  return new Response(null, {
    status: 204,
    headers: { 'Cache-Control': 'no-store' },
  });
}
