import type { D1Database } from '@cloudflare/workers-types';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  handleOnlinePixPaymentWebhookRequest,
  createOnlinePixPayment,
  refreshOnlinePixPayment,
} from './lib/onlinePix';
import {
  handleOnlinePixCallback,
  handleOnlinePixManagementRequest,
} from './onlinePixWorker';

const encryptionKey = 'a'.repeat(64);

function base64Url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

async function encrypt(value: string, context: string): Promise<string> {
  const keyBytes = new Uint8Array(
    encryptionKey.match(/.{2}/g)!.map((byte) => Number.parseInt(byte, 16)),
  );
  const key = await crypto.subtle.importKey('raw', keyBytes, 'AES-GCM', false, [
    'encrypt',
  ]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ciphertext = await crypto.subtle.encrypt(
    {
      name: 'AES-GCM',
      iv,
      additionalData: new TextEncoder().encode(`online-pix:v1:${context}`),
    },
    key,
    new TextEncoder().encode(value),
  );
  return `${base64Url(iv)}.${base64Url(new Uint8Array(ciphertext))}`;
}

async function connectedRecipient() {
  return {
    recipientType: 'PROVIDER',
    recipientId: 'provider-1',
    ownerUserId: 'user-1',
    accountId: 'collector-1',
    accessTokenEncrypted: await encrypt(
      'seller-access-token',
      'recipient:PROVIDER:provider-1:access_token',
    ),
    refreshTokenEncrypted: await encrypt(
      'seller-refresh-token',
      'recipient:PROVIDER:provider-1:refresh_token',
    ),
    publicKey: null,
    expiresAt: new Date(Date.now() + 60 * 60_000).toISOString(),
    connectedAt: new Date().toISOString(),
    updatedAt: new Date().toISOString(),
  };
}

function createEnvironment(options: {
  connection?: Record<string, unknown> | null;
  payment?: Record<string, unknown> | null;
} = {}) {
  let connection = options.connection ?? null;
  const payments = new Map<string, Record<string, unknown>>();
  if (options.payment) {
    payments.set(
      String(options.payment.idempotencyKey),
      { ...options.payment },
    );
  }
  let oauthState: Record<string, unknown> | null = null;
  const statements: Array<{ sql: string; values: unknown[] }> = [];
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
          if (sql.includes('FROM "Provider"')) return { id: 'provider-1' };
          if (sql.includes('FROM "Store" s JOIN "StoreAdmin"')) {
            return { id: 'store-1', placeId: 'place-1' };
          }
          if (sql.includes('FROM "OnlinePixOAuthState"')) return oauthState;
          if (
            sql.includes('FROM "OnlinePixPayment"') &&
            sql.includes('WHERE "recipientType"=? AND "recipientId"=?')
          ) {
            return [...payments.values()].find(
              (payment) =>
                payment.recipientType === statement.values[0] &&
                payment.recipientId === statement.values[1] &&
                ['CREATING', 'PENDING'].includes(String(payment.status)),
            )
              ? { pending: 1 }
              : null;
          }
          if (sql.includes('FROM "OnlinePixRecipientConnection"')) {
            if (sql.includes('SELECT "connectedAt"')) {
              return connection ? { connectedAt: connection.connectedAt } : null;
            }
            return connection;
          }
          if (sql.includes('FROM "OnlinePixPayment"')) {
            if (sql.includes('WHERE "idempotencyKey"')) {
              return payments.get(String(statement.values[0])) ?? null;
            }
            if (sql.includes('WHERE "providerPaymentId"')) {
              return [...payments.values()].find(
                (payment) => payment.providerPaymentId === statement.values[0],
              ) ?? null;
            }
            const paymentId = String(statement.values[0] ?? '');
            return [...payments.values()].find((payment) => payment.id === paymentId) ?? null;
          }
          return null;
        },
        async run() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('INSERT INTO "OnlinePixOAuthState"')) {
            oauthState = {
              stateHash: statement.values[0],
              recipientType: statement.values[1],
              recipientId: statement.values[2],
              userId: statement.values[3],
              codeVerifierEncrypted: statement.values[4],
              expiresAt: statement.values[5],
            };
          } else if (sql.includes('DELETE FROM "OnlinePixOAuthState"')) {
            oauthState = null;
          } else if (sql.includes('INSERT INTO "OnlinePixRecipientConnection"')) {
            connection = {
              recipientType: statement.values[0],
              recipientId: statement.values[1],
              ownerUserId: statement.values[2],
              accountId: statement.values[3],
              accessTokenEncrypted: statement.values[4],
              refreshTokenEncrypted: statement.values[5],
              publicKey: statement.values[6],
              expiresAt: statement.values[7],
              connectedAt: statement.values[8],
              updatedAt: statement.values[9],
            };
          } else if (sql.includes('INSERT INTO "OnlinePixPayment"')) {
            const [
              id,
              sourceType,
              sourceId,
              recipientType,
              recipientId,
              accountId,
              payerUserId,
              amountCents,
              currency,
              idempotencyKey,
              externalReference,
              createdAt,
              updatedAt,
            ] = statement.values;
            payments.set(String(idempotencyKey), {
              id,
              sourceType,
              sourceId,
              recipientType,
              recipientId,
              accountId,
              payerUserId,
              amountCents,
              currency,
              idempotencyKey,
              externalReference,
              providerPaymentId: null,
              status: 'CREATING',
              pixQrCode: null,
              pixQrCodeBase64: null,
              pixTicketUrl: null,
              expiresAt: null,
              paidAt: null,
              createdAt,
              updatedAt,
            });
          } else if (sql.includes('UPDATE "OnlinePixPayment"')) {
            const [
              providerPaymentId,
              ,
              ,
              status,
              pixQrCode,
              pixQrCodeBase64,
              pixTicketUrl,
              expiresAt,
              ,
              paidAt,
              updatedAt,
              id,
            ] = statement.values;
            const payment = [...payments.values()].find((entry) => entry.id === id);
            if (payment) {
              Object.assign(payment, {
                providerPaymentId,
                status,
                pixQrCode,
                pixQrCodeBase64,
                pixTicketUrl,
                expiresAt,
                paidAt,
                updatedAt,
              });
            }
          }
          return { meta: { changes: 1 } };
        },
      };
      return statement;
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
      MERCADOPAGO_ONLINE_WEBHOOK_SECRET: 'webhook-secret',
      MERCADOPAGO_ONLINE_WEBHOOK_URL: 'https://api.example/api/v1/payments/webhooks',
    },
    payments,
    statements,
    getConnection: () => connection,
    getOAuthState: () => oauthState,
  };
}

