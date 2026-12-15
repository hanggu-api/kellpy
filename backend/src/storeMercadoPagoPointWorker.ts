import type { D1Database } from "@cloudflare/workers-types";
import { mercadoPagoOAuthCallbackPage } from "./lib/mercadoPagoOAuthCallbackPage";
import {
  MercadoPagoOrder,
  paymentStatusFromOrder,
} from "./lib/mercadoPagoOrders";
import {
  isValidPointChargeAmount,
  isValidStandalonePointChargeAmount,
  POINT_MARKETPLACE_FEE_CENTS,
  type PointTender,
  isPointTender,
} from "./lib/mercadoPagoPointOrder";
import { createPointPaymentOrder as createMercadoPagoPointOrder } from "./lib/paymentProcessor";
import {
  persistPointPayment,
  normalizePointPaymentStatus,
  pointPaymentOrderStatement,
  pointPaymentStatusStatement,
} from "./lib/pointPaymentLedger";
import { mercadoPagoSignatureManifest } from "./lib/mercadoPagoSignature";

type StoreMercadoPagoPointEnvironment = {
  DB: D1Database;
  MERCADOPAGO_POINT_CLIENT_ID?: string;
  MERCADOPAGO_POINT_CLIENT_SECRET?: string;
  MERCADOPAGO_POINT_REDIRECT_URI?: string;
  MERCADOPAGO_POINT_WEBHOOK_SECRET?: string;
  MERCADOPAGO_POINT_ENVIRONMENT?: string;
  MERCADOPAGO_POINT_VERBOSE_LOGS?: string;
  MERCADOPAGO_ENCRYPTION_KEY?: string;
};

type StoreMercadoPagoPointUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;
type PointCredentials = {
  accessToken: string;
  refreshToken: string;
  expiresAt: string;
};
type StorePointConnection = {
  storeId: string;
  accountId: string;
  credentialsEncrypted: string;
  deviceId: string | null;
  connectedAt: string;
  updatedAt: string;
};
export type StorePointAccessContext = {
  accessToken: string;
  destinationAccountId: string;
  terminalId: string;
};
type StorePointPayment = {
  orderId: string;
  storeId: string;
  providerOrderId: string | null;
  idempotencyKey: string;
  amountCents: number;
  applicationFeeCents: number;
  pointTender: PointTender;
  payerId: string | null;
  status: string;
  paidAt: string | null;
  createdAt: string;
  updatedAt: string;
};
type StoreStandalonePointCharge = {
  id: string;
  storeId: string;
  providerOrderId: string | null;
  idempotencyKey: string;
  amountCents: number;
  pointTender: PointTender;
  description: string | null;
  status: string;
  paidAt: string | null;
  createdAt: string;
  updatedAt: string;
};
type StorePointDevice = {
  id: string;
  operatingMode: string | null;
  storeId: string | null;
  posId: string | null;
  externalPosId: string | null;
};
type CourierStoreOrder = {
  assignmentId: string;
  orderId: string;
  storeId: string;
  payerId: string | null;
  storeName: string;
  assignmentStatus: string;
  orderStatus: string;
  paymentMethod: string;
  paymentStatus: string;
  totalCents: number;
};

const mercadoPagoApi = "https://api.mercadopago.com";
const oauthStateLifetimeMs = 10 * 60_000;
const pointCallbackPath = "/payments/mercadopago-point/provider/callback";
const pointWebhookPath = "/payments/webhooks/mercadopago/point";

function response(
  json: JsonResponse,
  body: unknown,
  status = 200,
): Response {
  const result = json(body, status);
  result.headers.set("Cache-Control", "private, no-store");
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

function isOAuthConfigured(env: StoreMercadoPagoPointEnvironment): boolean {
  return Boolean(
    env.MERCADOPAGO_POINT_CLIENT_ID?.trim() &&
      env.MERCADOPAGO_POINT_CLIENT_SECRET?.trim() &&
      env.MERCADOPAGO_POINT_REDIRECT_URI?.trim() &&
      /^[a-f\d]{64}$/i.test(env.MERCADOPAGO_ENCRYPTION_KEY?.trim() ?? ""),
  );
}

function decodeHex(value: string): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(value.length / 2);
  for (let index = 0; index < bytes.length; index += 1) {
    bytes[index] = Number.parseInt(
      value.slice(index * 2, index * 2 + 2),
      16,
    );
  }
  return bytes;
}

function encodeBase64Url(value: Uint8Array): string {
  let binary = "";
  for (const byte of value) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function decodeBase64Url(value: string): Uint8Array<ArrayBuffer> {
  const normalized =
    value.replace(/-/g, "+").replace(/_/g, "/") +
    "=".repeat((4 - (value.length % 4)) % 4);
  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

async function encryptionKey(env: StoreMercadoPagoPointEnvironment) {
  const key = env.MERCADOPAGO_ENCRYPTION_KEY?.trim() ?? "";
  if (!/^[a-f\d]{64}$/i.test(key)) {
    throw new Error("MERCADOPAGO_POINT_NOT_CONFIGURED");
  }
  return crypto.subtle.importKey("raw", decodeHex(key), "AES-GCM", false, [
    "encrypt",
    "decrypt",
  ]);
}

async function encryptSecret(
  env: StoreMercadoPagoPointEnvironment,
  value: unknown,
): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv },
    await encryptionKey(env),
    new TextEncoder().encode(JSON.stringify(value)),
  );
  return `${encodeBase64Url(iv)}.${encodeBase64Url(new Uint8Array(encrypted))}`;
}

async function decryptSecret(
  env: StoreMercadoPagoPointEnvironment,
  value: string,
): Promise<unknown> {
  const [encodedIv, encodedCiphertext, extra] = value.split(".");
  if (!encodedIv || !encodedCiphertext || extra !== undefined) {
    throw new Error("MERCADOPAGO_POINT_CREDENTIALS_INVALID");
  }
  try {
    const plaintext = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: decodeBase64Url(encodedIv) },
      await encryptionKey(env),
      decodeBase64Url(encodedCiphertext),
    );
    return JSON.parse(new TextDecoder().decode(plaintext)) as unknown;
  } catch {
    throw new Error("MERCADOPAGO_POINT_CREDENTIALS_INVALID");
  }
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

async function sha256Base64Url(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return encodeBase64Url(new Uint8Array(digest));
}

async function readJsonObject(
  request: Request,
): Promise<Record<string, unknown> | null> {
  try {
    const body: unknown = await request.json();
    return body && typeof body === "object" && !Array.isArray(body)
      ? body as Record<string, unknown>
      : null;
  } catch (error) {
    if (error instanceof SyntaxError) return null;
    throw error;
  }
}

