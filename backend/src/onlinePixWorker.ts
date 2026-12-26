import { mercadoPagoOAuthCallbackPage } from './lib/mercadoPagoOAuthCallbackPage';
import {
  decryptOnlinePixSecret,
  encryptOnlinePixSecret,
  type OnlinePixEnvironment,
  type OnlinePixRecipientType,
} from './lib/onlinePix';

type OnlinePixWorkerEnvironment = OnlinePixEnvironment;
type OnlinePixUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;
type OAuthState = {
  stateHash: string;
  recipientType: OnlinePixRecipientType;
  recipientId: string;
  userId: string;
  codeVerifierEncrypted: string;
  expiresAt: string;
};

const authorizationEndpoint = 'https://auth.mercadopago.com.br/authorization';
const mercadoPagoApi = 'https://api.mercadopago.com';
const oauthStateLifetimeMs = 10 * 60_000;

function jsonResponse(json: JsonResponse, body: unknown, status = 200): Response {
  const response = json(body, status);
  response.headers.set('Cache-Control', 'private, no-store');
  return response;
}

function callbackPage(
  title: string,
  message: string,
  status: number,
  state?: OAuthState,
): Response {
  return mercadoPagoOAuthCallbackPage({
    title,
    message,
    status,
    storeId: state?.recipientType === 'STORE' ? state.recipientId : undefined,
  });
}

function isOAuthConfigured(env: OnlinePixWorkerEnvironment): boolean {
  return Boolean(
    env.MERCADOPAGO_CLIENT_ID?.trim() &&
      env.MERCADOPAGO_CLIENT_SECRET?.trim() &&
      env.MERCADOPAGO_REDIRECT_URI?.trim() &&
      /^[a-f\d]{64}$/i.test(env.MERCADOPAGO_ENCRYPTION_KEY?.trim() ?? ''),
  );
}