const paymentInput = {
  sourceType: 'RIDE_DEBT' as const,
  sourceId: 'debt-1',
  recipientType: 'PROVIDER' as const,
  recipientId: 'provider-1',
  payerUserId: 'payer-1',
  payerEmail: 'client@example.com',
  amountCents: 198,
  description: 'Taxa de cancelamento',
  idempotencyKey: 'debt-1-provider-1',
};

function jsonResponse(body: unknown, status = 200): Response {
  return Response.json(body, { status });
}

async function webhookSignature(
  dataId: string,
  requestId: string,
  timestamp: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode('webhook-secret'),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const manifest =
    `id:${dataId.toLowerCase()};request-id:${requestId};ts:${timestamp};`;
  const signature = new Uint8Array(
    await crypto.subtle.sign(
      { name: 'HMAC', hash: 'SHA-256' },
      key,
      new TextEncoder().encode(manifest),
    ),
  );
  return [...signature].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('Online Pix module', () => {
  it('creates a direct Pix payment for the full amount without a split fee', async () => {
    const environment = createEnvironment({
      connection: await connectedRecipient(),
    });
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      const requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
      return Response.json({
        id: 'mp-payment-1',
        status: 'pending',
        external_reference: requestBody.external_reference,
        transaction_amount: requestBody.transaction_amount,
        currency_id: 'BRL',
        collector_id: 'collector-1',
        point_of_interaction: {
          transaction_data: { qr_code: 'pix-copy-paste' },
        },
      });
    });
    vi.stubGlobal('fetch', fetchMock);

    const payment = await createOnlinePixPayment(
      environment.env,
      paymentInput,
    );
    const requestBody = JSON.parse(
      String(fetchMock.mock.calls[0]?.[1]?.body),
    ) as Record<string, unknown>;

    expect(payment.amountCents).toBe(198);
    expect(payment.status).toBe('PENDING');
    expect(payment.pixQrCode).toBe('pix-copy-paste');
    expect(requestBody.transaction_amount).toBe(1.98);
    expect(requestBody).not.toHaveProperty('application_fee');
  });

  it('reuses the existing payment for the same idempotency key', async () => {
    const environment = createEnvironment({
      connection: await connectedRecipient(),
    });
    const fetchMock = vi.fn(
      async (_input: RequestInfo | URL, init?: RequestInit) => {
        const requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
        return Response.json({
          id: 'mp-payment-1',
          status: 'pending',
          external_reference: requestBody.external_reference,
          transaction_amount: requestBody.transaction_amount,
          currency_id: 'BRL',
          collector_id: 'collector-1',
          point_of_interaction: {
            transaction_data: { qr_code: 'pix-copy-paste' },
          },
        });
      },
    );
    vi.stubGlobal('fetch', fetchMock);

    await createOnlinePixPayment(environment.env, paymentInput);
    const payment = await createOnlinePixPayment(environment.env, paymentInput);

    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(payment.idempotencyKey).toBe(paymentInput.idempotencyKey);
  });

  it('does not reuse a pending payment after its receiver account changes', async () => {
    const environment = createEnvironment({
      connection: await connectedRecipient(),
    });
    const fetchMock = vi.fn(
      async (_input: RequestInfo | URL, init?: RequestInit) => {
        const requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
        return Response.json({
          id: 'mp-payment-1',
          status: 'pending',
          external_reference: requestBody.external_reference,
          transaction_amount: requestBody.transaction_amount,
          currency_id: 'BRL',
          collector_id: 'collector-1',
          point_of_interaction: {
            transaction_data: { qr_code: 'pix-copy-paste' },
          },
        });
      },
    );
    vi.stubGlobal('fetch', fetchMock);
    await createOnlinePixPayment(environment.env, paymentInput);
    environment.getConnection()!.accountId = 'collector-2';

    await expect(
      createOnlinePixPayment(environment.env, paymentInput),
    ).rejects.toMatchObject({ code: 'RECIPIENT_CONNECTION_MISMATCH' });
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('rejects a Pix response whose collector does not match the connected receiver', async () => {
    const environment = createEnvironment({
      connection: await connectedRecipient(),
    });
    vi.stubGlobal(
      'fetch',
      vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
        const requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
        return Response.json({
          id: 'mp-payment-1',
          status: 'pending',
          external_reference: requestBody.external_reference,
          transaction_amount: requestBody.transaction_amount,
          currency_id: 'BRL',
          collector_id: 'different-account',
          point_of_interaction: {
            transaction_data: { qr_code: 'pix-copy-paste' },
          },
        });
      }),
    );

    await expect(
      createOnlinePixPayment(environment.env, paymentInput),
    ).rejects.toThrow(/recebedor/i);
  });

  it('confirms payment status against Mercado Pago before marking it paid', async () => {
    const environment = createEnvironment({
      connection: await connectedRecipient(),
    });
    let externalReference = '';
    const fetchMock = vi
      .fn()
      .mockImplementationOnce(async (_input: RequestInfo | URL, init?: RequestInit) => {
        const requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
        externalReference = String(requestBody.external_reference);
        return Response.json({
          id: 'mp-payment-1',
          status: 'pending',
          external_reference: requestBody.external_reference,
          transaction_amount: requestBody.transaction_amount,
          currency_id: 'BRL',
          collector_id: 'collector-1',
          point_of_interaction: {
            transaction_data: { qr_code: 'pix-copy-paste' },
          },
        });
      })
      .mockImplementationOnce(async () =>
        Response.json({
          id: 'mp-payment-1',
          status: 'approved',
          external_reference: externalReference,
          transaction_amount: 1.98,
          currency_id: 'BRL',
          collector_id: 'collector-1',
        }),
      );
    vi.stubGlobal('fetch', fetchMock);

    const created = await createOnlinePixPayment(environment.env, paymentInput);
    const confirmed = await refreshOnlinePixPayment(
      environment.env,
      created.id,
    );

    expect(confirmed.status).toBe('PAID');
    expect(confirmed.paidAt).toBeTruthy();
  });

  it('only confirms webhook payments after signature and collector verification', async () => {
    const environment = createEnvironment({
      connection: await connectedRecipient(),
    });
    let externalReference = '';
    const fetchMock = vi
      .fn()
      .mockImplementationOnce(async (_input: RequestInfo | URL, init?: RequestInit) => {
        const requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
        externalReference = String(requestBody.external_reference);
        return Response.json({
          id: 'mp-payment-1',
          status: 'pending',
          external_reference: externalReference,
          transaction_amount: requestBody.transaction_amount,
          currency_id: 'BRL',
          collector_id: 'collector-1',
          point_of_interaction: {
            transaction_data: { qr_code: 'pix-copy-paste' },
          },
        });
      })
      .mockImplementationOnce(async () =>
        Response.json({
          id: 'mp-payment-1',
          status: 'approved',
          external_reference: externalReference,
          transaction_amount: 1.98,
          currency_id: 'BRL',
          collector_id: 'collector-1',
        }),
      );
    vi.stubGlobal('fetch', fetchMock);
    await createOnlinePixPayment(environment.env, paymentInput);

    const requestId = 'mp-request-1';
    const timestamp = String(Math.floor(Date.now() / 1000));
    const signature = await webhookSignature(
      'mp-payment-1',
      requestId,
      timestamp,
    );
    const response = await handleOnlinePixPaymentWebhookRequest(
      new Request(
        'https://api.example/api/v1/payments/webhooks/mercadopago/online-pix',
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-request-id': requestId,
            'x-signature': `ts=${timestamp},v1=${signature}`,
          },
          body: JSON.stringify({ data: { id: 'mp-payment-1' } }),
        },
      ),
      environment.env,
      '/payments/webhooks/mercadopago/online-pix',
      jsonResponse,
    );

    expect(response?.status).toBe(204);
    expect([...environment.payments.values()][0]?.status).toBe('PAID');
  });

  it('creates a PKCE OAuth connection for the authenticated provider', async () => {
    const environment = createEnvironment();
    const response = await handleOnlinePixManagementRequest(
      new Request('https://api.example/api/v1/provider/online-pix/connect', {
        method: 'POST',
      }),
      environment.env,
      '/provider/online-pix/connect',
      { id: 'user-1', role: 'PROVIDER' },
      jsonResponse,
    );
    const body = await response!.json() as { authorizationUrl: string };
    const authorizationUrl = new URL(body.authorizationUrl);

    expect(response?.status).toBe(200);
    expect(authorizationUrl.searchParams.get('redirect_uri')).toBe(
      environment.env.MERCADOPAGO_REDIRECT_URI,
    );
    expect(authorizationUrl.searchParams.get('code_challenge_method')).toBe('S256');
    expect(environment.getOAuthState()).toMatchObject({
      recipientType: 'PROVIDER',
      recipientId: 'provider-1',
      userId: 'user-1',
    });
    expect(environment.getOAuthState()?.codeVerifierEncrypted).not.toContain(
      authorizationUrl.searchParams.get('state'),
    );
  });

  it('exchanges the OAuth code and stores receiver tokens encrypted', async () => {
    const environment = createEnvironment();
    const connectResponse = await handleOnlinePixManagementRequest(
      new Request('https://api.example/api/v1/provider/online-pix/connect', {
        method: 'POST',
      }),
      environment.env,
      '/provider/online-pix/connect',
      { id: 'user-1', role: 'PROVIDER' },
      jsonResponse,
    );
    const connectBody = await connectResponse!.json() as {
      authorizationUrl: string;
    };
    const state = new URL(connectBody.authorizationUrl).searchParams.get('state');
    const fetchMock = vi.fn(async () =>
      Response.json({
        access_token: 'plain-access-token',
        refresh_token: 'plain-refresh-token',
        user_id: 'collector-1',
        expires_in: 21600,
        public_key: 'public-key',
      }),
    );
    vi.stubGlobal('fetch', fetchMock);

    const callback = await handleOnlinePixCallback(
      new Request(
        `https://api.example/api/v1/payments/mercadopago/store/callback?state=${state}&code=auth-code`,
      ),
      environment.env,
      '/payments/mercadopago/store/callback',
    );

    expect(callback?.status).toBe(200);
    expect(environment.getConnection()).toMatchObject({
      recipientType: 'PROVIDER',
      recipientId: 'provider-1',
      accountId: 'collector-1',
    });
    expect(environment.getConnection()?.accessTokenEncrypted).not.toContain(
      'plain-access-token',
    );
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(environment.getOAuthState()).toBeNull();
  });

  it('does not replace a receiver account while it has a pending payment', async () => {
    const environment = createEnvironment({
      connection: await connectedRecipient(),
    });
    const fetchMock = vi
      .fn()
      .mockImplementationOnce(async (_input: RequestInfo | URL, init?: RequestInit) => {
        const requestBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
        return Response.json({
          id: 'mp-payment-1',
          status: 'pending',
          external_reference: requestBody.external_reference,
          transaction_amount: requestBody.transaction_amount,
          currency_id: 'BRL',
          collector_id: 'collector-1',
          point_of_interaction: {
            transaction_data: { qr_code: 'pix-copy-paste' },
          },
        });
      })
      .mockImplementationOnce(async () =>
        Response.json({
          access_token: 'new-access-token',
          refresh_token: 'new-refresh-token',
          user_id: 'collector-2',
          expires_in: 21600,
        }),
      );
    vi.stubGlobal('fetch', fetchMock);
    await createOnlinePixPayment(environment.env, paymentInput);

    const connectResponse = await handleOnlinePixManagementRequest(
      new Request('https://api.example/api/v1/provider/online-pix/connect', {
        method: 'POST',
      }),
      environment.env,
      '/provider/online-pix/connect',
      { id: 'user-1', role: 'PROVIDER' },
      jsonResponse,
    );
    const connectBody = await connectResponse!.json() as {
      authorizationUrl: string;
    };
    const state = new URL(connectBody.authorizationUrl).searchParams.get('state');
    const callback = await handleOnlinePixCallback(
      new Request(
        `https://api.example/api/v1/payments/mercadopago/store/callback?state=${state}&code=auth-code`,
      ),
      environment.env,
      '/payments/mercadopago/store/callback',
    );

    expect(callback?.status).toBe(409);
    expect(environment.getConnection()?.accountId).toBe('collector-1');
  });
});