async function managedStore(
  env: StoreMercadoPagoPointEnvironment,
  userId: string,
  storeId: string,
): Promise<{ id: string } | null> {
  return env.DB.prepare(
    `SELECT s."id"
     FROM "Store" s JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
     WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
  )
    .bind(storeId, userId)
    .first<{ id: string }>();
}

async function connectionForStore(
  env: StoreMercadoPagoPointEnvironment,
  storeId: string,
): Promise<StorePointConnection | null> {
  return env.DB.prepare(
    `SELECT "storeId","accountId","credentialsEncrypted","deviceId",
            "connectedAt","updatedAt"
     FROM "StoreMercadoPagoPointConnection" WHERE "storeId"=? LIMIT 1`,
  )
    .bind(storeId)
    .first<StorePointConnection>();
}

async function pointCredentials(
  env: StoreMercadoPagoPointEnvironment,
  connection: StorePointConnection,
): Promise<PointCredentials> {
  const parsed = await decryptSecret(env, connection.credentialsEncrypted);
  if (
    typeof parsed !== "object" ||
    parsed === null ||
    !("accessToken" in parsed) ||
    typeof parsed.accessToken !== "string" ||
    parsed.accessToken.length === 0 ||
    !("refreshToken" in parsed) ||
    typeof parsed.refreshToken !== "string" ||
    parsed.refreshToken.length === 0 ||
    !("expiresAt" in parsed) ||
    typeof parsed.expiresAt !== "string"
  ) {
    throw new Error("MERCADOPAGO_POINT_CREDENTIALS_INVALID");
  }
  return {
    accessToken: parsed.accessToken,
    refreshToken: parsed.refreshToken,
    expiresAt: parsed.expiresAt,
  };
}

async function pointAccessToken(
  env: StoreMercadoPagoPointEnvironment,
  connection: StorePointConnection,
): Promise<string> {
  const credentials = await pointCredentials(env, connection);
  const expiresAt = Date.parse(credentials.expiresAt);
  if (Number.isFinite(expiresAt) && expiresAt > Date.now() + 60_000) {
    return credentials.accessToken;
  }

  const clientId = env.MERCADOPAGO_POINT_CLIENT_ID?.trim();
  const clientSecret = env.MERCADOPAGO_POINT_CLIENT_SECRET?.trim();
  if (!clientId || !clientSecret) {
    throw new Error("MERCADOPAGO_POINT_NOT_CONFIGURED");
  }
  const tokenResponse = await pointApiFetch(
    env,
    "POST /oauth/token (refresh)",
    `${mercadoPagoApi}/oauth/token`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        client_id: clientId,
        client_secret: clientSecret,
        grant_type: "refresh_token",
        refresh_token: credentials.refreshToken,
      }),
      signal: AbortSignal.timeout(15_000),
    },
  );
  if (!tokenResponse.ok) {
    throw new Error("MERCADOPAGO_POINT_TOKEN_REFRESH_FAILED");
  }
  const refreshed: unknown = await tokenResponse.json();
  if (
    typeof refreshed !== "object" ||
    refreshed === null ||
    !("access_token" in refreshed) ||
    typeof refreshed.access_token !== "string" ||
    !refreshed.access_token ||
    !("refresh_token" in refreshed) ||
    typeof refreshed.refresh_token !== "string" ||
    !refreshed.refresh_token ||
    !("expires_in" in refreshed) ||
    typeof refreshed.expires_in !== "number" ||
    !Number.isFinite(refreshed.expires_in) ||
    refreshed.expires_in <= 0
  ) {
    throw new Error("MERCADOPAGO_POINT_TOKEN_REFRESH_INVALID");
  }

  const renewedCredentials = {
    accessToken: refreshed.access_token,
    refreshToken: refreshed.refresh_token,
    expiresAt: new Date(Date.now() + refreshed.expires_in * 1000).toISOString(),
  };
  const encrypted = await encryptSecret(env, renewedCredentials);
  const updated = await env.DB.prepare(
    `UPDATE "StoreMercadoPagoPointConnection"
     SET "credentialsEncrypted"=?,"updatedAt"=?
     WHERE "storeId"=? AND "credentialsEncrypted"=?`,
  )
    .bind(
      encrypted,
      new Date().toISOString(),
      connection.storeId,
      connection.credentialsEncrypted,
    )
    .run();
  if (Number(updated.meta.changes ?? 0) === 1) {
    return renewedCredentials.accessToken;
  }
  const latest = await connectionForStore(env, connection.storeId);
  if (!latest) throw new Error("MERCADOPAGO_POINT_STORE_NOT_CONNECTED");
  return (await pointCredentials(env, latest)).accessToken;
}

export async function storePointAccessContext(
  env: StoreMercadoPagoPointEnvironment,
  storeId: string,
): Promise<StorePointAccessContext> {
  const connection = await connectionForStore(env, storeId);
  if (!connection) throw new Error("MERCADOPAGO_POINT_STORE_NOT_CONNECTED");
  if (!connection.deviceId) {
    throw new Error("MERCADOPAGO_POINT_TERMINAL_NOT_CONFIGURED");
  }
  return {
    accessToken: await pointAccessToken(env, connection),
    destinationAccountId: connection.accountId,
    terminalId: connection.deviceId,
  };
}

type MercadoPagoTerminalPayload = {
  id: string;
  operating_mode?: string | null;
  store_id?: string | number | null;
  pos_id?: string | number | null;
  external_pos_id?: string | null;
};

function isMercadoPagoTerminal(
  terminal: unknown,
): terminal is MercadoPagoTerminalPayload {
  return (
    typeof terminal === "object" &&
    terminal !== null &&
    "id" in terminal &&
    typeof terminal.id === "string" &&
    terminal.id.length > 0 &&
    (!("operating_mode" in terminal) ||
      terminal.operating_mode == null ||
      typeof terminal.operating_mode === "string") &&
    (!("store_id" in terminal) ||
      terminal.store_id == null ||
      typeof terminal.store_id === "string" ||
      typeof terminal.store_id === "number") &&
    (!("pos_id" in terminal) ||
      terminal.pos_id == null ||
      typeof terminal.pos_id === "string" ||
      typeof terminal.pos_id === "number") &&
    (!("external_pos_id" in terminal) ||
      terminal.external_pos_id == null ||
      typeof terminal.external_pos_id === "string")
  );
}

function publicPointDevices(payload: unknown): StorePointDevice[] | null {
  if (
    typeof payload !== "object" ||
    payload === null ||
    !("data" in payload) ||
    typeof payload.data !== "object" ||
    payload.data === null ||
    !("terminals" in payload.data) ||
    !Array.isArray(payload.data.terminals) ||
    !payload.data.terminals.every(isMercadoPagoTerminal)
  ) {
    return null;
  }
  return payload.data.terminals.map((device) => ({
    id: device.id,
    operatingMode: device.operating_mode ?? null,
    storeId: device.store_id == null ? null : String(device.store_id),
    posId: device.pos_id == null ? null : String(device.pos_id),
    externalPosId: device.external_pos_id ?? null,
  }));
}

function redactPointDiagnosticValue(value: unknown, key = ""): unknown {
  if (
    /access.?token|refresh.?token|authorization|secret|password|credential|code|verifier|card|cvv|email|phone|identification|document|payer|description/i.test(
      key,
    )
  ) {
    return "[REDACTED]";
  }
  if (typeof value === "string") {
    return value
      .replace(/Bearer\s+\S+/gi, "Bearer [REDACTED]")
      .replace(/\b(?:APP_USR|TEST)-[A-Za-z0-9._-]+/g, "[REDACTED]")
      .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, "[REDACTED_EMAIL]");
  }
  if (Array.isArray(value)) {
    return value.map((item) => redactPointDiagnosticValue(item));
  }
  if (typeof value === "object" && value !== null) {
    return Object.fromEntries(
      Object.entries(value).map(([entryKey, entryValue]) => [
        entryKey,
        redactPointDiagnosticValue(entryValue, entryKey),
      ]),
    );
  }
  return value;
}

function pointDiagnosticString(value: unknown): string {
  const serialized = JSON.stringify(redactPointDiagnosticValue(value)) ?? "null";
  const maxLength = 12_000;
  return serialized.length > maxLength
    ? `${serialized.slice(0, maxLength)}...[truncated]`
    : serialized;
}

async function pointApiFetch(
  env: StoreMercadoPagoPointEnvironment,
  operation: string,
  url: string,
  init: RequestInit = {},
): Promise<Response> {
  const verbose = env.MERCADOPAGO_POINT_VERBOSE_LOGS === "true";
  if (verbose) {
    let requestBody: unknown = null;
    if (typeof init.body === "string") {
      try {
        requestBody = JSON.parse(init.body) as unknown;
      } catch {
        requestBody = "[non-JSON request body]";
      }
    }
    console.info(
      "[Mercado Pago Point]",
      pointDiagnosticString({
        event: "request",
        operation,
        method: init.method ?? "GET",
        url,
        body: requestBody,
      }),
    );
  }

  let response: Response;
  try {
    response = await fetch(url, init);
  } catch (error) {
    if (verbose) {
      console.error(
        "[Mercado Pago Point]",
        pointDiagnosticString({
          event: "network_error",
          operation,
          url,
          errorName: error instanceof Error ? error.name : "UnknownError",
        }),
      );
    }
    throw error;
  }

  if (verbose) {
    const responseText = await response.clone().text();
    let responseBody: unknown = responseText;
    if (responseText.length === 0) {
      responseBody = null;
    } else {
      try {
        responseBody = JSON.parse(responseText) as unknown;
      } catch {
        responseBody = responseText;
      }
    }
    const log = response.ok ? console.info : console.error;
    log(
      "[Mercado Pago Point]",
      pointDiagnosticString({
        event: response.ok ? "response" : "http_error",
        operation,
        url,
        status: response.status,
        statusText: response.statusText,
        requestId: response.headers.get("x-request-id"),
        body: responseBody,
      }),
    );
  }
  return response;
}

async function listPointDevices(
  env: StoreMercadoPagoPointEnvironment,
  accessToken: string,
): Promise<StorePointDevice[]> {
  const deviceResponse = await pointApiFetch(
    env,
    "GET /terminals/v1/list",
    `${mercadoPagoApi}/terminals/v1/list?limit=50&offset=0`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(15_000),
    },
  );
  if (!deviceResponse.ok) {
    throw new Error("MERCADOPAGO_POINT_DEVICE_LIST_FAILED");
  }
  const payload: unknown = await deviceResponse.json();
  const devices = publicPointDevices(payload);
  if (!devices) throw new Error("MERCADOPAGO_POINT_DEVICE_RESPONSE_INVALID");
  return devices;
}

function accessError(
  json: JsonResponse,
  error: unknown,
): Response | null {
  if (!(error instanceof Error)) return null;
  const messages: Record<string, { message: string; status: number }> = {
    MERCADOPAGO_POINT_CREDENTIALS_INVALID: {
      message: "As credenciais Point salvas para esta loja são inválidas.",
      status: 502,
    },
    MERCADOPAGO_POINT_DEVICE_LIST_FAILED: {
      message: "Não foi possível consultar os terminais Point da loja.",
      status: 502,
    },
    MERCADOPAGO_POINT_DEVICE_RESPONSE_INVALID: {
      message: "O Mercado Pago retornou uma lista de terminais inválida.",
      status: 502,
    },
    MERCADOPAGO_POINT_NOT_CONFIGURED: {
      message: "A integração Mercado Pago Point não está configurada.",
      status: 503,
    },
    MERCADOPAGO_POINT_STORE_NOT_CONNECTED: {
      message: "Conecte a conta Mercado Pago da loja antes de continuar.",
      status: 409,
    },
    MERCADOPAGO_POINT_TOKEN_REFRESH_FAILED: {
      message: "Não foi possível renovar a conexão Point da loja.",
      status: 502,
    },
    MERCADOPAGO_POINT_TOKEN_REFRESH_INVALID: {
      message: "O Mercado Pago retornou dados inválidos ao renovar a conexão.",
      status: 502,
    },
  };
  const failure = messages[error.message];
  if (!failure) return null;
  return response(
    json,
    { code: error.message, error: failure.message },
    failure.status,
  );
}

async function hasPendingStorePointPayment(
  env: StoreMercadoPagoPointEnvironment,
  storeId: string,
): Promise<boolean> {
  const payment = await env.DB.prepare(
    `SELECT "orderId" FROM "StoreOrderPointPayment"
     WHERE "storeId"=? AND "status"='PENDING' LIMIT 1`,
  )
    .bind(storeId)
    .first<{ orderId: string }>();
  if (payment) return true;
  const charge = await env.DB.prepare(
    `SELECT "id" FROM "StoreStandalonePointCharge"
     WHERE "storeId"=? AND "status"='PENDING' LIMIT 1`,
  )
    .bind(storeId)
    .first<{ id: string }>();
  return charge !== null;
}

async function hasActivePointOrders(
  env: StoreMercadoPagoPointEnvironment,
  storeId: string,
): Promise<boolean> {
  const order = await env.DB.prepare(
    `SELECT "id" FROM "StoreOrder"
     WHERE "storeId"=? AND "paymentMethod"='CARD_ON_DELIVERY'
       AND "paymentStatus" IN ('UNPAID','PENDING')
       AND "status" NOT IN ('COMPLETED','CANCELLED')
     LIMIT 1`,
  )
    .bind(storeId)
    .first<{ id: string }>();
  return order !== null;
}

async function startStorePointConnection(
  env: StoreMercadoPagoPointEnvironment,
  storeId: string,
  userId: string,
  json: JsonResponse,
): Promise<Response> {
  if (!isOAuthConfigured(env)) {
    return response(
      json,
      { error: "A integração Mercado Pago Point não está configurada no Worker." },
      503,
    );
  }
  if (
    await hasPendingStorePointPayment(env, storeId) ||
    await hasActivePointOrders(env, storeId)
  ) {
    return response(
      json,
      { error: "Conclua os pedidos Point ativos antes de trocar a conta da loja." },
      409,
    );
  }

  const state = encodeBase64Url(crypto.getRandomValues(new Uint8Array(32)));
  const verifier = encodeBase64Url(crypto.getRandomValues(new Uint8Array(48)));
  const stateHash = await sha256Hex(state);
  const challenge = await sha256Base64Url(verifier);
  const now = new Date();
  await env.DB.prepare(
    `DELETE FROM "StoreMercadoPagoPointOAuthState"
     WHERE "expiresAt"<=? OR ("storeId"=? AND "userId"=?)`,
  )
    .bind(now.toISOString(), storeId, userId)
    .run();
  await env.DB.prepare(
    `INSERT INTO "StoreMercadoPagoPointOAuthState"
      ("stateHash","storeId","userId","codeVerifierEncrypted","expiresAt","createdAt")
     VALUES (?,?,?,?,?,?)`,
  )
    .bind(
      stateHash,
      storeId,
      userId,
      await encryptSecret(env, verifier),
      new Date(now.getTime() + oauthStateLifetimeMs).toISOString(),
      now.toISOString(),
    )
    .run();

  const authorizationUrl = new URL(
    "https://auth.mercadopago.com.br/authorization",
  );
  authorizationUrl.searchParams.set("response_type", "code");
  authorizationUrl.searchParams.set(
    "client_id",
    env.MERCADOPAGO_POINT_CLIENT_ID!.trim(),
  );
  authorizationUrl.searchParams.set("platform_id", "mp");
  authorizationUrl.searchParams.set(
    "redirect_uri",
    env.MERCADOPAGO_POINT_REDIRECT_URI!.trim(),
  );
  authorizationUrl.searchParams.set("state", state);
  authorizationUrl.searchParams.set("code_challenge", challenge);
  authorizationUrl.searchParams.set("code_challenge_method", "S256");
  return response(json, { authorizationUrl: authorizationUrl.toString() });
}

export async function handleStoreMercadoPagoPointManagementRequest(
  request: Request,
  env: StoreMercadoPagoPointEnvironment,
  path: string,
  user: StoreMercadoPagoPointUser,
  json: JsonResponse,
): Promise<Response | null> {
  const match = path.match(
    /^\/provider\/stores\/([^/]+)\/mercadopago-point(?:\/(connect|disconnect|devices|device\/(?:selection|activation)))?$/,
  );
  if (!match) return null;
  if (user.role !== "PROVIDER" && user.role !== "STORE_OWNER") {
    return response(json, { error: "Acesso negado." }, 403);
  }
  const storeId = decodeURIComponent(match[1]!);
  const store = await managedStore(env, user.id, storeId);
  if (!store) return response(json, { error: "Loja não encontrada." }, 404);
  const action = match[2] ?? "";

  if (!action && request.method === "GET") {
    const connection = await connectionForStore(env, store.id);
    return response(json, {
      configured: isOAuthConfigured(env),
      connected: Boolean(connection),
      connectedAt: connection?.connectedAt ?? null,
      pointDeviceId: connection?.deviceId ?? null,
      pointReady: Boolean(connection?.deviceId),
      applicationFeeCents: POINT_MARKETPLACE_FEE_CENTS,
      environment: env.MERCADOPAGO_POINT_ENVIRONMENT ?? "sandbox",
    });
  }
  if (action === "connect" && request.method === "POST") {
    return startStorePointConnection(env, store.id, user.id, json);
  }
  if (action === "disconnect" && request.method === "POST") {
    const connection = await connectionForStore(env, store.id);
    if (!connection) {
      return response(
        json,
        { error: "Nenhuma conta Point está conectada a esta loja." },
        409,
      );
    }
    if (
      await hasPendingStorePointPayment(env, store.id) ||
      await hasActivePointOrders(env, store.id)
    ) {
      return response(
        json,
        { error: "Conclua os pedidos Point ativos antes de desconectar a conta." },
        409,
      );
    }
    await env.DB.batch([
      env.DB.prepare(
        `DELETE FROM "StoreMercadoPagoPointConnection" WHERE "storeId"=?`,
      ).bind(store.id),
      env.DB.prepare(
        `DELETE FROM "StoreMercadoPagoPointOAuthState" WHERE "storeId"=?`,
      ).bind(store.id),
    ]);
    return response(json, { disconnected: true });
  }
  if (action === "devices" && request.method === "GET") {
    const connection = await connectionForStore(env, store.id);
    if (!connection) {
      return response(
        json,
        { error: "Conecte a conta Mercado Pago Point da loja primeiro." },
        409,
      );
    }
    try {
      const accessToken = await pointAccessToken(env, connection);
      return response(json, {
        devices: await listPointDevices(env, accessToken),
        selectedDeviceId: connection.deviceId,
      });
    } catch (error) {
      const failure = accessError(json, error);
      if (failure) return failure;
      throw error;
    }
  }
  if (action === "device/selection" && request.method === "POST") {
    const input = await readJsonObject(request);
    const deviceId =
      typeof input?.deviceId === "string" ? input.deviceId.trim() : "";
    if (deviceId.length === 0 || deviceId.length > 200) {
      return response(json, { error: "Selecione um terminal Point válido." }, 400);
    }
    const connection = await connectionForStore(env, store.id);
    if (!connection) {
      return response(
        json,
        { error: "Conecte a conta Mercado Pago Point da loja primeiro." },
        409,
      );
    }
    if (
      await hasPendingStorePointPayment(env, store.id) ||
      await hasActivePointOrders(env, store.id)
    ) {
      return response(
        json,
        { error: "Conclua os pedidos Point ativos antes de trocar o terminal." },
        409,
      );
    }
    try {
      const accessToken = await pointAccessToken(env, connection);
      const devices = await listPointDevices(env, accessToken);
      if (!devices.some((device) => device.id === deviceId)) {
        return response(
          json,
          {
            code: "POINT_DEVICE_NOT_OWNED",
            error: "O terminal selecionado não pertence à conta da loja.",
          },
          403,
        );
      }
      await env.DB.prepare(
        `UPDATE "StoreMercadoPagoPointConnection" SET "deviceId"=?,"updatedAt"=?
         WHERE "storeId"=?`,
      )
        .bind(deviceId, new Date().toISOString(), store.id)
        .run();
      return response(json, { deviceId });
    } catch (error) {
      const failure = accessError(json, error);
      if (failure) return failure;
      throw error;
    }
  }
  if (action === "device/activation" && request.method === "POST") {
    const input = await readJsonObject(request);
    const deviceId =
      typeof input?.deviceId === "string" ? input.deviceId.trim() : "";
    if (
      deviceId.length === 0 ||
      deviceId.length > 200 ||
      input?.consent !== true
    ) {
      return response(
        json,
        {
          code: "POINT_DEVICE_CONSENT_REQUIRED",
          error: "Confirme a ativação do modo PDV para a maquininha selecionada.",
        },
        400,
      );
    }
    const connection = await connectionForStore(env, store.id);
    if (!connection) {
      return response(
        json,
        { error: "Conecte a conta Mercado Pago Point da loja primeiro." },
        409,
      );
    }
    if (connection.deviceId !== deviceId) {
      return response(
        json,
        {
          code: "POINT_DEVICE_NOT_SELECTED",
          error: "Selecione esta maquininha antes de ativar o modo PDV.",
        },
        409,
      );
    }
    try {
      const accessToken = await pointAccessToken(env, connection);
      const devices = await listPointDevices(env, accessToken);
      const device = devices.find((candidate) => candidate.id === deviceId);
      if (!device) {
        return response(
          json,
          {
            code: "POINT_DEVICE_NOT_OWNED",
            error: "A maquininha selecionada não pertence à conta da loja.",
          },
          403,
        );
      }
      if (device.operatingMode === "PDV") {
        return response(json, {
          deviceId,
          operatingMode: "PDV",
          restartMayBeRequired: false,
        });
      }

      let activation: Response;
      try {
        activation = await pointApiFetch(
          env,
          "PATCH /terminals/v1/setup",
          `${mercadoPagoApi}/terminals/v1/setup`,
          {
            method: "PATCH",
            headers: {
              Authorization: `Bearer ${accessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              terminals: [{ id: deviceId, operating_mode: "PDV" }],
            }),
            signal: AbortSignal.timeout(15_000),
          },
        );
      } catch (error) {
        console.error("Não foi possível ativar o modo PDV da loja", {
          storeId: store.id,
          deviceId,
          errorName: error instanceof Error ? error.name : "UnknownError",
        });
        return response(
          json,
          {
            code: "POINT_DEVICE_ACTIVATION_FAILED",
            error: "Não foi possível ativar o modo PDV da maquininha.",
          },
          502,
        );
      }
      if (!activation.ok) {
        return response(
          json,
          {
            code: "POINT_DEVICE_ACTIVATION_FAILED",
            error: "O Mercado Pago não confirmou a ativação do modo PDV.",
          },
          502,
        );
      }
      let activationPayload: unknown;
      try {
        activationPayload = await activation.json();
      } catch {
        return response(
          json,
          {
            code: "POINT_DEVICE_ACTIVATION_FAILED",
            error: "O Mercado Pago retornou uma confirmação inválida do modo PDV.",
          },
          502,
        );
      }
      if (
        typeof activationPayload !== "object" ||
        activationPayload === null ||
        !("terminals" in activationPayload) ||
        !Array.isArray(activationPayload.terminals) ||
        !activationPayload.terminals.some(
          (terminal) =>
            typeof terminal === "object" &&
            terminal !== null &&
            "id" in terminal &&
            terminal.id === deviceId &&
            "operating_mode" in terminal &&
            terminal.operating_mode === "PDV",
        )
      ) {
        return response(
          json,
          {
            code: "POINT_DEVICE_ACTIVATION_FAILED",
            error: "O Mercado Pago não confirmou a ativação do modo PDV.",
          },
          502,
        );
      }
      const result = response(json, {
        deviceId,
        operatingMode: "PDV",
        restartMayBeRequired: true,
      });
      result.headers.set("Cache-Control", "no-store, private");
      return result;
    } catch (error) {
      const failure = accessError(json, error);
      if (failure) return failure;
      throw error;
    }
  }
  return response(
    json,
    { error: "Rota de configuração Point da loja não encontrada." },
    404,
  );
}

