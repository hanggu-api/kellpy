import type { D1Database } from '@cloudflare/workers-types';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  handleStoreMercadoPagoCallback,
  handleStoreMercadoPagoManagementRequest,
  handleCustomerStoreOrderCancellation,
  handleStoreOrderCancellationDecision,
  handleStoreOrderPaymentRequest,
  handleStoreOrderPaymentWebhook,
} from './storeMercadoPagoWorker';
import { createDiningGuestOrderToken } from './lib/diningGuestOrderToken';

const encryptionKey = 'a'.repeat(64);
const webhookSecret = 'store-webhook-secret';

type TestPayment = {
  id: string;
  orderId: string;
  storeId: string;
  providerPaymentId: string;
  idempotencyKey: string;
  amountCents: number;
  applicationFeeCents: number;
  status: string;
  pixQrCode: string | null;
  pixQrCodeBase64: string | null;
  pixTicketUrl: string | null;
  expiresAt: string | null;
  paidAt: string | null;
  createdAt: string;
  updatedAt: string;
};

function createEnvironment(options: {
  connection?: Record<string, unknown> | null;
  order?: Record<string, unknown> | null;
  payment?: TestPayment | null;
} = {}) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  let state: Record<string, unknown> | null = null;
  let connection = options.connection ?? null;
  let payment = options.payment ?? null;
  const database = {
    prepare(sql: string) {
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('FROM "Store" s JOIN "StoreAdmin"')) {
            return { id: 'store-1', placeId: 'place-1' };
          }
          if (sql.includes('FROM "StoreMercadoPagoOAuthState"')) {
            return state;
          }
          if (sql.includes('FROM "StoreMercadoPagoConnection"')) {
            if (sql.includes('"connectedAt"')) {
              return connection
                ? { connectedAt: connection.connectedAt }
                : null;
            }
            return connection;
          }
          if (sql.includes('FROM "StoreOrderPayment" p')) {
            return payment && connection
              ? { ...payment, accountId: connection.accountId }
              : null;
          }
          if (sql.includes('FROM "StoreOrderPayment"')) return payment;
          if (sql.includes('FROM "StoreOrder"')) return options.order ?? null;
          return null;
        },
        async run() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('INSERT INTO "StoreMercadoPagoOAuthState"')) {
            state = {
              stateHash: statement.values[0],
              storeId: statement.values[1],
              userId: statement.values[2],
              codeVerifierEncrypted: statement.values[3],
              expiresAt: statement.values[4],
            };
            return { meta: { changes: 1 } };
          }
          if (sql.includes('DELETE FROM "StoreMercadoPagoOAuthState"')) {
            state = null;
            return { meta: { changes: 1 } };
          }
          if (sql.includes('INSERT INTO "StoreMercadoPagoConnection"')) {
            connection = {
              storeId: statement.values[0],
              accountId: statement.values[1],
              accessTokenEncrypted: statement.values[2],
              refreshTokenEncrypted: statement.values[3],
              publicKey: statement.values[4],
              expiresAt: statement.values[5],
              connectedAt: statement.values[6],
              updatedAt: statement.values[7],
            };
            return { meta: { changes: 1 } };
          }
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(batchStatements: Array<{ sql?: string; values: unknown[] }>) {
      for (const statement of batchStatements) {
        statements.push({ sql: statement.sql ?? '', values: statement.values });
        if (statement.sql?.includes('INSERT INTO "StoreOrderPayment"')) {
          const [
            id,
            orderId,
            storeId,
            providerPaymentId,
            idempotencyKey,
            amountCents,
            applicationFeeCents,
            status,
            pixQrCode,
            pixQrCodeBase64,
            pixTicketUrl,
            expiresAt,
            paidAt,
            createdAt,
            updatedAt,
          ] = statement.values;
          payment = {
            id,
            orderId,
            storeId,
            providerPaymentId,
            idempotencyKey,
            amountCents,
            applicationFeeCents,
            status,
            pixQrCode,
            pixQrCodeBase64,
            pixTicketUrl,
            expiresAt,
            paidAt,
            createdAt,
            updatedAt,
          } as TestPayment;
        }
        if (statement.sql?.includes('UPDATE "StoreOrderPayment"')) {
          if (payment) {
            payment.status = String(statement.values[0]);
            payment.paidAt = statement.values[1] as string | null;
          }
        }
      }
      return batchStatements.map(() => ({ meta: { changes: 1 } }));
    },
  };
  return {
    env: {
      DB: database as unknown as D1Database,
      MERCADOPAGO_CLIENT_ID: 'client-id',
      MERCADOPAGO_CLIENT_SECRET: 'client-secret',
      MERCADOPAGO_REDIRECT_URI:
        'https://api.example/api/v1/payments/mercadopago/store/callback',
      MERCADOPAGO_ENCRYPTION_KEY: encryptionKey,
      MERCADOPAGO_ONLINE_WEBHOOK_SECRET: webhookSecret,
      MERCADOPAGO_ONLINE_WEBHOOK_URL:
        'https://api.example/api/v1/payments/webhooks/mercadopago',
    },
    statements,
    getState: () => state,
    getConnection: () => connection,
    getPayment: () => payment,
  };
}

