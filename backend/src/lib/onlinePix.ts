import type { D1Database } from '@cloudflare/workers-types';

export type OnlinePixRecipientType = 'PROVIDER' | 'STORE';
export type OnlinePixSourceType =
  | 'RIDE_DEBT'
  | 'STORE_ORDER'
  | 'PHARMACY_ORDER'
  | 'RESTAURANT_ORDER'
  | 'BUSINESS_PAYMENT';
export type OnlinePixPaymentStatus =
  | 'CREATING'
  | 'PENDING'
  | 'PAID'
  | 'FAILED'
  | 'REFUNDED'
  | 'DISPUTED'
  | 'EXPIRED';

export interface OnlinePixEnvironment {
  DB: D1Database;
  MERCADOPAGO_CLIENT_ID?: string;
  MERCADOPAGO_CLIENT_SECRET?: string;
  MERCADOPAGO_REDIRECT_URI?: string;
  MERCADOPAGO_ENCRYPTION_KEY?: string;
  MERCADOPAGO_ONLINE_WEBHOOK_SECRET?: string;
  MERCADOPAGO_ONLINE_WEBHOOK_URL?: string;
}

export interface CreateOnlinePixPaymentInput {
  sourceType: OnlinePixSourceType;
  sourceId: string;
  recipientType: OnlinePixRecipientType;
  recipientId: string;
  payerUserId: string | null;
  payerEmail: string;
  amountCents: number;
  description: string;
  idempotencyKey: string;
}

export interface OnlinePixPaymentSummary {
  id: string;
  sourceType: OnlinePixSourceType;
  sourceId: string;
  recipientType: OnlinePixRecipientType;
  recipientId: string;
  amountCents: number;
  currency: 'BRL';
  idempotencyKey: string;
  status: OnlinePixPaymentStatus;
  pixQrCode: string | null;
  pixQrCodeBase64: string | null;
  pixTicketUrl: string | null;
  expiresAt: string | null;
  paidAt: string | null;
}

type OnlinePixConnection = {
  recipientType: OnlinePixRecipientType;
  recipientId: string;
  ownerUserId: string;
  accountId: string;
  accessTokenEncrypted: string;
  refreshTokenEncrypted: string;
  publicKey: string | null;
  expiresAt: string;
  connectedAt: string;
  updatedAt: string;
};