function callbackRedirectPath(
  env: StoreMercadoPagoPointEnvironment,
): string | null {
  try {
    const pathname = new URL(env.MERCADOPAGO_POINT_REDIRECT_URI ?? "").pathname;
    return pathname.replace(/^\/api\/v1(?=\/)/, "");
  } catch {
    return null;
  }
}

export async function handleStoreMercadoPagoPointCallback(
  request: Request,
  env: StoreMercadoPagoPointEnvironment,
  path: string,
): Promise<Response | null> {
  if (
    request.method !== "GET" ||
    path !== (callbackRedirectPath(env) ?? pointCallbackPath)
  ) {
    return null;
  }
  const params = new URL(request.url).searchParams;
  const states = params.getAll("state");
  const state = states[0] ?? "";
  if (states.length !== 1 || !/^[A-Za-z0-9_-]{40,64}$/.test(state)) {
    return null;
  }
  const stateHash = await sha256Hex(state);
  const pending = await env.DB.prepare(
    `SELECT "stateHash","storeId","userId","codeVerifierEncrypted","expiresAt"
     FROM "StoreMercadoPagoPointOAuthState" WHERE "stateHash"=? LIMIT 1`,
  )
    .bind(stateHash)
    .first<{
      stateHash: string;
      storeId: string;
      userId: string;
      codeVerifierEncrypted: string;
      expiresAt: string;
    }>();
  if (!pending) return null;
  if (!isOAuthConfigured(env)) {
    return htmlResponse(
      "Conexão indisponível",
      "A configuração Mercado Pago Point do servidor está incompleta.",
      503,
      pending.storeId,
    );
  }

  const now = new Date().toISOString();
  if (pending.expiresAt <= now) {
    await env.DB.prepare(
      `DELETE FROM "StoreMercadoPagoPointOAuthState" WHERE "stateHash"=?`,
    )
      .bind(stateHash)
      .run();
    return htmlResponse(
      "Conexão expirada",
      "Inicie novamente a conexão Point pelo painel da loja.",
      400,
      pending.storeId,
    );
  }
  const consumed = await env.DB.prepare(
    `DELETE FROM "StoreMercadoPagoPointOAuthState"
     WHERE "stateHash"=? AND "expiresAt">?`,
  )
    .bind(stateHash, now)
    .run();
  if (Number(consumed.meta.changes ?? 0) !== 1) {
    return htmlResponse(
      "Conexão inválida",
      "Esta tentativa de autorização já foi usada.",
      400,
      pending.storeId,
    );
  }
  if (params.get("error") || !params.get("code")) {
    return htmlResponse(
      "Conexão não concluída",
      "A autorização não foi concedida. Tente novamente pelo painel da loja.",
      400,
      pending.storeId,
    );
  }
  const code = params.get("code")!;
  if (code.length > 2048) {
    return htmlResponse(
      "Conexão inválida",
      "A resposta de autorização é inválida.",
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
      "Acesso revogado",
      "O usuário não administra mais esta loja.",
      403,
      pending.storeId,
    );
  }

  let decryptedVerifier: unknown;
  try {
    decryptedVerifier = await decryptSecret(env, pending.codeVerifierEncrypted);
  } catch (error) {
    console.error("Falha ao validar estado OAuth Point da loja", {
      errorName: error instanceof Error ? error.name : "unknown",
      storeId: pending.storeId,
    });
    return htmlResponse(
      "Falha ao conectar",
      "Não foi possível validar esta autorização. Inicie novamente pelo painel da loja.",
      500,
      pending.storeId,
    );
  }
  if (typeof decryptedVerifier !== "string" || decryptedVerifier.length === 0) {
    return htmlResponse(
      "Conexão inválida",
      "Não foi possível validar esta tentativa de autorização.",
      400,
      pending.storeId,
    );
  }
  const verifier = decryptedVerifier;
  let tokenResponse: Response;
  try {
    tokenResponse = await pointApiFetch(
      env,
      "POST /oauth/token (authorization code)",
      `${mercadoPagoApi}/oauth/token`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          grant_type: "authorization_code",
          client_id: env.MERCADOPAGO_POINT_CLIENT_ID!.trim(),
          client_secret: env.MERCADOPAGO_POINT_CLIENT_SECRET!.trim(),
          code,
          redirect_uri: env.MERCADOPAGO_POINT_REDIRECT_URI!.trim(),
          code_verifier: verifier,
          ...(env.MERCADOPAGO_POINT_ENVIRONMENT === "sandbox"
            ? { test_token: true }
            : {}),
        }),
        signal: AbortSignal.timeout(15_000),
      },
    );
  } catch (error) {
    console.error("Falha na requisição OAuth Point da loja", {
      errorName: error instanceof Error ? error.name : "unknown",
      storeId: pending.storeId,
    });
    return htmlResponse(
      "Falha ao conectar",
      "Não foi possível concluir a autorização agora. Tente novamente pelo painel da loja.",
      502,
      pending.storeId,
    );
  }
  if (!tokenResponse.ok) {
    console.error("Falha ao trocar código OAuth Point da loja", {
      status: tokenResponse.status,
      storeId: pending.storeId,
    });
    return htmlResponse(
      "Falha ao conectar",
      "Não foi possível concluir a autorização. Tente novamente pelo painel da loja.",
      502,
      pending.storeId,
    );
  }
  let token: unknown;
  try {
    token = await tokenResponse.json();
  } catch (error) {
    console.error("Resposta OAuth inválida do Mercado Pago Point", {
      errorName: error instanceof Error ? error.name : "unknown",
      storeId: pending.storeId,
    });
    return htmlResponse(
      "Falha ao conectar",
      "O Mercado Pago retornou uma resposta inválida.",
      502,
      pending.storeId,
    );
  }
  if (
    typeof token !== "object" ||
    token === null ||
    !("access_token" in token) ||
    typeof token.access_token !== "string" ||
    !token.access_token ||
    !("refresh_token" in token) ||
    typeof token.refresh_token !== "string" ||
    !token.refresh_token ||
    !("expires_in" in token) ||
    typeof token.expires_in !== "number" ||
    !Number.isFinite(token.expires_in) ||
    token.expires_in <= 0 ||
    !("user_id" in token) ||
    (typeof token.user_id !== "number" && typeof token.user_id !== "string")
  ) {
    return htmlResponse(
      "Falha ao conectar",
      "O Mercado Pago retornou credenciais inválidas.",
      502,
      pending.storeId,
    );
  }
  const accountId = String(token.user_id);
  if (!accountId) {
    return htmlResponse(
      "Falha ao conectar",
      "O Mercado Pago não identificou a conta autorizada.",
      502,
      pending.storeId,
    );
  }
  const connectedAt = new Date().toISOString();
  const credentialsEncrypted = await encryptSecret(env, {
    accessToken: token.access_token,
    refreshToken: token.refresh_token,
    expiresAt: new Date(
      Date.now() + token.expires_in * 1000,
    ).toISOString(),
  });
  await env.DB.prepare(
    `INSERT INTO "StoreMercadoPagoPointConnection"
      ("storeId","accountId","credentialsEncrypted","deviceId","connectedAt","updatedAt")
     VALUES (?,?,?,NULL,?,?)
     ON CONFLICT("storeId") DO UPDATE SET
       "accountId"=excluded."accountId",
       "credentialsEncrypted"=excluded."credentialsEncrypted",
       "deviceId"=NULL,
       "connectedAt"=excluded."connectedAt",
       "updatedAt"=excluded."updatedAt"`,
  )
    .bind(
      pending.storeId,
      accountId,
      credentialsEncrypted,
      connectedAt,
      connectedAt,
    )
    .run();
  return htmlResponse(
    "Conta Point conectada",
    "A conta Mercado Pago da loja foi conectada. O app será reaberto para atualizar o status.",
    200,
    pending.storeId,
  );
}

