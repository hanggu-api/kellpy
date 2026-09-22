import { createHmac } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { isValidMercadoPagoSignature } from './mercadoPago';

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

  it('rejects a stale or altered signature', () => {
    const now = 1_700_000_000_000;
    expect(isValidMercadoPagoSignature('ts=1699999000,v1=bad', 'request-1', '123456', 'webhook-secret', now)).toBe(false);
  });
});