type OnlinePixPaymentRecord = OnlinePixPaymentSummary & {
  accountId: string;
  payerUserId: string | null;
  externalReference: string;
  providerPaymentId: string | null;
  createdAt: string;
  updatedAt: string;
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

const mercadoPagoApi = 'https://api.mercadopago.com';
const sourceTypes = new Set<OnlinePixSourceType>([
  'RIDE_DEBT',
  'STORE_ORDER',
  'PHARMACY_ORDER',
  'RESTAURANT_ORDER',
  'BUSINESS_PAYMENT',
]);

export class OnlinePixError extends Error {
  constructor(
    readonly code: string,
    message: string,
  ) {
    super(message);
    this.name = 'OnlinePixError';
  }
}

function decodeHex(value: string): Uint8Array<ArrayBuffer> {
  if (!/^[a-f\d]{64}$/i.test(value)) {
    throw new OnlinePixError(
      'ENCRYPTION_NOT_CONFIGURED',
      'A chave de criptografia Mercado Pago não está configurada.',
    );
  }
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
  const normalized =
    value.replace(/-/g, '+').replace(/_/g, '/') +
    '='.repeat((4 - (value.length % 4)) % 4);
  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

async function encryptionKey(env: OnlinePixEnvironment) {
  return crypto.subtle.importKey(
    'raw',
    decodeHex(env.MERCADOPAGO_ENCRYPTION_KEY?.trim() ?? ''),
    'AES-GCM',
    false,
    ['encrypt', 'decrypt'],
  );
}

export async function encryptOnlinePixSecret(
  env: OnlinePixEnvironment,
  value: string,
  context: string,
): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt(
    {
      name: 'AES-GCM',
      iv,
      additionalData: new TextEncoder().encode(`online-pix:v1:${context}`),
    },
    await encryptionKey(env),
    new TextEncoder().encode(value),
  );
  return `${toBase64Url(iv)}.${toBase64Url(new Uint8Array(encrypted))}`;
}

export async function decryptOnlinePixSecret(
  env: OnlinePixEnvironment,
  value: string,
  context: string,
): Promise<string> {
  if (typeof value !== 'string') {
    throw new OnlinePixError(
      'INVALID_ENCRYPTED_SECRET',
      'Credencial Mercado Pago persistida inválida.',
    );
  }
  const [encodedIv, encodedCiphertext, extra] = value.split('.');
  if (!encodedIv || !encodedCiphertext || extra !== undefined) {
    throw new OnlinePixError(
      'INVALID_ENCRYPTED_SECRET',
      'Credencial Mercado Pago persistida inválida.',
    );
  }
  try {
    const decrypted = await crypto.subtle.decrypt(
      {
        name: 'AES-GCM',
        iv: fromBase64Url(encodedIv),
        additionalData: new TextEncoder().encode(`online-pix:v1:${context}`),
      },
      await encryptionKey(env),
      fromBase64Url(encodedCiphertext),
    );
    return new TextDecoder().decode(decrypted);
  } catch (error) {
    if (error instanceof OnlinePixError) throw error;
    throw new OnlinePixError(
      'INVALID_ENCRYPTED_SECRET',
      'Não foi possível descriptografar a credencial Mercado Pago.',
    );
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function paymentStatus(status: string | undefined): OnlinePixPaymentStatus {
  if (status === 'approved') return 'PAID';
  if (status === 'refunded') return 'REFUNDED';
  if (status === 'charged_back' || status === 'in_mediation') return 'DISPUTED';
  if (status === 'expired') return 'EXPIRED';
  if (['rejected', 'cancelled', 'canceled'].includes(status ?? '')) {
    return 'FAILED';
  }
  return 'PENDING';
}

function moneyInCents(value: unknown): number | null {
  if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0) {
    return null;
  }
  const cents = Math.round(value * 100);
  return Number.isSafeInteger(cents) ? cents : null;
}

function connectionSecretContext(
  connection: Pick<OnlinePixConnection, 'recipientType' | 'recipientId'>,
  field: 'access_token' | 'refresh_token',
): string {
  return `recipient:${connection.recipientType}:${connection.recipientId}:${field}`;
}

async function onlinePixConnection(
  env: OnlinePixEnvironment,
  recipientType: OnlinePixRecipientType,
  recipientId: string,
): Promise<OnlinePixConnection | null> {
  return env.DB.prepare(
    `SELECT "recipientType","recipientId","ownerUserId","accountId",
            "accessTokenEncrypted","refreshTokenEncrypted","publicKey",
            "expiresAt","connectedAt","updatedAt"
     FROM "OnlinePixRecipientConnection"
     WHERE "recipientType"=? AND "recipientId"=? LIMIT 1`,
  )
    .bind(recipientType, recipientId)
    .first<OnlinePixConnection>();
}

export async function onlinePixAccessToken(
  env: OnlinePixEnvironment,
  connection: OnlinePixConnection,
): Promise<string> {
  let current = connection;
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const accessToken = await decryptOnlinePixSecret(
      env,
      current.accessTokenEncrypted,
      connectionSecretContext(current, 'access_token'),
    );
    if (Date.parse(current.expiresAt) > Date.now() + 60_000) {
      return accessToken;
    }

    const clientId = env.MERCADOPAGO_CLIENT_ID?.trim();
    const clientSecret = env.MERCADOPAGO_CLIENT_SECRET?.trim();
    if (!clientId || !clientSecret) {
      throw new OnlinePixError(
        'OAUTH_NOT_CONFIGURED',
        'A renovação OAuth Mercado Pago não está configurada.',
      );
    }
    const refreshToken = await decryptOnlinePixSecret(
      env,
      current.refreshTokenEncrypted,
      connectionSecretContext(current, 'refresh_token'),
    );
    const response = await fetch(`${mercadoPagoApi}/oauth/token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        grant_type: 'refresh_token',
        client_id: clientId,
        client_secret: clientSecret,
        refresh_token: refreshToken,
      }),
    });
    if (!response.ok) {
      const latest = await onlinePixConnection(
        env,
        current.recipientType,
        current.recipientId,
      );
      if (latest && latest.refreshTokenEncrypted !== current.refreshTokenEncrypted) {
        current = latest;
        continue;
      }
      console.error('Falha ao renovar token online Pix Mercado Pago', {
        status: response.status,
        recipientType: current.recipientType,
        recipientId: current.recipientId,
      });
      throw new OnlinePixError(
        'OAUTH_REFRESH_FAILED',
        'A conexão Mercado Pago expirou. Reconecte a conta recebedora.',
      );
    }
    const tokenData: unknown = await response.json();
    if (
      !isRecord(tokenData) ||
      typeof tokenData.access_token !== 'string' ||
      !tokenData.access_token ||
      typeof tokenData.refresh_token !== 'string' ||
      !tokenData.refresh_token ||
      typeof tokenData.expires_in !== 'number' ||
      !Number.isSafeInteger(tokenData.expires_in) ||
      tokenData.expires_in <= 0 ||
      (tokenData.user_id !== undefined &&
        String(tokenData.user_id) !== current.accountId)
    ) {
      throw new OnlinePixError(
        'INVALID_REFRESH_RESPONSE',
        'O Mercado Pago retornou credenciais renovadas inválidas.',
      );
    }

    const expiresAt = new Date(
      Date.now() + tokenData.expires_in * 1000,
    ).toISOString();
    const updatedAt = new Date().toISOString();
    const update = await env.DB.prepare(
      `UPDATE "OnlinePixRecipientConnection"
       SET "accessTokenEncrypted"=?,"refreshTokenEncrypted"=?,
           "expiresAt"=?,"updatedAt"=?
       WHERE "recipientType"=? AND "recipientId"=?
         AND "refreshTokenEncrypted"=?`,
    )
      .bind(
        await encryptOnlinePixSecret(
          env,
          tokenData.access_token,
          connectionSecretContext(current, 'access_token'),
        ),
        await encryptOnlinePixSecret(
          env,
          tokenData.refresh_token,
          connectionSecretContext(current, 'refresh_token'),
        ),
        expiresAt,
        updatedAt,
        current.recipientType,
        current.recipientId,
        current.refreshTokenEncrypted,
      )
      .run();
    if (Number(update.meta.changes ?? 0) === 1) {
      return tokenData.access_token;
    }
    const latest = await onlinePixConnection(
      env,
      current.recipientType,
      current.recipientId,
    );
    if (latest && latest.refreshTokenEncrypted !== current.refreshTokenEncrypted) {
      current = latest;
      continue;
    }
    throw new OnlinePixError(
      'OAUTH_REFRESH_CONFLICT',
      'A conexão Mercado Pago mudou durante a renovação. Tente novamente.',
    );
  }
  throw new OnlinePixError(
    'OAUTH_REFRESH_CONFLICT',
    'Não foi possível renovar a conexão Mercado Pago.',
  );
}

function paymentSummary(
  payment: OnlinePixPaymentRecord,
): OnlinePixPaymentSummary {
  return {
    id: payment.id,
    sourceType: payment.sourceType,
    sourceId: payment.sourceId,
    recipientType: payment.recipientType,
    recipientId: payment.recipientId,
    amountCents: Number(payment.amountCents),
    currency: 'BRL',
    idempotencyKey: payment.idempotencyKey,
    status: payment.status,
    pixQrCode: payment.pixQrCode,
    pixQrCodeBase64: payment.pixQrCodeBase64,
    pixTicketUrl: payment.pixTicketUrl,
    expiresAt: payment.expiresAt,
    paidAt: payment.paidAt,
  };
}

async function paymentByIdempotencyKey(
  env: OnlinePixEnvironment,
  idempotencyKey: string,
): Promise<OnlinePixPaymentRecord | null> {
  return env.DB.prepare(
    `SELECT "id","sourceType","sourceId","recipientType","recipientId",
            "accountId","payerUserId","amountCents","currency",
            "idempotencyKey","externalReference","providerPaymentId","status",
            "pixQrCode","pixQrCodeBase64","pixTicketUrl","expiresAt","paidAt",
            "createdAt","updatedAt"
     FROM "OnlinePixPayment" WHERE "idempotencyKey"=? LIMIT 1`,
  )
    .bind(idempotencyKey)
    .first<OnlinePixPaymentRecord>();
}

async function paymentById(
  env: OnlinePixEnvironment,
  id: string,
): Promise<OnlinePixPaymentRecord | null> {
  return env.DB.prepare(
    `SELECT "id","sourceType","sourceId","recipientType","recipientId",
            "accountId","payerUserId","amountCents","currency",
            "idempotencyKey","externalReference","providerPaymentId","status",
            "pixQrCode","pixQrCodeBase64","pixTicketUrl","expiresAt","paidAt",
            "createdAt","updatedAt"
     FROM "OnlinePixPayment" WHERE "id"=? LIMIT 1`,
  )
    .bind(id)
    .first<OnlinePixPaymentRecord>();
}

function validateCreateInput(input: CreateOnlinePixPaymentInput): void {
  if (
    !sourceTypes.has(input.sourceType) ||
    !input.sourceId.trim() ||
    input.sourceId.length > 200 ||
    !['PROVIDER', 'STORE'].includes(input.recipientType) ||
    !input.recipientId.trim() ||
    input.recipientId.length > 200 ||
    !/^[A-Za-z0-9._:-]{1,120}$/.test(input.idempotencyKey) ||
    !Number.isSafeInteger(input.amountCents) ||
    input.amountCents <= 0 ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(input.payerEmail.trim()) ||
    input.payerEmail.length > 254 ||
    !input.description.trim() ||
    input.description.length > 255
  ) {
    throw new OnlinePixError(
      'INVALID_PAYMENT_INPUT',
      'Os dados para iniciar o pagamento Pix são inválidos.',
    );
  }
}

function assertSameIdempotentRequest(
  payment: OnlinePixPaymentRecord,
  input: CreateOnlinePixPaymentInput,
): void {
  if (
    payment.sourceType !== input.sourceType ||
    payment.sourceId !== input.sourceId ||
    payment.recipientType !== input.recipientType ||
    payment.recipientId !== input.recipientId ||
    Number(payment.amountCents) !== input.amountCents ||
    payment.payerUserId !== input.payerUserId
  ) {
    throw new OnlinePixError(
      'IDEMPOTENCY_CONFLICT',
      'A chave de idempotência já foi usada para outra cobrança.',
    );
  }
}

function onlinePixWebhookUrl(env: OnlinePixEnvironment): string {
  const configuredUrl = env.MERCADOPAGO_ONLINE_WEBHOOK_URL?.trim();
  if (!configuredUrl) {
    throw new OnlinePixError(
      'WEBHOOK_NOT_CONFIGURED',
      'A URL de notificações do Mercado Pago não está configurada.',
    );
  }
  let webhookUrl: URL;
  try {
    webhookUrl = new URL(configuredUrl);
  } catch {
    throw new OnlinePixError(
      'WEBHOOK_NOT_CONFIGURED',
      'A URL de notificações do Mercado Pago é inválida.',
    );
  }
  if (webhookUrl.protocol !== 'https:') {
    throw new OnlinePixError(
      'WEBHOOK_NOT_CONFIGURED',
      'A URL de notificações do Mercado Pago precisa usar HTTPS.',
    );
  }
  if (webhookUrl.username || webhookUrl.password) {
    throw new OnlinePixError(
      'WEBHOOK_NOT_CONFIGURED',
      'A URL de notificações do Mercado Pago não pode conter credenciais.',
    );
  }
  webhookUrl.pathname = '/api/v1/payments/webhooks/mercadopago/online-pix';
  webhookUrl.search = '';
  webhookUrl.hash = '';
  return webhookUrl.toString();
}

function parseMercadoPagoPayment(value: unknown): MercadoPagoPayment {
  if (!isRecord(value)) {
    throw new OnlinePixError(
      'INVALID_PROVIDER_RESPONSE',
      'O Mercado Pago retornou um pagamento inválido.',
    );
  }
  return value as MercadoPagoPayment;
}

function effectivePaymentStatus(
  current: OnlinePixPaymentStatus,
  remote: OnlinePixPaymentStatus,
): OnlinePixPaymentStatus {
  if (
    ['FAILED', 'EXPIRED'].includes(current) &&
    remote === 'PENDING'
  ) {
    return current;
  }
  if (
    ['PAID', 'REFUNDED', 'DISPUTED'].includes(current) &&
    ['PENDING', 'FAILED'].includes(remote)
  ) {
    return current;
  }
  return remote;
}

async function saveProviderPayment(
  env: OnlinePixEnvironment,
  record: OnlinePixPaymentRecord,
  payment: MercadoPagoPayment,
): Promise<OnlinePixPaymentSummary> {
  const status = effectivePaymentStatus(
    record.status,
    paymentStatus(payment.status),
  );
  const qrData = payment.point_of_interaction?.transaction_data;
  const now = new Date().toISOString();
  const updated = await env.DB.prepare(
    `UPDATE "OnlinePixPayment"
     SET "providerPaymentId"=?,
         "status"=CASE
           WHEN "status" IN ('PAID','REFUNDED','DISPUTED')
             AND ? IN ('PENDING','FAILED') THEN "status"
           WHEN "status" IN ('FAILED','EXPIRED') AND ?='PENDING'
             THEN "status"
           ELSE ? END,
         "pixQrCode"=?,
         "pixQrCodeBase64"=?,"pixTicketUrl"=?,"expiresAt"=?,
         "paidAt"=CASE WHEN ?='PAID' THEN COALESCE("paidAt",?) ELSE "paidAt" END,
         "updatedAt"=?
     WHERE "id"=?`,
  )
    .bind(
      String(payment.id),
      status,
      status,
      status,
      qrData?.qr_code ?? record.pixQrCode,
      qrData?.qr_code_base64 ?? record.pixQrCodeBase64,
      qrData?.ticket_url ?? record.pixTicketUrl,
      payment.date_of_expiration ?? record.expiresAt,
      status,
      now,
      now,
      record.id,
    )
    .run();
  if (Number(updated.meta.changes ?? 0) !== 1) {
    throw new OnlinePixError(
      'PAYMENT_NOT_PERSISTED',
      'Não foi possível salvar o status do pagamento Pix.',
    );
  }
  const saved = await paymentById(env, record.id);
  if (!saved) {
    throw new OnlinePixError(
      'PAYMENT_NOT_FOUND',
      'O pagamento Pix não foi encontrado após a atualização.',
    );
  }
  return paymentSummary(saved);
}

export async function createOnlinePixPayment(
  env: OnlinePixEnvironment,
  input: CreateOnlinePixPaymentInput,
): Promise<OnlinePixPaymentSummary> {
  validateCreateInput(input);
  const connection = await onlinePixConnection(
    env,
    input.recipientType,
    input.recipientId,
  );
  if (!connection) {
    throw new OnlinePixError(
      'RECIPIENT_NOT_CONNECTED',
      'O recebedor ainda não conectou a conta Mercado Pago.',
    );
  }
  const webhookUrl = onlinePixWebhookUrl(env);
  const now = new Date().toISOString();
  let record = await paymentByIdempotencyKey(env, input.idempotencyKey);
  if (record) {
    assertSameIdempotentRequest(record, input);
    if (record.accountId !== connection.accountId) {
      throw new OnlinePixError(
        'RECIPIENT_CONNECTION_MISMATCH',
        'A conta conectada mudou desde a criação deste pagamento.',
      );
    }
    if (record.status !== 'CREATING') return paymentSummary(record);
  } else {
    const id = crypto.randomUUID();
    const externalReference = `kelpy-online-pix:${id}`;
    await env.DB.prepare(
      `INSERT INTO "OnlinePixPayment"
        ("id","sourceType","sourceId","recipientType","recipientId","accountId",
         "payerUserId","amountCents","currency","idempotencyKey","externalReference",
         "providerPaymentId","status","pixQrCode","pixQrCodeBase64","pixTicketUrl",
         "expiresAt","paidAt","createdAt","updatedAt")
       VALUES (?,?,?,?,?,?,?,?,?,?,?,NULL,'CREATING',NULL,NULL,NULL,NULL,NULL,?,?)
       ON CONFLICT("idempotencyKey") DO NOTHING`,
    )
      .bind(
        id,
        input.sourceType,
        input.sourceId,
        input.recipientType,
        input.recipientId,
        connection.accountId,
        input.payerUserId,
        input.amountCents,
        'BRL',
        input.idempotencyKey,
        externalReference,
        now,
        now,
      )
      .run();
    record = await paymentByIdempotencyKey(env, input.idempotencyKey);
    if (!record) {
      throw new OnlinePixError(
        'PAYMENT_NOT_PERSISTED',
        'Não foi possível registrar a solicitação de pagamento Pix.',
      );
    }
    assertSameIdempotentRequest(record, input);
    if (record.accountId !== connection.accountId) {
      throw new OnlinePixError(
        'RECIPIENT_CONNECTION_MISMATCH',
        'A conta conectada mudou durante a criação deste pagamento.',
      );
    }
    if (record.status !== 'CREATING') return paymentSummary(record);
  }

  const accessToken = await onlinePixAccessToken(env, connection);
  const response = await fetch(`${mercadoPagoApi}/v1/payments`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json',
      'X-Idempotency-Key': input.idempotencyKey,
    },
    body: JSON.stringify({
      transaction_amount: Number((input.amountCents / 100).toFixed(2)),
      description: input.description.trim(),
      payment_method_id: 'pix',
      payer: { email: input.payerEmail.trim() },
      external_reference: record.externalReference,
      notification_url: webhookUrl,
    }),
  });
  if (!response.ok) {
    console.error('Falha ao criar pagamento Pix online', {
      status: response.status,
      recipientType: input.recipientType,
      recipientId: input.recipientId,
      paymentId: record.id,
    });
    throw new OnlinePixError(
      'PAYMENT_CREATION_FAILED',
      'Não foi possível iniciar o pagamento Pix. Tente novamente.',
    );
  }
  const payment = parseMercadoPagoPayment(await response.json());
  if (!payment.id || !payment.external_reference) {
    throw new OnlinePixError(
      'INVALID_PROVIDER_RESPONSE',
      'O Mercado Pago retornou dados incompletos para o pagamento Pix.',
    );
  }
  const expectedAccountId = connection.accountId;
  if (
    payment.external_reference !== record.externalReference ||
    moneyInCents(payment.transaction_amount) !== input.amountCents ||
    payment.currency_id !== 'BRL' ||
    String(payment.collector_id ?? '') !== expectedAccountId ||
    (paymentStatus(payment.status) === 'PENDING' &&
      !payment.point_of_interaction?.transaction_data?.qr_code)
  ) {
    console.error('Resposta de pagamento Pix online não corresponde à cobrança', {
      recipientType: input.recipientType,
      recipientId: input.recipientId,
      paymentId: record.id,
    });
    throw new OnlinePixError(
      'PAYMENT_MISMATCH',
      'O pagamento retornado não corresponde ao recebedor ou valor solicitado.',
    );
  }
  record = {
    ...record,
    providerPaymentId: String(payment.id),
  };
  return saveProviderPayment(env, record, payment);
}

export async function refreshOnlinePixPayment(
  env: OnlinePixEnvironment,
  paymentId: string,
): Promise<OnlinePixPaymentSummary> {
  const record = await paymentById(env, paymentId);
  if (!record) {
    throw new OnlinePixError('PAYMENT_NOT_FOUND', 'Pagamento Pix não encontrado.');
  }
  if (!record.providerPaymentId) {
    throw new OnlinePixError(
      'PAYMENT_NOT_READY',
      'O pagamento Pix ainda está sendo iniciado.',
    );
  }
  const connection = await onlinePixConnection(
    env,
    record.recipientType,
    record.recipientId,
  );
  if (!connection || connection.accountId !== record.accountId) {
    throw new OnlinePixError(
      'RECIPIENT_CONNECTION_MISMATCH',
      'A conta Mercado Pago do recebedor não corresponde ao pagamento.',
    );
  }
  const accessToken = await onlinePixAccessToken(env, connection);
  const response = await fetch(
    `${mercadoPagoApi}/v1/payments/${encodeURIComponent(record.providerPaymentId)}`,
    { headers: { Authorization: `Bearer ${accessToken}` } },
  );
  if (!response.ok) {
    console.error('Falha ao consultar pagamento Pix online', {
      status: response.status,
      recipientType: record.recipientType,
      recipientId: record.recipientId,
      paymentId: record.id,
    });
    throw new OnlinePixError(
      'PAYMENT_STATUS_CHECK_FAILED',
      'Não foi possível confirmar o pagamento Pix.',
    );
  }
  const payment = parseMercadoPagoPayment(await response.json());
  if (
    String(payment.id ?? '') !== record.providerPaymentId ||
    payment.external_reference !== record.externalReference ||
    moneyInCents(payment.transaction_amount) !== Number(record.amountCents) ||
    payment.currency_id !== 'BRL' ||
    String(payment.collector_id ?? '') !== record.accountId
  ) {
    throw new OnlinePixError(
      'PAYMENT_MISMATCH',
      'O pagamento retornado pelo Mercado Pago não corresponde à cobrança.',
    );
  }
  return saveProviderPayment(env, record, payment);
}

async function paymentByProviderId(
  env: OnlinePixEnvironment,
  providerPaymentId: string,
): Promise<OnlinePixPaymentRecord | null> {
  return env.DB.prepare(
    `SELECT "id","sourceType","sourceId","recipientType","recipientId",
            "accountId","payerUserId","amountCents","currency",
            "idempotencyKey","externalReference","providerPaymentId","status",
            "pixQrCode","pixQrCodeBase64","pixTicketUrl","expiresAt","paidAt",
            "createdAt","updatedAt"
     FROM "OnlinePixPayment" WHERE "providerPaymentId"=? LIMIT 1`,
  )
    .bind(providerPaymentId)
    .first<OnlinePixPaymentRecord>();
}

async function isValidWebhookSignature(
  request: Request,
  env: OnlinePixEnvironment,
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
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['verify'],
  );
  const signatureBytes = new Uint8Array(
    supplied.match(/.{2}/g)!.map((byte) => Number.parseInt(byte, 16)),
  );
  return crypto.subtle.verify(
    { name: 'HMAC', hash: 'SHA-256' },
    key,
    signatureBytes,
    new TextEncoder().encode(
      `id:${dataId.toLowerCase()};request-id:${requestId};ts:${timestamp};`,
    ),
  );
}

export async function handleOnlinePixPaymentWebhookRequest(
  request: Request,
  env: OnlinePixEnvironment,
  path: string,
  json: (body: unknown, status?: number) => Response,
): Promise<Response | null> {
  if (
    path !== '/payments/webhooks/mercadopago/online-pix' ||
    request.method !== 'POST'
  ) {
    return null;
  }
  let payload: unknown;
  try {
    payload = await request.json();
  } catch (error) {
    if (error instanceof SyntaxError) {
      return json({ error: 'Notificação inválida.' }, 400);
    }
    throw error;
  }
  if (!isRecord(payload)) return json({ error: 'Notificação inválida.' }, 400);
  const data = payload.data;
  const dataId = isRecord(data) ? String(data.id ?? '') : '';
  const queryIds = new URL(request.url).searchParams.getAll('data.id');
  if (!dataId || queryIds.length > 1) {
    return json({ error: 'Identificador de pagamento inválido.' }, 400);
  }
  if (
    (queryIds[0] ?? dataId) !== dataId ||
    !(await isValidWebhookSignature(request, env, dataId))
  ) {
    return json({ error: 'Assinatura inválida.' }, 401);
  }
  const record = await paymentByProviderId(env, dataId);
  if (!record) {
    return json({ error: 'Pagamento ainda não está associado ao módulo Pix.' }, 503);
  }
  await refreshOnlinePixPayment(env, record.id);
  return new Response(null, {
    status: 204,
    headers: { 'Cache-Control': 'no-store' },
  });
}