function pointPaymentStatus(
  order: MercadoPagoOrder,
): "PENDING" | "PAID" | "FAILED" | "REFUNDED" | "DISPUTED" {
  const status = paymentStatusFromOrder(order);
  return status === "AUTHORIZED" ? "PENDING" : status;
}

function orderAmountCents(order: MercadoPagoOrder): number | null {
  const amount = Number(
    order.transactions?.payments?.[0]?.amount ?? order.total_amount,
  );
  if (!Number.isFinite(amount) || amount < 0) return null;
  const cents = Math.round(amount * 100);
  return Number.isSafeInteger(cents) ? cents : null;
}

function mercadoPagoOrderFromPayload(payload: unknown): MercadoPagoOrder | null {
  return payload && typeof payload === "object" && !Array.isArray(payload)
    ? payload as MercadoPagoOrder
    : null;
}

async function pointPaymentRecord(
  env: StoreMercadoPagoPointEnvironment,
  orderId: string,
): Promise<StorePointPayment | null> {
  return env.DB.prepare(
    `SELECT "orderId","storeId","providerOrderId","idempotencyKey",
            "amountCents","applicationFeeCents","pointTender","payerId","status","paidAt",
            "createdAt","updatedAt"
     FROM "StoreOrderPointPayment" WHERE "orderId"=? LIMIT 1`,
  )
    .bind(orderId)
    .first<StorePointPayment>();
}

async function savePointOrderStatus(
  env: StoreMercadoPagoPointEnvironment,
  payment: StorePointPayment,
  order: MercadoPagoOrder,
): Promise<StorePointPayment> {
  const status = pointPaymentStatus(order);
  const amountCents = orderAmountCents(order);
  if (
    !order.id ||
    order.id !== payment.providerOrderId ||
    order.external_reference !== payment.orderId ||
    amountCents !== payment.amountCents
  ) {
    console.error("Integridade da cobrança Point da loja inválida", {
      orderId: payment.orderId,
      providerOrderId: payment.providerOrderId,
    });
    throw new Error("STORE_POINT_ORDER_INTEGRITY_FAILED");
  }
  const now = new Date().toISOString();
  const paidAt = status === "PAID" ? now : null;
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "StoreOrderPointPayment"
       SET "status"=?,"paidAt"=COALESCE(?, "paidAt"),"updatedAt"=?
       WHERE "orderId"=? AND "providerOrderId"=?`,
    ).bind(status, paidAt, now, payment.orderId, payment.providerOrderId),
    env.DB.prepare(
      `UPDATE "StoreOrder" SET "paymentStatus"=?,"updatedAt"=?
       WHERE "id"=? AND "paymentMethod"='CARD_ON_DELIVERY'
         AND "status"='OUT_FOR_DELIVERY'`,
    ).bind(status, now, payment.orderId),
    pointPaymentStatusStatement(env.DB, {
      id: payment.orderId,
      status,
      paidAt,
      updatedAt: now,
    }),
  ]);
  return {
    ...payment,
    status,
    paidAt: paidAt ?? payment.paidAt,
    updatedAt: now,
  };
}

async function refreshPointOrderStatus(
  env: StoreMercadoPagoPointEnvironment,
  payment: StorePointPayment,
  accessToken: string,
  json: JsonResponse,
): Promise<Response> {
  if (!payment.providerOrderId) {
    return response(
      json,
      {
        orderId: payment.orderId,
        paymentStatus: payment.status,
        amountCents: payment.amountCents,
        applicationFeeCents: payment.applicationFeeCents,
        pointTender: payment.pointTender,
      },
    );
  }
  const orderResponse = await pointApiFetch(
    env,
    "GET /v1/orders/{order_id}",
    `${mercadoPagoApi}/v1/orders/${encodeURIComponent(payment.providerOrderId)}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(15_000),
    },
  );
  if (!orderResponse.ok) {
    return response(
      json,
      {
        code: "POINT_ORDER_STATUS_UNAVAILABLE",
        error: "Não foi possível confirmar o pagamento na maquininha.",
      },
      502,
    );
  }
  let order: MercadoPagoOrder | null;
  try {
    order = mercadoPagoOrderFromPayload(await orderResponse.json());
  } catch {
    order = null;
  }
  if (!order) {
    return response(
      json,
      {
        code: "POINT_CHARGE_STATUS_UNAVAILABLE",
        error: "O Mercado Pago retornou um status de cobrança inválido.",
      },
      502,
    );
  }
  let updated: StorePointPayment;
  try {
    updated = await savePointOrderStatus(env, payment, order);
  } catch (error) {
    if (error instanceof Error && error.message === "STORE_POINT_ORDER_INTEGRITY_FAILED") {
      return response(
        json,
        {
          code: "POINT_ORDER_INTEGRITY_FAILED",
          error: "Não foi possível validar o pagamento Point da loja.",
        },
        502,
      );
    }
    throw error;
  }
  return response(json, {
    orderId: updated.orderId,
    pointOrderId: updated.providerOrderId,
    paymentStatus: updated.status,
    amountCents: updated.amountCents,
    applicationFeeCents: updated.applicationFeeCents,
    pointTender: updated.pointTender,
  });
}