function toBase64Url(value: Uint8Array): string {
  let binary = '';
  for (const byte of value) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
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

async function managedStore(
  env: OnlinePixWorkerEnvironment,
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

async function startRecipientConnection(
  env: OnlinePixWorkerEnvironment,
  recipientType: OnlinePixRecipientType,
  recipientId: string,
  userId: string,
  json: JsonResponse,
): Promise<Response> {
  if (!isOAuthConfigured(env)) {
    return jsonResponse(
      json,
      { error: 'A conexão Mercado Pago online não está configurada no Worker.' },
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
    `DELETE FROM "OnlinePixOAuthState"
     WHERE "expiresAt"<=? OR
       ("recipientType"=? AND "recipientId"=? AND "userId"=?)`,
  )
    .bind(now.toISOString(), recipientType, recipientId, userId)
    .run();
  await env.DB.prepare(
    `INSERT INTO "OnlinePixOAuthState"
      ("stateHash","recipientType","recipientId","userId",
       "codeVerifierEncrypted","expiresAt","createdAt")
     VALUES (?,?,?,?,?,?,?)`,
  )
    .bind(
      stateHash,
      recipientType,
      recipientId,
      userId,
      await encryptOnlinePixSecret(
        env,
        verifier,
        `oauth-verifier:${stateHash}`,
      ),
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

async function providerRecipientId(
  env: OnlinePixWorkerEnvironment,
  userId: string,
): Promise<string | null> {
  const provider = await env.DB.prepare(
    `SELECT "id" FROM "Provider" WHERE "userId"=? LIMIT 1`,
  )
    .bind(userId)
    .first<{ id: string }>();
  return provider?.id ?? null;
}

export async function handleOnlinePixManagementRequest(
  request: Request,
  env: OnlinePixWorkerEnvironment,
  path: string,
  user: OnlinePixUser,
  json: JsonResponse,
): Promise<Response | null> {
  const providerMatch = path.match(/^\/provider\/online-pix(?:\/(connect))?$/);
  if (providerMatch) {
    if (user.role !== 'PROVIDER') {
      return jsonResponse(json, { error: 'Acesso negado.' }, 403);
    }
    const providerId = await providerRecipientId(env, user.id);
    if (!providerId) {
      return jsonResponse(json, { error: 'Perfil de motorista não encontrado.' }, 404);
    }
    const action = providerMatch[1] ?? '';
    if (!action && request.method === 'GET') {
      const connection = await env.DB.prepare(
        `SELECT "connectedAt" FROM "OnlinePixRecipientConnection"
         WHERE "recipientType"='PROVIDER' AND "recipientId"=? LIMIT 1`,
      )
        .bind(providerId)
        .first<{ connectedAt: string }>();
      return jsonResponse(json, {
        configured: isOAuthConfigured(env),
        connected: Boolean(connection),
        connectedAt: connection?.connectedAt ?? null,
      });
    }
    if (action === 'connect' && request.method === 'POST') {
      return startRecipientConnection(
        env,
        'PROVIDER',
        providerId,
        user.id,
        json,
      );
    }
    return jsonResponse(json, { error: 'Rota Pix online não encontrada.' }, 404);
  }

  const storeMatch = path.match(
    /^\/provider\/stores\/([^/]+)\/online-pix(?:\/(connect))?$/,
  );
  if (!storeMatch) return null;
  if (user.role !== 'PROVIDER' && user.role !== 'STORE_OWNER') {
    return jsonResponse(json, { error: 'Acesso negado.' }, 403);
  }
  const storeId = storeMatch[1]!;
  const store = await managedStore(env, user.id, storeId);
  if (!store) return jsonResponse(json, { error: 'Loja não encontrada.' }, 404);
  const action = storeMatch[2] ?? '';
  if (!action && request.method === 'GET') {
    const connection = await env.DB.prepare(
      `SELECT "connectedAt" FROM "OnlinePixRecipientConnection"
       WHERE "recipientType"='STORE' AND "recipientId"=? LIMIT 1`,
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
    return startRecipientConnection(
      env,
      'STORE',
      store.id,
      user.id,
      json,
    );
  }
  return jsonResponse(json, { error: 'Rota Pix online não encontrada.' }, 404);
}

async function revalidateOAuthOwner(
  env: OnlinePixWorkerEnvironment,
  state: OAuthState,
): Promise<boolean> {
  if (state.recipientType === 'PROVIDER') {
    const provider = await env.DB.prepare(
      `SELECT 1 AS "allowed" FROM "Provider"
       WHERE "id"=? AND "userId"=? LIMIT 1`,
    )
      .bind(state.recipientId, state.userId)
      .first<{ allowed: number }>();
    return Boolean(provider);
  }
  return Boolean(
    await env.DB.prepare(
      `SELECT 1 AS "allowed"
       FROM "Store" s JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
       WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
    )
      .bind(state.recipientId, state.userId)
      .first<{ allowed: number }>(),
  );
}

export async function handleOnlinePixCallback(
  request: Request,
  env: OnlinePixWorkerEnvironment,
  path: string,
): Promise<Response | null> {
  if (path !== '/payments/mercadopago/store/callback' || request.method !== 'GET') {
    return null;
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
    return null;
  }
  const stateHash = await sha256Hex(state);
  const pending = await env.DB.prepare(
    `SELECT "stateHash","recipientType","recipientId","userId",
            "codeVerifierEncrypted","expiresAt"
     FROM "OnlinePixOAuthState" WHERE "stateHash"=? LIMIT 1`,
  )
    .bind(stateHash)
    .first<OAuthState>();
  if (!pending) return null;
  if (!isOAuthConfigured(env)) {
    return callbackPage(
      'Conexão indisponível',
      'A configuração Mercado Pago do servidor está incompleta.',
      503,
      pending,
    );
  }

  const now = new Date().toISOString();
  if (pending.expiresAt <= now) {
    await env.DB.prepare(
      `DELETE FROM "OnlinePixOAuthState" WHERE "stateHash"=?`,
    )
      .bind(stateHash)
      .run();
    return callbackPage(
      'Conexão expirada',
      'Inicie novamente a conexão Mercado Pago pelo painel.',
      400,
      pending,
    );
  }
  const consumed = await env.DB.prepare(
    `DELETE FROM "OnlinePixOAuthState" WHERE "stateHash"=? AND "expiresAt">?`,
  )
    .bind(stateHash, now)
    .run();
  if (Number(consumed.meta.changes ?? 0) !== 1) {
    return callbackPage(
      'Conexão inválida',
      'Esta tentativa de autorização já foi usada.',
      400,
      pending,
    );
  }
  if (errors[0] || !codes[0] || codes[0].length > 2048) {
    return callbackPage(
      'Conexão não concluída',
      'A autorização não foi concedida. Você pode tentar novamente.',
      400,
      pending,
    );
  }
  if (!(await revalidateOAuthOwner(env, pending))) {
    return callbackPage(
      'Acesso revogado',
      'O usuário não administra mais este recebedor.',
      403,
      pending,
    );
  }

  let verifier: string;
  try {
    verifier = await decryptOnlinePixSecret(
      env,
      pending.codeVerifierEncrypted,
      `oauth-verifier:${stateHash}`,
    );
  } catch (error) {
    console.error('Falha ao validar estado OAuth do módulo Pix online', {
      errorName: error instanceof Error ? error.name : 'unknown',
      recipientType: pending.recipientType,
      recipientId: pending.recipientId,
    });
    return callbackPage(
      'Falha ao conectar',
      'Não foi possível validar esta autorização. Inicie novamente pelo painel.',
      500,
      pending,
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
    console.error('Falha na requisição OAuth do módulo Pix online', {
      errorName: error instanceof Error ? error.name : 'unknown',
      recipientType: pending.recipientType,
      recipientId: pending.recipientId,
    });
    return callbackPage(
      'Falha ao conectar',
      'Não foi possível concluir a autorização agora. Tente novamente.',
      502,
      pending,
    );
  }
  if (!tokenResponse.ok) {
    console.error('Falha ao trocar código OAuth do módulo Pix online', {
      status: tokenResponse.status,
      recipientType: pending.recipientType,
      recipientId: pending.recipientId,
    });
    return callbackPage(
      'Falha ao conectar',
      'Não foi possível concluir a autorização. Tente novamente.',
      502,
      pending,
    );
  }
  let tokenData: unknown;
  try {
    tokenData = await tokenResponse.json();
  } catch (error) {
    console.error('Resposta OAuth inválida do Mercado Pago para Pix online', {
      errorName: error instanceof Error ? error.name : 'unknown',
      recipientType: pending.recipientType,
      recipientId: pending.recipientId,
    });
    return callbackPage(
      'Falha ao conectar',
      'O Mercado Pago retornou uma resposta inválida.',
      502,
      pending,
    );
  }
  if (
    !tokenData ||
    typeof tokenData !== 'object' ||
    Array.isArray(tokenData)
  ) {
    return callbackPage(
      'Falha ao conectar',
      'O Mercado Pago retornou uma resposta inválida.',
      502,
      pending,
    );
  }
  const token = tokenData as Record<string, unknown>;
  if (
    typeof token.access_token !== 'string' ||
    !token.access_token ||
    typeof token.refresh_token !== 'string' ||
    !token.refresh_token ||
    (typeof token.user_id !== 'string' && typeof token.user_id !== 'number') ||
    typeof token.expires_in !== 'number' ||
    !Number.isSafeInteger(token.expires_in) ||
    token.expires_in <= 0
  ) {
    return callbackPage(
      'Falha ao conectar',
      'O Mercado Pago retornou credenciais inválidas.',
      502,
      pending,
    );
  }

  const accountId = String(token.user_id);
  const currentConnection = await env.DB.prepare(
    `SELECT "accountId" FROM "OnlinePixRecipientConnection"
     WHERE "recipientType"=? AND "recipientId"=? LIMIT 1`,
  )
    .bind(pending.recipientType, pending.recipientId)
    .first<{ accountId: string }>();
  if (currentConnection && currentConnection.accountId !== accountId) {
    const pendingPayment = await env.DB.prepare(
      `SELECT 1 AS "pending" FROM "OnlinePixPayment"
       WHERE "recipientType"=? AND "recipientId"=? AND "status" IN ('CREATING','PENDING')
       LIMIT 1`,
    )
      .bind(pending.recipientType, pending.recipientId)
      .first<{ pending: number }>();
    if (pendingPayment) {
      return callbackPage(
        'Conexão não atualizada',
        'Conclua ou aguarde os pagamentos pendentes antes de trocar a conta Mercado Pago.',
        409,
        pending,
      );
    }
  }
  const connectedAt = new Date().toISOString();
  const expiresAt = new Date(
    Date.now() + token.expires_in * 1000,
  ).toISOString();
  await env.DB.prepare(
    `INSERT INTO "OnlinePixRecipientConnection"
      ("recipientType","recipientId","ownerUserId","accountId",
       "accessTokenEncrypted","refreshTokenEncrypted","publicKey",
       "expiresAt","connectedAt","updatedAt")
     VALUES (?,?,?,?,?,?,?,?,?,?)
     ON CONFLICT("recipientType","recipientId") DO UPDATE SET
       "ownerUserId"=excluded."ownerUserId",
       "accountId"=excluded."accountId",
       "accessTokenEncrypted"=excluded."accessTokenEncrypted",
       "refreshTokenEncrypted"=excluded."refreshTokenEncrypted",
       "publicKey"=excluded."publicKey",
       "expiresAt"=excluded."expiresAt",
       "connectedAt"=excluded."connectedAt",
       "updatedAt"=excluded."updatedAt"`,
  )
    .bind(
      pending.recipientType,
      pending.recipientId,
      pending.userId,
      accountId,
      await encryptOnlinePixSecret(
        env,
        token.access_token,
        `recipient:${pending.recipientType}:${pending.recipientId}:access_token`,
      ),
      await encryptOnlinePixSecret(
        env,
        token.refresh_token,
        `recipient:${pending.recipientType}:${pending.recipientId}:refresh_token`,
      ),
      typeof token.public_key === 'string' ? token.public_key : null,
      expiresAt,
      connectedAt,
      connectedAt,
    )
    .run();
  return callbackPage(
    'Mercado Pago conectado',
    'A conta do recebedor foi conectada. O app será reaberto para atualizar o status.',
    200,
    pending,
  );
}