function jsonResponse(body: unknown, status = 200): Response {
  return Response.json(body, { status });
}

async function encrypt(value: string): Promise<string> {
  const keyBytes = new Uint8Array(
    encryptionKey.match(/.{2}/g)!.map((byte) => Number.parseInt(byte, 16)),
  );
  const key = await crypto.subtle.importKey('raw', keyBytes, 'AES-GCM', false, [
    'encrypt',
  ]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv },
    key,
    new TextEncoder().encode(value),
  );
  const base64Url = (bytes: Uint8Array) => {
    let binary = '';
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
  };
  return `${base64Url(iv)}.${base64Url(new Uint8Array(encrypted))}`;
}

function sellerConnection() {
  return Promise.all([
    encrypt('seller-access-token'),
    encrypt('seller-refresh-token'),
  ]).then(([accessTokenEncrypted, refreshTokenEncrypted]) => ({
    storeId: 'store-1',
    accountId: 'seller-account-1',
    accessTokenEncrypted,
    refreshTokenEncrypted,
    publicKey: null,
    expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
    connectedAt: new Date().toISOString(),
    updatedAt: new Date().toISOString(),
  }));
}

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('Store Mercado Pago Worker', () => {
  it('automatically cancels an unaccepted restaurant order without Pix', async () => {
    const environment = createEnvironment({
      order: {
        id: 'order-1',
        storeId: 'store-1',
        status: 'PENDING',
        paymentMethod: 'CASH_ON_DELIVERY',
        paymentStatus: 'UNPAID',
        totalCents: 3200,
        storeType: 'food',
        pickedUp: 0,
      },
    });

    const response = await handleCustomerStoreOrderCancellation(
      new Request(
        'https://api.example/api/v1/client/store-orders/order-1/cancel',
        { method: 'POST' },
      ),
      environment.env,
      '/client/store-orders/order-1/cancel',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({ status: 'CANCELLED' });
    expect(environment.statements.some(({ sql }) =>
      sql.includes(`SET "status"='CANCELLATION_PENDING'`),
    )).toBe(true);
    expect(environment.statements.some(({ sql }) =>
      sql.includes(`SET "status"='CANCELLED'`),
    )).toBe(true);
  });

  it('requests restaurant approval for accepted orders even after courier pickup', async () => {
    const environment = createEnvironment({
      order: {
        id: 'order-1',
        storeId: 'store-1',
        status: 'ACCEPTED',
        paymentMethod: 'PIX',
        paymentStatus: 'PAID',
        totalCents: 3200,
        storeType: 'restaurant',
        pickedUp: 1,
      },
    });

    const response = await handleCustomerStoreOrderCancellation(
      new Request(
        'https://api.example/api/v1/client/store-orders/order-1/cancel',
        { method: 'POST' },
      ),
      environment.env,
      '/client/store-orders/order-1/cancel',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(202);
    expect(await response!.json()).toMatchObject({
      status: 'CANCELLATION_PENDING',
      cancellationApprovalRequired: true,
    });
    expect(environment.statements).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          sql: expect.stringContaining(
            '"cancellationRequestedFromStatus"=?',
          ),
          values: expect.arrayContaining(['ACCEPTED']),
        }),
      ]),
    );
  });

  it('restores the previous order status when the store rejects a request', async () => {
    const environment = createEnvironment({
      order: {
        id: 'order-1',
        storeId: 'store-1',
        userId: 'client-1',
        status: 'CANCELLATION_PENDING',
        cancellationRequestedFromStatus: 'PREPARING',
        paymentMethod: 'CASH_ON_DELIVERY',
        paymentStatus: 'UNPAID',
        storeType: 'restaurant',
        pickedUp: 0,
      },
    });

    const response = await handleStoreOrderCancellationDecision(
      new Request('https://api.example/cancellation', {
        method: 'PATCH',
        body: JSON.stringify({ decision: 'REJECT' }),
      }),
      environment.env,
      'store-1',
      'order-1',
      jsonResponse,
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      status: 'PREPARING',
      cancellationDecision: 'REJECTED',
    });
    expect(environment.statements.some(({ sql, values }) =>
      sql.includes(`SET "status"=?`) && values[0] === 'PREPARING',
    )).toBe(true);
  });

  it('cancels the order when the store approves a request', async () => {
    const environment = createEnvironment({
      order: {
        id: 'order-1',
        storeId: 'store-1',
        userId: 'client-1',
        status: 'CANCELLATION_PENDING',
        cancellationRequestedFromStatus: 'OUT_FOR_DELIVERY',
        paymentMethod: 'CASH_ON_DELIVERY',
        paymentStatus: 'UNPAID',
        storeType: 'restaurant',
        pickedUp: 1,
      },
    });

    const response = await handleStoreOrderCancellationDecision(
      new Request('https://api.example/cancellation', {
        method: 'PATCH',
        body: JSON.stringify({ decision: 'APPROVE' }),
      }),
      environment.env,
      'store-1',
      'order-1',
      jsonResponse,
    );

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      status: 'CANCELLED',
      cancellationDecision: 'APPROVED',
    });
    expect(environment.statements.some(({ sql }) =>
      sql.includes(`SET "status"='CANCELLED'`),
    )).toBe(true);
  });

  it('does not race cancellation against an in-progress Pix initialization', async () => {
    const environment = createEnvironment({
      order: {
        id: 'order-1',
        storeId: 'store-1',
        status: 'PENDING',
        paymentMethod: 'PIX',
        paymentStatus: 'PENDING',
        totalCents: 3200,
        storeType: 'pharmacy',
        pickedUp: 0,
      },
    });

    const response = await handleCustomerStoreOrderCancellation(
      new Request(
        'https://api.example/api/v1/client/store-orders/order-1/cancel',
        { method: 'POST' },
      ),
      environment.env,
      '/client/store-orders/order-1/cancel',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it('requests a full Pix refund before confirming cancellation', async () => {
    const connection = await sellerConnection();
    const environment = createEnvironment({
      connection,
      order: {
        id: 'order-1',
        storeId: 'store-1',
        status: 'PENDING',
        paymentMethod: 'PIX',
        paymentStatus: 'PAID',
        totalCents: 3200,
        storeType: 'pharmacy',
        pickedUp: 0,
      },
      payment: {
        id: 'record-1',
        orderId: 'order-1',
        storeId: 'store-1',
        providerPaymentId: 'mp-payment-1',
        idempotencyKey: 'order-key',
        amountCents: 3200,
        applicationFeeCents: 50,
        status: 'PAID',
        pixQrCode: null,
        pixQrCodeBase64: null,
        pixTicketUrl: null,
        expiresAt: null,
        paidAt: new Date().toISOString(),
        createdAt: new Date().toISOString(),
        updatedAt: new Date().toISOString(),
      },
    });
    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (init?.method === 'POST' && url.endsWith('/refunds')) {
        expect(new Headers(init.headers).get('X-Idempotency-Key')).toBe(
          'order-key-refund',
        );
        return Response.json({
          payment_id: 'mp-payment-1',
          amount: 32,
          status: 'approved',
        });
      }
      return Response.json({
        id: 'mp-payment-1',
        status: 'approved',
        external_reference: 'order-1',
        transaction_amount: 32,
        currency_id: 'BRL',
        collector_id: 'seller-account-1',
      });
    });
    vi.stubGlobal('fetch', fetchMock);

    const response = await handleCustomerStoreOrderCancellation(
      new Request(
        'https://api.example/api/v1/client/store-orders/order-1/cancel',
        { method: 'POST' },
      ),
      environment.env,
      '/client/store-orders/order-1/cancel',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toEqual({
      status: 'CANCELLED',
      paymentStatus: 'REFUNDED',
    });
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it('creates a single-use OAuth URL and stores only hashed state and encrypted verifier', async () => {
    const environment = createEnvironment();
    const response = await handleStoreMercadoPagoManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/mercadopago/connect',
        { method: 'POST' },
      ),
      environment.env,
      '/provider/stores/store-1/mercadopago/connect',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );
    const body = await response!.json() as { authorizationUrl: string };
    const authorization = new URL(body.authorizationUrl);
    const state = authorization.searchParams.get('state')!;
    const stored = environment.getState()!;

    expect(response?.status).toBe(200);
    expect(authorization.origin).toBe('https://auth.mercadopago.com.br');
    expect(authorization.searchParams.get('code_challenge_method')).toBe('S256');
    expect(state).not.toBe(stored.stateHash);
    expect(stored.stateHash).toHaveLength(64);
    expect(stored.codeVerifierEncrypted).toContain('.');
    expect(String(stored.codeVerifierEncrypted)).not.toContain(state);
  });

  it('exchanges the OAuth callback and stores seller tokens encrypted', async () => {
    const environment = createEnvironment();
    const connect = await handleStoreMercadoPagoManagementRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/mercadopago/connect',
        { method: 'POST' },
      ),
      environment.env,
      '/provider/stores/store-1/mercadopago/connect',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );
    const connectBody = await connect!.json() as { authorizationUrl: string };
    const state = new URL(connectBody.authorizationUrl).searchParams.get('state')!;
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json({
        access_token: 'seller-access-secret',
        refresh_token: 'seller-refresh-secret',
        public_key: 'seller-public-key',
        user_id: 887766,
        expires_in: 21600,
      })),
    );

    const response = await handleStoreMercadoPagoCallback(
      new Request(
        `https://api.example/api/v1/payments/mercadopago/store/callback?state=${state}&code=auth-code`,
      ),
      environment.env,
      '/payments/mercadopago/store/callback',
    );
    const connection = environment.getConnection()!;

    expect(response?.status).toBe(200);
    const callbackHtml = await response!.text();
    expect(callbackHtml).toContain('Mercado Pago conectado');
    expect(callbackHtml).toContain('class="status success"');
    expect(callbackHtml).toContain('store_id=store-1');
    expect(callbackHtml).toContain('id="seconds">5</strong>');
    expect(connection.accountId).toBe('887766');
    expect(connection.accessTokenEncrypted).not.toContain('seller-access-secret');
    expect(connection.refreshTokenEncrypted).not.toContain('seller-refresh-secret');
    expect(environment.getState()).toBeNull();
  });

  it('creates a Pix payment for the authoritative order amount with the configured fee', async () => {
    const environment = createEnvironment({
      connection: await sellerConnection(),
      order: {
        id: 'order-1',
        storeId: 'store-1',
        storeName: 'Smille Foods',
        userId: 'client-1',
        userEmail: 'client@example.com',
        status: 'PENDING',
        paymentMethod: 'PIX',
        paymentStatus: 'UNPAID',
        totalCents: 5500,
      },
    });
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      const requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
      expect(init?.headers).toMatchObject({
        Authorization: 'Bearer seller-access-token',
        'X-Idempotency-Key': 'kelpy-store-order-order-1-pix',
      });
      expect(requestBody).toMatchObject({
        transaction_amount: 55,
        payment_method_id: 'pix',
        application_fee: 0.5,
        payer: { email: 'client@example.com' },
        external_reference: 'order-1',
      });
      return Response.json({
        id: 7001,
        status: 'pending',
        external_reference: 'order-1',
        transaction_amount: 55,
        currency_id: 'BRL',
        collector_id: 'seller-account-1',
        point_of_interaction: {
          transaction_data: {
            qr_code: 'pix-code',
            qr_code_base64: 'cGl4',
            ticket_url: 'https://mp.example/ticket',
          },
        },
      });
    });
    vi.stubGlobal('fetch', fetchMock);

    const response = await handleStoreOrderPaymentRequest(
      new Request(
        'https://api.example/api/v1/stores/smille-foods/orders/order-1/payments/pix',
        { method: 'POST' },
      ),
      environment.env,
      '/stores/smille-foods/orders/order-1/payments/pix',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );
    const body = await response!.json() as Record<string, unknown>;

    expect(response?.status).toBe(201);
    expect(body).toMatchObject({
      id: 'order-1',
      paymentStatus: 'PENDING',
      pix: {
        qrCode: 'pix-code',
        qrCodeBase64: 'cGl4',
      },
    });
    expect(environment.getPayment()?.applicationFeeCents).toBe(50);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('limits visitor payment status to a signed, unexpired QR-order token', async () => {
    const secret = 'test-secret-with-enough-entropy-for-hmac';
    const claims = {
      orderId: 'guest-order-1',
      sessionId: 'session-1',
      expiresAt: new Date(Date.now() + 60_000).toISOString(),
    };
    const token = await createDiningGuestOrderToken(secret, claims);
    const guestOrder = {
      id: claims.orderId,
      storeId: 'store-1',
      storeName: 'Smille Foods',
      userId: 'flowai-dining-guest',
      userEmail: null,
      paymentMethod: 'CASH_AT_PICKUP',
      paymentStatus: 'UNPAID',
      totalCents: 2500,
      status: 'PENDING',
    };
    const database = {
      prepare(sql: string) {
        const statement = {
          values: [] as unknown[],
          bind(...values: unknown[]) {
            statement.values = values;
            return statement;
          },
          async first() {
            return sql.includes('FROM "StoreDiningGuestOrder"')
              ? guestOrder
              : null;
          },
        };
        return statement;
      },
    };
    const environment = {
      DB: database as unknown as D1Database,
      JWT_SECRET: secret,
    };
    const path =
      '/stores/smille-foods/orders/guest-order-1/payment';
    const response = await handleStoreOrderPaymentRequest(
      new Request(`https://api.example${path}`, {
        headers: { 'X-Dining-Guest-Token': token },
      }),
      environment,
      path,
      { id: '', role: 'PUBLIC' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: 'guest-order-1',
      paymentMethod: 'CASH_AT_PICKUP',
      paymentStatus: 'UNPAID',
      totalCents: 2500,
    });

    const rejected = await handleStoreOrderPaymentRequest(
      new Request(`https://api.example${path}`, {
        headers: { 'X-Dining-Guest-Token': `${token}tampered` },
      }),
      environment,
      path,
      { id: '', role: 'PUBLIC' },
      jsonResponse,
    );
    expect(rejected?.status).toBe(404);
  });

  it('verifies payment webhooks against the seller account and marks the order paid', async () => {
    const connection = await sellerConnection();
    const environment = createEnvironment({
      connection,
      payment: {
        id: 'payment-row',
        orderId: 'order-1',
        storeId: 'store-1',
        providerPaymentId: '7001',
        idempotencyKey: 'key-1',
        amountCents: 5500,
        applicationFeeCents: 50,
        status: 'PENDING',
        pixQrCode: 'pix-code',
        pixQrCodeBase64: null,
        pixTicketUrl: null,
        expiresAt: null,
        paidAt: null,
        createdAt: new Date().toISOString(),
        updatedAt: new Date().toISOString(),
      },
    });
    const requestId = 'request-1';
    const timestamp = String(Math.floor(Date.now() / 1000));
    const manifest = `id:7001;request-id:${requestId};ts:${timestamp};`;
    const key = await crypto.subtle.importKey(
      'raw',
      new TextEncoder().encode(webhookSecret),
      { name: 'HMAC', hash: 'SHA-256' },
      false,
      ['sign'],
    );
    const signatureBytes = new Uint8Array(
      await crypto.subtle.sign(
        { name: 'HMAC', hash: 'SHA-256' },
        key,
        new TextEncoder().encode(manifest),
      ),
    );
    const signature = [...signatureBytes]
      .map((byte) => byte.toString(16).padStart(2, '0'))
      .join('');
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json({
        id: 7001,
        status: 'approved',
        external_reference: 'order-1',
        transaction_amount: 55,
        currency_id: 'BRL',
        collector_id: 'seller-account-1',
      })),
    );

    const response = await handleStoreOrderPaymentWebhook(
      new Request(
        'https://api.example/api/v1/payments/webhooks/mercadopago/stores?data.id=7001',
        {
          method: 'POST',
          headers: {
            'x-request-id': requestId,
            'x-signature': `ts=${timestamp},v1=${signature}`,
          },
          body: JSON.stringify({ type: 'payment', data: { id: '7001' } }),
        },
      ),
      environment.env,
      '/payments/webhooks/mercadopago/stores',
      jsonResponse,
    );

    expect(response?.status).toBe(204);
    expect(environment.getPayment()?.status).toBe('PAID');
    expect(
      environment.statements.some((statement) =>
        statement.sql.includes('UPDATE "StoreOrder"') &&
        statement.values.includes('PAID'),
      ),
    ).toBe(true);
  });
});