async function standalonePointChargeRecord(
  env: StoreMercadoPagoPointEnvironment,
  storeId: string,
  chargeId: string,
): Promise<StoreStandalonePointCharge | null> {
  return env.DB.prepare(
    `SELECT "id","storeId","providerOrderId","idempotencyKey","amountCents","pointTender",
            "description","status","paidAt","createdAt","updatedAt"
     FROM "StoreStandalonePointCharge"
     WHERE "storeId"=? AND "id"=? LIMIT 1`,
  )
    .bind(storeId, chargeId)
    .first<StoreStandalonePointCharge>();
}

async function standalonePointChargeByIdempotencyKey(
  env: StoreMercadoPagoPointEnvironment,
  storeId: string,
  idempotencyKey: string,
): Promise<StoreStandalonePointCharge | null> {
  return env.DB.prepare(
    `SELECT "id","storeId","providerOrderId","idempotencyKey","amountCents","pointTender",
            "description","status","paidAt","createdAt","updatedAt"
     FROM "StoreStandalonePointCharge"
     WHERE "storeId"=? AND "idempotencyKey"=? LIMIT 1`,
  )
    .bind(storeId, idempotencyKey)
    .first<StoreStandalonePointCharge>();
}

async function standalonePointChargeByProviderOrderId(
  env: StoreMercadoPagoPointEnvironment,
  providerOrderId: string,
): Promise<StoreStandalonePointCharge | null> {
  return env.DB.prepare(
    `SELECT "id","storeId","providerOrderId","idempotencyKey","amountCents","pointTender",
            "description","status","paidAt","createdAt","updatedAt"
     FROM "StoreStandalonePointCharge"
     WHERE "providerOrderId"=? LIMIT 1`,
  )
    .bind(providerOrderId)
    .first<StoreStandalonePointCharge>();
}

async function pendingStandalonePointCharge(
  env: StoreMercadoPagoPointEnvironment,
  storeId: string,
): Promise<StoreStandalonePointCharge | null> {
  return env.DB.prepare(
    `SELECT "id","storeId","providerOrderId","idempotencyKey","amountCents","pointTender",
            "description","status","paidAt","createdAt","updatedAt"
     FROM "StoreStandalonePointCharge"
     WHERE "storeId"=? AND "status"='PENDING' LIMIT 1`,
  )
    .bind(storeId)
    .first<StoreStandalonePointCharge>();
}

function standalonePointChargePayload(
  charge: StoreStandalonePointCharge,
): Record<string, unknown> {
  return {
    chargeId: charge.id,
    pointOrderId: charge.providerOrderId,
    paymentStatus: charge.status,
    amountCents: charge.amountCents,
    pointTender: charge.pointTender,
    description: charge.description,
    paidAt: charge.paidAt,
  };
}

function standalonePointChargeResponse(
  json: JsonResponse,
  charge: StoreStandalonePointCharge,
  status = 200,
): Response {
  return response(json, standalonePointChargePayload(charge), status);
}

async function saveStandalonePointChargeStatus(
  env: StoreMercadoPagoPointEnvironment,
  charge: StoreStandalonePointCharge,
  order: MercadoPagoOrder,
): Promise<StoreStandalonePointCharge> {
  const status = pointPaymentStatus(order);
  if (
    !order.id ||
    order.id !== charge.providerOrderId ||
    order.external_reference !== charge.id ||
    orderAmountCents(order) !== charge.amountCents
  ) {
    console.error("Integridade da cobrança avulsa Point da loja inválida", {
      chargeId: charge.id,
      providerOrderId: charge.providerOrderId,
    });
    throw new Error("STORE_STANDALONE_POINT_CHARGE_INTEGRITY_FAILED");
  }
  const now = new Date().toISOString();
  const paidAt = status === "PAID" ? now : null;
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "StoreStandalonePointCharge"
       SET "status"=?,"paidAt"=COALESCE(?, "paidAt"),"updatedAt"=?
       WHERE "id"=? AND "providerOrderId"=?`,
    ).bind(status, paidAt, now, charge.id, charge.providerOrderId),
    pointPaymentStatusStatement(env.DB, {
      id: charge.id,
      status,
      paidAt,
      updatedAt: now,
    }),
  ]);
  return {
    ...charge,
    status,
    paidAt: paidAt ?? charge.paidAt,
    updatedAt: now,
  };
}

async function refreshStandalonePointCharge(
  env: StoreMercadoPagoPointEnvironment,
  charge: StoreStandalonePointCharge,
  accessToken: string,
  json: JsonResponse,
): Promise<Response> {
  if (!charge.providerOrderId) {
    return standalonePointChargeResponse(json, charge);
  }
  let orderResponse: Response;
  try {
    orderResponse = await pointApiFetch(
      env,
      "GET /v1/orders/{order_id}",
      `${mercadoPagoApi}/v1/orders/${encodeURIComponent(charge.providerOrderId)}`,
      {
        headers: { Authorization: `Bearer ${accessToken}` },
        signal: AbortSignal.timeout(15_000),
      },
    );
  } catch (error) {
    console.error("Não foi possível consultar a cobrança avulsa Point da loja", {
      chargeId: charge.id,
      errorName: error instanceof Error ? error.name : "UnknownError",
    });
    return response(
      json,
      {
        code: "POINT_CHARGE_STATUS_UNAVAILABLE",
        error: "Não foi possível confirmar o pagamento na maquininha.",
      },
      502,
    );
  }
  if (!orderResponse.ok) {
    return response(
      json,
      {
        code: "POINT_CHARGE_STATUS_UNAVAILABLE",
        error: "Não foi possível confirmar o pagamento na maquininha.",
      },
      502,
    );
  }
  const order = await orderResponse.json() as MercadoPagoOrder;
  try {
    const updated = await saveStandalonePointChargeStatus(env, charge, order);
    return standalonePointChargeResponse(json, updated);
  } catch (error) {
    if (
      error instanceof Error &&
      error.message === "STORE_STANDALONE_POINT_CHARGE_INTEGRITY_FAILED"
    ) {
      return response(
        json,
        {
          code: "POINT_CHARGE_INTEGRITY_FAILED",
          error: "Não foi possível validar a cobrança Point da loja.",
        },
        502,
      );
    }
    throw error;
  }
}

async function createStandalonePointChargeOrder(
  env: StoreMercadoPagoPointEnvironment,
  charge: StoreStandalonePointCharge,
  connection: StorePointConnection,
  accessToken: string,
  json: JsonResponse,
  created: boolean,
): Promise<Response> {
  if (charge.status !== "PENDING" || charge.providerOrderId) {
    return refreshStandalonePointCharge(env, charge, accessToken, json);
  }
  const terminalId = connection.deviceId;
  if (!terminalId) {
    return response(
      json,
      {
        code: "POINT_TERMINAL_NOT_CONFIGURED",
        error: "A loja ainda não selecionou uma maquininha Point.",
      },
      409,
    );
  }
  try {
    await persistPointPayment(env.DB, {
      id: charge.id,
      ownerType: "STORE",
      ownerId: charge.storeId,
      source: "STANDALONE",
      referenceId: charge.id,
      payerId: null,
      destinationAccountId: connection.accountId,
      terminalId,
      totalAmountCents: charge.amountCents,
      currency: "BRL",
      platformFeeCents: 0,
      receiverAmountCents: charge.amountCents,
      pointTender: charge.pointTender,
      description: charge.description ?? "Cobrança avulsa Kelpy",
      idempotencyScope: `store:${charge.storeId}:standalone`,
      idempotencyKey: charge.idempotencyKey,
      providerIdempotencyKey: `kelpy-store-manual-point-${charge.id}`,
      status: normalizePointPaymentStatus(charge.status),
      providerOrderId: charge.providerOrderId,
      paidAt: charge.paidAt,
      createdAt: charge.createdAt,
      updatedAt: new Date().toISOString(),
    });
  } catch (error) {
    if (error instanceof Error && error.message === "POINT_PAYMENT_TERMINAL_BUSY") {
      return response(
        json,
        {
          code: "POINT_CHARGE_PENDING",
          error: "Já existe uma cobrança pendente nesta maquininha.",
        },
        409,
      );
    }
    throw error;
  }
  let devices: StorePointDevice[];
  try {
    devices = await listPointDevices(env, accessToken);
  } catch (error) {
    const failure = accessError(json, error);
    if (failure) return failure;
    throw error;
  }
  const selectedDevice = devices.find(
    (device) => device.id === terminalId,
  );
  if (!selectedDevice) {
    return response(
      json,
      {
        code: "POINT_TERMINAL_NOT_OWNED",
        error: "O terminal configurado não está mais disponível na conta da loja.",
      },
      409,
    );
  }
  if (selectedDevice.operatingMode !== "PDV") {
    return response(
      json,
      {
        code: "POINT_TERMINAL_NOT_PDV",
        error: "Ative o modo PDV e reinicie a maquininha antes de cobrar.",
      },
      409,
    );
  }

  const pointOrderResult = await createMercadoPagoPointOrder({
    accessToken,
    idempotencyKey: `kelpy-store-manual-point-${charge.id}`,
    fetcher: (url: string, init?: RequestInit) =>
      pointApiFetch(env, "POST /v1/orders", String(url), init),
    intent: {
      source: "STANDALONE",
      referenceId: charge.id,
      destinationAccountId: connection.accountId,
      totalAmountCents: charge.amountCents,
      currency: "BRL",
      pointTender: charge.pointTender,
      allocations: [
        {
          receiverAccountId: connection.accountId,
          amountCents: charge.amountCents,
        },
      ],
    },
    terminalId,
    description: charge.description ?? "Cobrança avulsa Kelpy",
    expiresIn: "PT5M",
  });
  if (pointOrderResult.kind === "uncertain") {
    console.error("Resultado da cobrança avulsa Point da loja incerto", {
      chargeId: charge.id,
      storeId: charge.storeId,
      httpStatus: pointOrderResult.httpStatus,
    });
    return response(
      json,
      {
        code: "POINT_CHARGE_RESULT_UNCERTAIN",
        error: "Não foi possível confirmar a cobrança. Consulte o status antes de tentar novamente.",
        chargeId: charge.id,
      },
      502,
    );
  }
  if (pointOrderResult.kind === "unsupported_split") {
    return response(
      json,
      {
        code: "POINT_MULTI_RECIPIENT_SPLIT_UNSUPPORTED",
        error: "A divisão entre múltiplos recebedores ainda não está configurada para cobranças Point.",
      },
      409,
    );
  }
  if (pointOrderResult.kind === "rejected") {
    const now = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare(
        `UPDATE "StoreStandalonePointCharge"
         SET "status"='FAILED',"updatedAt"=?
         WHERE "id"=? AND "status"='PENDING' AND "providerOrderId" IS NULL`,
      ).bind(now, charge.id),
      pointPaymentStatusStatement(env.DB, {
        id: charge.id,
        status: "FAILED",
        paidAt: null,
        updatedAt: now,
      }),
    ]);
    console.error("Falha ao criar cobrança avulsa Point da loja", {
      status: pointOrderResult.httpStatus,
      requestId: pointOrderResult.requestId,
      diagnostic: pointOrderResult.diagnostic,
      chargeId: charge.id,
      storeId: charge.storeId,
    });
    return response(
      json,
      {
        code: "POINT_CHARGE_REJECTED",
        error: "Não foi possível iniciar a cobrança Point. Consulte o status antes de tentar novamente.",
        chargeId: charge.id,
      },
      502,
    );
  }
  if (pointOrderResult.kind === "invalid_request") {
    throw new Error("Invalid server-created standalone Point payment request");
  }
  if (pointOrderResult.kind === "invalid_response") {
    return response(
      json,
      {
        code: "POINT_CHARGE_RESPONSE_INVALID",
        error: "O Mercado Pago retornou uma cobrança Point inválida.",
        chargeId: charge.id,
      },
      502,
    );
  }
  const pointOrder = pointOrderResult.order;
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "StoreStandalonePointCharge" SET "providerOrderId"=?,"updatedAt"=?
       WHERE "id"=? AND "providerOrderId" IS NULL`,
    ).bind(pointOrder.id, now, charge.id),
    pointPaymentOrderStatement(env.DB, {
      id: charge.id,
      providerOrderId: pointOrder.id,
      status: normalizePointPaymentStatus(pointPaymentStatus(pointOrder)),
      paidAt: pointPaymentStatus(pointOrder) === "PAID" ? now : null,
      updatedAt: now,
    }),
  ]);
  const saved = await saveStandalonePointChargeStatus(
    env,
    { ...charge, providerOrderId: pointOrder.id },
    pointOrder,
  );
  return standalonePointChargeResponse(json, saved, created ? 201 : 200);
}

