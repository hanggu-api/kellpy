import { createHmac, timingSafeEqual } from 'node:crypto';

export type MercadoPagoPayment = {
  id?: string | number;
  status?: string;
  transaction_amount?: number;
  external_reference?: string;
};

export function isValidMercadoPagoSignature(
  signature: string | undefined,
  requestId: string | undefined,
  dataId: string,
  secret: string,
  nowMs = Date.now(),
): boolean {
  if (!signature || !requestId || !dataId || !secret) return false;
  const parts = Object.fromEntries(signature.split(',').map((part) => {
    const [key, value] = part.trim().split('=', 2);
    return [key, value];
  }));
  const timestamp = Number(parts.ts);
  if (!Number.isFinite(timestamp) || Math.abs(nowMs - timestamp * 1000) > 5 * 60_000 || !parts.v1) return false;
  const manifest = `id:${dataId};request-id:${requestId};ts:${parts.ts};`;
  const expected = createHmac('sha256', secret).update(manifest).digest('hex');
  const received = Buffer.from(parts.v1, 'hex');
  const calculated = Buffer.from(expected, 'hex');
  return received.length === calculated.length && timingSafeEqual(received, calculated);
}

export async function mercadoPagoRequest<T>(accessToken: string, path: string, init: RequestInit = {}): Promise<T> {
  const response = await fetch(`https://api.mercadopago.com${path}`, {
    ...init,
    headers: {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json',
      ...(init.headers ?? {}),
    },
    signal: init.signal ?? AbortSignal.timeout(10_000),
  });
  if (!response.ok) throw new Error(`Mercado Pago respondeu ${response.status}`);
  return await response.json() as T;
}