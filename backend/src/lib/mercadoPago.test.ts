import { createHmac } from 'node:crypto';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { isValidMercadoPagoSignature, mercadoPagoRequest, MercadoPagoRequestError } from './mercadoPago';

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('isValidMercadoPagoSignature', () => {
  it('accepts a valid recent Mercado Pago signature', () => {
    const secret = 'webhook-secret';
    const dataId = '123456';
    const requestId = 'request-1';
    const now = 1_700_000_000_000;
    const timestamp = Math.floor(now / 1000);
    const manifest = `id:${dataId};request-id:${requestId};ts:${timestamp};`;
    const hash = createHmac('sha256', secret).update(manifest).digest('hex');

    expect(isValidMercadoPagoSignature(`ts=${timestamp},v1=${hash}`, requestId, dataId, secret, now)).toBe(true);
  });

  it('verifies uppercase alphanumeric order IDs using Mercado Pago lowercase canonicalization', () => {
    const secret = 'webhook-secret';
    const dataId = 'ORD01M3ZFG52B6ZBA6QXW7QRSW7GZ';
    const requestId = 'request-2';
    const now = 1_700_000_000_000;
    const timestamp = Math.floor(now / 1000);
    const manifest = `id:${dataId.toLowerCase()};request-id:${requestId};ts:${timestamp};`;
    const hash = createHmac('sha256', secret).update(manifest).digest('hex');

    expect(isValidMercadoPagoSignature(`ts=${timestamp},v1=${hash}`, requestId, dataId, secret, now)).toBe(true);
  });

  it('rejects a stale or altered signature', () => {
    const now = 1_700_000_000_000;
    expect(isValidMercadoPagoSignature('ts=1699999000,v1=bad', 'request-1', '123456', 'webhook-secret', now)).toBe(false);
  });
});

describe('mercadoPagoRequest error diagnostics', () => {
  it('retains safe provider cause details and request ID without logging card numbers', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response(JSON.stringify({
      message: 'Card 4111 1111 1111 1111 for buyer@example.test was rejected',
      cause: [{ code: 2054, description: 'Check card details' }],
    }), {
      status: 402,
      headers: { 'x-request-id': 'mp-request-123' },
    })));

    const request = mercadoPagoRequest('test-token', '/v1/orders');
    await expect(request).rejects.toMatchObject({
      statusCode: 402,
      providerCode: '2054',
      providerMessage: 'Card [redacted-card-number] for [redacted-email] was rejected',
      providerCauses: [{ code: '2054', description: 'Check card details' }],
      providerRequestId: 'mp-request-123',
    });
    await expect(request).rejects.toBeInstanceOf(MercadoPagoRequestError);
  });

  it('extracts nested provider errors and redacts identifying data', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response(JSON.stringify({
      error: { code: 'card_payment_not_processed', message: 'Payment was declined' },
      errors: [{
        code: 'cc_rejected_call_for_authorize',
        description: 'CPF 123.456.789-00: CVV 123 was rejected',
      }],
      data: {
        transactions: {
          payments: [{
            status: 'rejected',
            status_detail: 'cc_rejected_bad_filled_card_number',
            detail: 'Card token abcdefghijklmnopqrstuvwxyz123456 was rejected',
          }],
        },
      },
    }), {
      status: 402,
      headers: { 'x-request-id': 'mp-request-456' },
    })));

    await expect(mercadoPagoRequest('test-token', '/v1/orders')).rejects.toMatchObject({
      statusCode: 402,
      providerCode: 'cc_rejected_bad_filled_card_number',
      providerMessage: 'Payment was declined',
      providerCauses: expect.arrayContaining([
        {
          code: 'cc_rejected_call_for_authorize',
          description: 'CPF [redacted-document]: CVV [redacted-security-code] was rejected',
        },
        {
          code: 'cc_rejected_bad_filled_card_number',
          description: 'Card token [redacted-long-token] was rejected',
        },
      ]),
      providerRequestId: 'mp-request-456',
      providerResponseKeys: ['error', 'errors', 'data'],
    });
  });

  it('preserves a provider UUID and prefers processing errors over generic failed statuses', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response(JSON.stringify({
      errors: [{ code: 'failed', message: 'The following transactions failed' }],
      data: {
        transactions: {
          payments: [{
            status_detail: 'failed',
            error: { code: 'processing_error' },
          }],
        },
      },
    }), {
      status: 402,
      headers: { 'x-request-id': '37056e3f-e12c-4544-80fd-b6375e257dc8' },
    })));

    await expect(mercadoPagoRequest('test-token', '/v1/orders')).rejects.toMatchObject({
      providerCode: 'processing_error',
      providerRequestId: '37056e3f-e12c-4544-80fd-b6375e257dc8',
    });
  });
});