async function storeOrderForCourier(
  env: StoreMercadoPagoPointEnvironment,
  assignmentId: string,
  courierId: string,
): Promise<CourierStoreOrder | null> {
  return env.DB.prepare(
    `SELECT a."id" AS "assignmentId",a."orderId",a."storeId",
            o."userId" AS "payerId",
            s."name" AS "storeName",a."status" AS "assignmentStatus",
            o."status" AS "orderStatus",o."paymentMethod",o."paymentStatus",
            o."totalCents"
     FROM "StoreDeliveryAssignment" a
     JOIN "StoreOrder" o ON o."id"=a."orderId"
     JOIN "Store" s ON s."id"=a."storeId"
     WHERE a."id"=? AND a."courierId"=? LIMIT 1`,
  )
    .bind(assignmentId, courierId)
    .first<CourierStoreOrder>();
}

async function createPointPaymentOrder(
  env: StoreMercadoPagoPointEnvironment,
  order: CourierStoreOrder,
  connection: StorePointConnection,
  accessToken: string,
  requestedTender: PointTender | null,
  json: JsonResponse,
): Promise<Response> {
  const amountCents = Math.round(Number(order.totalCents));
  const terminalId = connection.deviceId;
  if (!terminalId) {
    return response(
      json,
      {
        code: "POINT_TERMINAL_NOT_CONFIGURED",
        error: "A loja ainda não selecionou uma maquininha Point.",
      },
      409,
    );
  }
  if (!isValidPointChargeAmount(amountCents)) {
    return response(
      json,
      {
        code: "POINT_MARKETPLACE_FEE_EXCEEDS_AMOUNT",
        error: "O total do pedido precisa ser maior que a comissão de R$ 0,50.",
      },
      409,
    );
  }
  const devices = await listPointDevices(env, accessToken);
  const selectedDevice = devices.find(
    (device) => device.id === terminalId,
  );
  if (!selectedDevice) {
    return response(
      json,
      {
        code: "POINT_TERMINAL_NOT_OWNED",
        error: "O terminal configurado não está mais disponível na conta da loja.",
      },
      409,
    );
  }
  if (selectedDevice.operatingMode !== "PDV") {
    return response(
      json,
      {
        code: "POINT_TERMINAL_NOT_PDV",
        error: "Ative o modo PDV e reinicie a maquininha antes de cobrar.",
      },
      409,
    );
  }

  let payment = await pointPaymentRecord(env, order.orderId);
  const pointTender = requestedTender ?? payment?.pointTender ?? "PIX";
  if (payment && payment.amountCents !== amountCents) {
    return response(
      json,
      {
        code: "POINT_IDEMPOTENCY_KEY_REUSED",
        error: "A cobrança Point ativa não corresponde ao total atual do pedido.",
      },
      409,
    );
  }
  if (
    payment?.status === "PENDING" &&
    requestedTender !== null &&
    payment.pointTender !== requestedTender
  ) {
    return response(
      json,
      {
        code: "POINT_PAYMENT_TENDER_CONFLICT",
        error: "A cobrança pendente já foi enviada com outra forma de pagamento.",
      },
      409,
    );
  }
  if (payment?.status === "PAID") {
    return response(json, {
      orderId: payment.orderId,
      pointOrderId: payment.providerOrderId,
      paymentStatus: payment.status,
      amountCents: payment.amountCents,
      applicationFeeCents: payment.applicationFeeCents,
      pointTender: payment.pointTender,
    });
  }
  if (payment?.providerOrderId) {
    return refreshPointOrderStatus(env, payment, accessToken, json);
  }

  const now = new Date().toISOString();
  if (!payment) {
    const idempotencyKey = `kelpy-store-point-${order.orderId}`;
    await env.DB.prepare(
      `INSERT INTO "StoreOrderPointPayment"
        ("orderId","storeId","providerOrderId","idempotencyKey",
         "amountCents","applicationFeeCents","pointTender","payerId",
         "status","paidAt","createdAt","updatedAt")
       VALUES (?,?,NULL,?,?,?,?,?, 'PENDING',NULL,?,?)
       ON CONFLICT("orderId") DO NOTHING`,
    )
      .bind(
        order.orderId,
        order.storeId,
        idempotencyKey,
        amountCents,
        POINT_MARKETPLACE_FEE_CENTS,
        pointTender,
        order.payerId,
        now,
        now,
      )
      .run();
    payment = await pointPaymentRecord(env, order.orderId);
  } else if (payment.status === "FAILED") {
    await env.DB.prepare(
      `UPDATE "StoreOrderPointPayment"
       SET "providerOrderId"=NULL,"idempotencyKey"=?,"amountCents"=?,
           "applicationFeeCents"=?,"pointTender"=?,"payerId"=?,
           "status"='PENDING',"paidAt"=NULL,"updatedAt"=?
       WHERE "orderId"=? AND "status"='FAILED'`,
    )
      .bind(
        `kelpy-store-point-${order.orderId}-${crypto.randomUUID()}`,
        amountCents,
        POINT_MARKETPLACE_FEE_CENTS,
        pointTender,
        order.payerId,
        now,
        order.orderId,
      )
      .run();
    payment = await pointPaymentRecord(env, order.orderId);
  }
  if (!payment) {
    throw new Error("O registro da cobrança Point não foi persistido.");
  }
  if (payment.status !== "PENDING") {
    return response(
      json,
      {
        code: "POINT_ORDER_ALREADY_PROCESSING",
        error: "A cobrança Point já está sendo preparada.",
      },
      409,
    );
  }

  const updatedOrder = await env.DB.prepare(
    `UPDATE "StoreOrder" SET "paymentStatus"='PENDING',"updatedAt"=?
     WHERE "id"=? AND "paymentMethod"='CARD_ON_DELIVERY'
       AND "status"='OUT_FOR_DELIVERY' AND "paymentStatus"<>'PAID'`,
  )
    .bind(now, order.orderId)
    .run();
  if (Number(updatedOrder.meta.changes ?? 0) !== 1) {
    return response(
      json,
      {
        code: "POINT_PAYMENT_NOT_AVAILABLE",
        error: "O pedido mudou e não pode mais receber uma cobrança Point.",
      },
      409,
    );
  }

  try {
    await persistPointPayment(env.DB, {
      id: payment.orderId,
      ownerType: "STORE",
      ownerId: order.storeId,
      source: "DELIVERY",
      referenceId: order.orderId,
      payerId: order.payerId,
      destinationAccountId: connection.accountId,
      terminalId,
      totalAmountCents: amountCents,
      currency: "BRL",
      platformFeeCents: POINT_MARKETPLACE_FEE_CENTS,
      receiverAmountCents: amountCents - POINT_MARKETPLACE_FEE_CENTS,
      pointTender: payment.pointTender,
      description: `Pedido ${order.storeName}`,
      idempotencyScope: `store:${order.storeId}:delivery`,
      idempotencyKey: payment.idempotencyKey,
      providerIdempotencyKey: payment.idempotencyKey,
      status: normalizePointPaymentStatus(payment.status),
      providerOrderId: payment.providerOrderId,
      paidAt: payment.paidAt,
      createdAt: payment.createdAt,
      updatedAt: now,
    });
  } catch (error) {
    if (error instanceof Error && error.message === "POINT_PAYMENT_TERMINAL_BUSY") {
      return response(
        json,
        {
          code: "POINT_CHARGE_PENDING",
          error: "Já existe uma cobrança pendente nesta maquininha.",
        },
        409,
      );
    }
    throw error;
  }
  const pointOrderResult = await createMercadoPagoPointOrder({
    accessToken,
    idempotencyKey: payment.idempotencyKey,
    fetcher: (url: string, init?: RequestInit) =>
      pointApiFetch(env, "POST /v1/orders", String(url), init),
    intent: {
      source: "DELIVERY",
      referenceId: order.orderId,
      payerId: order.payerId ?? undefined,
      destinationAccountId: connection.accountId,
      totalAmountCents: amountCents,
      currency: "BRL",
      pointTender,
      allocations: [
        {
          receiverAccountId: connection.accountId,
          amountCents: amountCents - POINT_MARKETPLACE_FEE_CENTS,
        },
      ],
    },
    terminalId,
    description: `Pedido ${order.storeName}`,
    expiresIn: "PT16M",
  });
  if (pointOrderResult.kind === "uncertain") {
    console.error("Resultado da cobrança Point da loja incerto", {
      orderId: order.orderId,
      httpStatus: pointOrderResult.httpStatus,
    });
    return response(
      json,
      {
        code: "POINT_ORDER_RESULT_UNCERTAIN",
        error: "Não foi possível confirmar a cobrança. Consulte o status antes de tentar novamente.",
      },
      502,
    );
  }
  if (pointOrderResult.kind === "unsupported_split") {
    return response(
      json,
      {
        code: "POINT_MULTI_RECIPIENT_SPLIT_UNSUPPORTED",
        error: "A divisão entre múltiplos recebedores ainda não está configurada para cobranças Point.",
      },
      409,
    );
  }
  if (pointOrderResult.kind === "rejected") {
    await env.DB.batch([
      env.DB.prepare(
        `UPDATE "StoreOrderPointPayment" SET "status"='FAILED',"updatedAt"=?
         WHERE "orderId"=?`,
      ).bind(new Date().toISOString(), order.orderId),
      env.DB.prepare(
        `UPDATE "StoreOrder" SET "paymentStatus"='FAILED',"updatedAt"=?
         WHERE "id"=? AND "paymentMethod"='CARD_ON_DELIVERY'
           AND "status"='OUT_FOR_DELIVERY' AND "paymentStatus"='PENDING'`,
      ).bind(new Date().toISOString(), order.orderId),
      pointPaymentStatusStatement(env.DB, {
        id: payment.orderId,
        status: "FAILED",
        paidAt: null,
        updatedAt: new Date().toISOString(),
      }),
    ]);
    console.error("Falha ao criar cobrança Point da loja", {
      status: pointOrderResult.httpStatus,
      requestId: pointOrderResult.requestId,
      diagnostic: pointOrderResult.diagnostic,
      orderId: order.orderId,
      storeId: order.storeId,
    });
    return response(
      json,
      {
        code: "POINT_ORDER_REJECTED",
        error: "Não foi possível iniciar a cobrança Point. Consulte o status antes de tentar novamente.",
      },
      502,
    );
  }
  if (pointOrderResult.kind === "invalid_request") {
    throw new Error("Invalid server-created delivery Point payment request");
  }
  if (pointOrderResult.kind === "invalid_response") {
    console.error("Resposta da cobrança Point da loja inválida", {
      orderId: order.orderId,
      storeId: order.storeId,
    });
    return response(
      json,
      {
        code: "POINT_ORDER_RESPONSE_INVALID",
        error: "O Mercado Pago retornou uma cobrança Point inválida.",
      },
      502,
    );
  }
  const pointOrder = pointOrderResult.order;

  const createdPayment: StorePointPayment = {
    ...payment,
    providerOrderId: pointOrder.id,
  };
  const orderCreatedAt = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare(
      `UPDATE "StoreOrderPointPayment" SET "providerOrderId"=?
       WHERE "orderId"=? AND "providerOrderId" IS NULL`,
    ).bind(pointOrder.id, order.orderId),
    pointPaymentOrderStatement(env.DB, {
      id: payment.orderId,
      providerOrderId: pointOrder.id,
      status: normalizePointPaymentStatus(pointPaymentStatus(pointOrder)),
      paidAt: pointPaymentStatus(pointOrder) === "PAID" ? orderCreatedAt : null,
      updatedAt: orderCreatedAt,
    }),
  ]);
  const saved = await savePointOrderStatus(
    env,
    createdPayment,
    pointOrder,
  );
  return response(
    json,
    {
      orderId: saved.orderId,
      pointOrderId: pointOrder.id,
      paymentStatus: saved.status,
      amountCents: saved.amountCents,
      applicationFeeCents: saved.applicationFeeCents,
      pointTender: saved.pointTender,
    },
    201,
  );
}

export async function handleStoreOrderPointPaymentRequest(
  request: Request,
  env: StoreMercadoPagoPointEnvironment,
  path: string,
  user: StoreMercadoPagoPointUser,
  json: JsonResponse,
): Promise<Response | null> {
  const match = path.match(
    /^\/delivery-driver\/deliveries\/([^/]+)\/point-payment$/,
  );
  if (!match || request.method !== "POST") return null;
  if (user.role !== "DELIVERY_DRIVER") {
    return response(json, { error: "Acesso negado." }, 403);
  }
  const assignmentId = decodeURIComponent(match[1]!);
  const order = await storeOrderForCourier(env, assignmentId, user.id);
  if (!order) return response(json, { error: "Entrega não encontrada." }, 404);
  if (
    order.assignmentStatus !== "PICKED_UP" ||
    order.orderStatus !== "OUT_FOR_DELIVERY" ||
    order.paymentMethod !== "CARD_ON_DELIVERY"
  ) {
    return response(
      json,
      {
        code: "POINT_PAYMENT_NOT_AVAILABLE",
        error: "O pagamento Point só pode ser cobrado na entrega do pedido.",
      },
      409,
    );
  }
  const input = await readJsonObject(request);
  const tenderInput = input?.pointTender;
  const hasTender = input !== null && "pointTender" in input;
  if (hasTender && !isPointTender(tenderInput)) {
    return response(
      json,
      {
        code: "POINT_PAYMENT_TENDER_INVALID",
        error: "Escolha Pix, débito ou crédito para cobrar na maquininha.",
      },
      400,
    );
  }
  const requestedTender = isPointTender(tenderInput) ? tenderInput : null;
  if (order.paymentStatus === "PAID") {
    const payment = await pointPaymentRecord(env, order.orderId);
    return response(json, {
      orderId: order.orderId,
      pointOrderId: payment?.providerOrderId ?? null,
      paymentStatus: "PAID",
      amountCents: order.totalCents,
      applicationFeeCents: POINT_MARKETPLACE_FEE_CENTS,
      pointTender: payment?.pointTender ?? "PIX",
    });
  }

  const connection = await connectionForStore(env, order.storeId);
  if (!connection) {
    return response(
      json,
      {
        code: "POINT_STORE_NOT_CONNECTED",
        error: "A loja ainda não conectou a conta Mercado Pago Point.",
      },
      409,
    );
  }
  if (!connection.deviceId) {
    return response(
      json,
      {
        code: "POINT_TERMINAL_NOT_CONFIGURED",
        error: "A loja ainda não selecionou uma maquininha Point.",
      },
      409,
    );
  }
  try {
    const accessToken = await pointAccessToken(env, connection);
    return await createPointPaymentOrder(
      env,
      order,
      connection,
      accessToken,
      requestedTender,
      json,
    );
  } catch (error) {
    const failure = accessError(json, error);
    if (failure) return failure;
    throw error;
  }
}

export async function handleStoreStandalonePointChargeRequest(
  request: Request,
  env: StoreMercadoPagoPointEnvironment,
  path: string,
  user: StoreMercadoPagoPointUser,
  json: JsonResponse,
): Promise<Response | null> {
  const match = path.match(
    /^\/provider\/stores\/([^/]+)\/mercadopago-point\/charges(?:\/([^/]+))?$/,
  );
  if (!match) return null;
  if (user.role !== "PROVIDER" && user.role !== "STORE_OWNER") {
    return response(json, { error: "Acesso negado." }, 403);
  }
  const storeId = decodeURIComponent(match[1]!);
  if (!(await managedStore(env, user.id, storeId))) {
    return response(json, { error: "Loja não encontrada." }, 404);
  }

  const chargeId = match[2] ? decodeURIComponent(match[2]) : null;
  if (request.method === "GET" && !chargeId) {
    const charge = await pendingStandalonePointCharge(env, storeId);
    return response(json, {
      charge: charge ? standalonePointChargePayload(charge) : null,
    });
  }
  if (request.method === "GET" && chargeId) {
    const charge = await standalonePointChargeRecord(env, storeId, chargeId);
    if (!charge) return response(json, { error: "Cobrança não encontrada." }, 404);
    if (charge.status !== "PENDING" || !charge.providerOrderId) {
      return standalonePointChargeResponse(json, charge);
    }
    const connection = await connectionForStore(env, storeId);
    if (!connection) {
      return response(
        json,
        {
          code: "POINT_STORE_NOT_CONNECTED",
          error: "A conta Mercado Pago da loja não está conectada.",
        },
        409,
      );
    }
    try {
      const accessToken = await pointAccessToken(env, connection);
      return await refreshStandalonePointCharge(
        env,
        charge,
        accessToken,
        json,
      );
    } catch (error) {
      const failure = accessError(json, error);
      if (failure) return failure;
      throw error;
    }
  }

  if (request.method !== "POST" || chargeId) {
    return response(
      json,
      { error: "Método não permitido para cobranças Point avulsas." },
      405,
    );
  }
  const input = await readJsonObject(request);
  const amountCents = input?.amountCents;
  if (
    typeof amountCents !== "number" ||
    !isValidStandalonePointChargeAmount(amountCents)
  ) {
    return response(
      json,
      {
        code: "POINT_CHARGE_AMOUNT_INVALID",
        error: "Informe um valor entre R$ 0,01 e R$ 100.000,00.",
      },
      400,
    );
  }
  const pointTender = input?.pointTender === undefined ? "PIX" : input.pointTender;
  if (!isPointTender(pointTender)) {
    return response(
      json,
      {
        code: "POINT_PAYMENT_TENDER_INVALID",
        error: "Selecione Pix, débito ou crédito.",
      },
      400,
    );
  }
  const idempotencyKey = request.headers.get("Idempotency-Key")?.trim() ?? "";
  if (!/^[A-Za-z0-9._:-]{16,128}$/.test(idempotencyKey)) {
    return response(
      json,
      {
        code: "POINT_CHARGE_IDEMPOTENCY_KEY_INVALID",
        error: "Não foi possível identificar esta tentativa de cobrança.",
      },
      400,
    );
  }
  if (
    input &&
    "description" in input &&
    typeof input.description !== "string"
  ) {
    return response(
      json,
      {
        code: "POINT_CHARGE_DESCRIPTION_INVALID",
        error: "A descrição da cobrança deve ser texto.",
      },
      400,
    );
  }
  const description =
    typeof input?.description === "string" ? input.description.trim() : "";
  if (description.length > 250) {
    return response(
      json,
      {
        code: "POINT_CHARGE_DESCRIPTION_INVALID",
        error: "A descrição da cobrança deve ter até 250 caracteres.",
      },
      400,
    );
  }
  const normalizedDescription = description || null;
  const connection = await connectionForStore(env, storeId);
  if (!connection) {
    return response(
      json,
      {
        code: "POINT_STORE_NOT_CONNECTED",
        error: "Conecte a conta Mercado Pago Point da loja antes de cobrar.",
      },
      409,
    );
  }
  if (!connection.deviceId) {
    return response(
      json,
      {
        code: "POINT_TERMINAL_NOT_CONFIGURED",
        error: "Selecione a maquininha Point da loja antes de cobrar.",
      },
      409,
    );
  }
  let accessToken: string;
  try {
    accessToken = await pointAccessToken(env, connection);
  } catch (error) {
    const failure = accessError(json, error);
    if (failure) return failure;
    throw error;
  }

  const existing = await standalonePointChargeByIdempotencyKey(
    env,
    storeId,
    idempotencyKey,
  );
  if (existing) {
    if (
      existing.amountCents !== amountCents ||
      existing.pointTender !== pointTender ||
      existing.description !== normalizedDescription
    ) {
      return response(
        json,
        {
          code: "POINT_CHARGE_IDEMPOTENCY_KEY_REUSED",
          error: "Esta chave já foi usada para outra cobrança.",
        },
        409,
      );
    }
    if (existing.status !== "PENDING" || existing.providerOrderId) {
      return createStandalonePointChargeOrder(
        env,
        existing,
        connection,
        accessToken,
        json,
        false,
      );
    }
  }

  let activeCharge = await pendingStandalonePointCharge(env, storeId);
  if (activeCharge?.providerOrderId) {
    const refreshed = await refreshStandalonePointCharge(
      env,
      activeCharge,
      accessToken,
      json,
    );
    if (!refreshed.ok) return refreshed;
    activeCharge =
      (await standalonePointChargeRecord(env, storeId, activeCharge.id)) ??
      activeCharge;
    if (existing?.id === activeCharge.id) return refreshed;
  }
  if (activeCharge?.status === "PENDING") {
    if (
      activeCharge.amountCents !== amountCents ||
      activeCharge.pointTender !== pointTender ||
      activeCharge.description !== normalizedDescription
    ) {
      return response(
        json,
        {
          code: "POINT_CHARGE_PENDING",
          error: "Já existe uma cobrança Point pendente para esta loja.",
          chargeId: activeCharge.id,
          amountCents: activeCharge.amountCents,
        },
        409,
      );
    }
    return createStandalonePointChargeOrder(
      env,
      activeCharge,
      connection,
      accessToken,
      json,
      false,
    );
  }

  const now = new Date().toISOString();
  const newCharge: StoreStandalonePointCharge = {
    id: crypto.randomUUID(),
    storeId,
    providerOrderId: null,
    idempotencyKey,
    amountCents,
    pointTender,
    description: normalizedDescription,
    status: "PENDING",
    paidAt: null,
    createdAt: now,
    updatedAt: now,
  };
  await env.DB.prepare(
    `INSERT INTO "StoreStandalonePointCharge"
      ("id","storeId","providerOrderId","idempotencyKey","amountCents","pointTender",
       "description","status","paidAt","createdAt","updatedAt")
     VALUES (?,?,NULL,?,?,?,?,'PENDING',NULL,?,?)
     ON CONFLICT DO NOTHING`,
  )
    .bind(
      newCharge.id,
      storeId,
      idempotencyKey,
      amountCents,
      pointTender,
      normalizedDescription,
      now,
      now,
    )
    .run();
  const persisted =
    (await standalonePointChargeByIdempotencyKey(
      env,
      storeId,
      idempotencyKey,
    )) ?? (await pendingStandalonePointCharge(env, storeId));
  if (!persisted) {
    throw new Error("O registro da cobrança avulsa Point não foi persistido.");
  }
  if (
    persisted.amountCents !== amountCents ||
    persisted.pointTender !== pointTender ||
    persisted.description !== normalizedDescription
  ) {
    return response(
      json,
      {
        code: "POINT_CHARGE_PENDING",
        error: "Já existe uma cobrança Point pendente para esta loja.",
        chargeId: persisted.id,
        amountCents: persisted.amountCents,
      },
      409,
    );
  }
  return createStandalonePointChargeOrder(
    env,
    persisted,
    connection,
    accessToken,
    json,
    persisted.id === newCharge.id,
  );
}

type PointWebhookSignatureCheck =
  | { valid: true }
  | {
    valid: false;
    reason:
      | "secret_missing"
      | "signature_header_missing"
      | "request_id_missing"
      | "timestamp_invalid"
      | "signature_format_invalid"
      | "timestamp_outside_tolerance"
      | "hmac_mismatch";
    timestampAgeSeconds?: number;
  };

async function checkPointWebhookSignature(
  request: Request,
  env: StoreMercadoPagoPointEnvironment,
  dataId: string,
): Promise<PointWebhookSignatureCheck> {
  const secret = env.MERCADOPAGO_POINT_WEBHOOK_SECRET?.trim() ?? "";
  if (!secret) return { valid: false, reason: "secret_missing" };
  const signature = request.headers.get("x-signature") ?? "";
  if (!signature) return { valid: false, reason: "signature_header_missing" };
  const requestId = request.headers.get("x-request-id") ?? "";
  if (!requestId) return { valid: false, reason: "request_id_missing" };
  const parts = new Map(
    signature
      .split(",")
      .map((part) => part.trim().split("=", 2) as [string, string]),
  );
  const timestamp = parts.get("ts") ?? "";
  const signatureValue = parts.get("v1") ?? "";
  if (!/^\d+$/.test(timestamp)) {
    return { valid: false, reason: "timestamp_invalid" };
  }
  if (!/^[a-f\d]{64}$/i.test(signatureValue)) {
    return { valid: false, reason: "signature_format_invalid" };
  }
  const timestampAgeSeconds = Math.round(
    (Date.now() - Number(timestamp) * 1000) / 1000,
  );
  if (Math.abs(timestampAgeSeconds) > 5 * 60) {
    return {
      valid: false,
      reason: "timestamp_outside_tolerance",
      timestampAgeSeconds,
    };
  }
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["verify"],
  );
  const signatureBytes = decodeHex(signatureValue);
  const manifest = mercadoPagoSignatureManifest(
    dataId,
    requestId,
    timestamp,
  );
  const valid = await crypto.subtle.verify(
    { name: "HMAC", hash: "SHA-256" },
    key,
    signatureBytes,
    new TextEncoder().encode(manifest),
  );
  return valid
    ? { valid: true }
    : { valid: false, reason: "hmac_mismatch" };
}

export async function handleStorePointPaymentWebhook(
  request: Request,
  env: StoreMercadoPagoPointEnvironment,
  path: string,
  json: JsonResponse,
  reconcileUnknownOrder?: (orderId: string) => Promise<Response | null>,
): Promise<Response | null> {
  if (path !== pointWebhookPath || request.method !== "POST") {
    return null;
  }
  const url = new URL(request.url);
  let payload: unknown;
  try {
    payload = await request.clone().json();
  } catch {
    return response(json, { error: "Notificação Point inválida." }, 400);
  }
  const data = payload && typeof payload === "object" && "data" in payload
    ? payload.data
    : null;
  const dataId = String(
    data && typeof data === "object" && "id" in data
      ? data.id
      : url.searchParams.get("data.id") ?? "",
  );
  if (!dataId) {
    return response(json, { error: "Identificador da ordem Point inválido." }, 400);
  }
  const signatureCheck = await checkPointWebhookSignature(
    request,
    env,
    dataId,
  );
  if (!signatureCheck.valid) {
    console.warn("Point webhook signature rejected", {
      reason: signatureCheck.reason,
      ...(signatureCheck.timestampAgeSeconds === undefined
        ? {}
        : { timestampAgeSeconds: signatureCheck.timestampAgeSeconds }),
    });
    return response(json, { error: "Assinatura Point inválida." }, 401);
  }
  const standaloneCharge = await standalonePointChargeByProviderOrderId(
    env,
    dataId,
  );
  if (standaloneCharge) {
    const connection = await connectionForStore(env, standaloneCharge.storeId);
    if (!connection) return null;
    let accessToken: string;
    try {
      accessToken = await pointAccessToken(env, connection);
    } catch (error) {
      console.error("Não foi possível consultar a cobrança avulsa Point pelo webhook", {
        chargeId: standaloneCharge.id,
        errorName: error instanceof Error ? error.message : "UnknownError",
      });
      return response(
        json,
        { error: "Pagamento Point temporariamente indisponível." },
        503,
      );
    }
    let orderResponse: Response;
    try {
      orderResponse = await pointApiFetch(
        env,
        "GET /v1/orders/{order_id} (webhook reconciliation)",
        `${mercadoPagoApi}/v1/orders/${encodeURIComponent(dataId)}`,
        {
          headers: { Authorization: `Bearer ${accessToken}` },
          signal: AbortSignal.timeout(15_000),
        },
      );
    } catch {
      return response(
        json,
        { error: "Não foi possível consultar o pagamento Point." },
        502,
      );
    }
    if (!orderResponse.ok) {
      return response(
        json,
        { error: "Não foi possível consultar o pagamento Point." },
        502,
      );
    }
    const order = mercadoPagoOrderFromPayload(await orderResponse.json());
    if (!order) {
      return response(
        json,
        { error: "O Mercado Pago retornou um status de cobrança inválido." },
        502,
      );
    }
    try {
      await saveStandalonePointChargeStatus(env, standaloneCharge, order);
    } catch (error) {
      if (
        error instanceof Error &&
        error.message === "STORE_STANDALONE_POINT_CHARGE_INTEGRITY_FAILED"
      ) {
        return response(
          json,
          { error: "A cobrança Point não corresponde ao valor esperado." },
          502,
        );
      }
      throw error;
    }
    return response(json, { received: true }, 200);
  }
  const payment = await env.DB.prepare(
    `SELECT p."orderId",p."storeId",p."providerOrderId",p."idempotencyKey",
            p."amountCents",p."applicationFeeCents",p."status",p."paidAt",
            p."createdAt",p."updatedAt"
     FROM "StoreOrderPointPayment" p
     WHERE p."providerOrderId"=? LIMIT 1`,
  )
    .bind(dataId)
    .first<StorePointPayment>();
  if (!payment) {
    const reconciled = await reconcileUnknownOrder?.(dataId);
    return reconciled ?? response(json, { received: true }, 200);
  }
  const connection = await connectionForStore(env, payment.storeId);
  if (!connection) return null;
  let accessToken: string;
  try {
    accessToken = await pointAccessToken(env, connection);
  } catch (error) {
    console.error("Não foi possível consultar a cobrança Point da loja pelo webhook", {
      orderId: payment.orderId,
      errorName: error instanceof Error ? error.message : "UnknownError",
    });
    return response(json, { error: "Pagamento Point temporariamente indisponível." }, 503);
  }
  const orderResponse = await pointApiFetch(
    env,
    "GET /v1/orders/{order_id} (webhook reconciliation)",
    `${mercadoPagoApi}/v1/orders/${encodeURIComponent(dataId)}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(15_000),
    },
  );
  if (!orderResponse.ok) {
    return response(json, { error: "Não foi possível consultar o pagamento Point." }, 502);
  }
  const order = await orderResponse.json() as MercadoPagoOrder;
  try {
    await savePointOrderStatus(env, payment, order);
  } catch (error) {
    if (error instanceof Error && error.message === "STORE_POINT_ORDER_INTEGRITY_FAILED") {
      return response(json, { error: "O pagamento Point não corresponde ao pedido." }, 502);
    }
    throw error;
  }
  return response(json, { received: true }, 200);
}
