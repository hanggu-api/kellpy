import { createHmac, timingSafeEqual } from 'node:crypto';
import { mercadoPagoSignatureManifest } from './mercadoPagoSignature';

export type MercadoPagoPayment = {
  id?: string | number;
  status?: string;
  transaction_amount?: number;
  external_reference?: string;
};

export class MercadoPagoRequestError extends Error {
  constructor(
    readonly statusCode: number,
    readonly providerCode?: string,
    readonly providerMessage?: string,
    readonly providerCauses?: Array<{ code?: string; description?: string }>,
    readonly providerRequestId?: string,
    readonly providerResponseKeys?: string[],
  ) {
    super(`Mercado Pago respondeu ${statusCode}`);
    this.name = 'MercadoPagoRequestError';
  }
}

function safeProviderText(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  return value
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/\b[A-Za-z0-9_-]{20,}\b/g, '[redacted-long-token]')
    .replace(/\b(?:\d[ -]?){12,18}\d\b/g, '[redacted-card-number]')
    .replace(/\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b/g, '[redacted-document]')
    .replace(/\b((?:cvv|cvc|security code)\s*[:=]?\s*)\d{3,4}\b/gi, '$1[redacted-security-code]')
    .replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi, '[redacted-email]')
    .slice(0, 300);
}

function providerDiagnosticCode(value: unknown): string | undefined {
  const code = typeof value === 'number' && Number.isInteger(value) ? String(value) : value;
  return typeof code === 'string' && /^[a-z0-9_.-]{1,80}$/i.test(code)
    ? code
    : undefined;
}

function safeProviderRequestId(value: string | null): string | undefined {
  const requestId = value?.trim();
  if (!requestId) return undefined;
  if (/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(requestId)) {
    return requestId;
  }
  return safeProviderText(requestId);
}

function asRecord(value: unknown): Record<string, unknown> | undefined {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
    ? value as Record<string, unknown>
    : undefined;
}

const providerDiagnosticContainers = new Set([
  'cause', 'causes', 'data', 'details', 'error', 'errors',
  'payment', 'payments', 'response', 'result', 'transactions',
]);

function collectProviderDiagnostics(value: unknown, depth = 0): Array<{ code?: string; description?: string }> {
  if (depth > 6) return [];
  if (Array.isArray(value)) return value.flatMap((item) => collectProviderDiagnostics(item, depth + 1));

  const record = asRecord(value);
  if (!record) return [];

  const code = providerDiagnosticCode(record.status_detail)
    ?? providerDiagnosticCode(record.error_code)
    ?? providerDiagnosticCode(record.code);
  const description = safeProviderText(record.description ?? record.message ?? record.detail);
  const current = code || (depth > 0 && description)
    ? [{ ...(code ? { code } : {}), ...(description ? { description } : {}) }]
    : [];
  const nested = Object.entries(record)
    .filter(([key]) => providerDiagnosticContainers.has(key.toLowerCase()))
    .flatMap(([, nestedValue]) => collectProviderDiagnostics(nestedValue, depth + 1));
  return [...current, ...nested];
}

function findProviderStatusDetail(value: unknown, depth = 0): string | undefined {
  if (depth > 6) return undefined;
  if (Array.isArray(value)) {
    return value.map((item) => findProviderStatusDetail(item, depth + 1)).find(Boolean);
  }

  const record = asRecord(value);
  if (!record) return undefined;
  const statusDetail = providerDiagnosticCode(record.status_detail);
  if (statusDetail && !['failed', 'rejected', 'error'].includes(statusDetail.toLowerCase())) {
    return statusDetail;
  }
  return Object.entries(record)
    .filter(([key]) => providerDiagnosticContainers.has(key.toLowerCase()))
    .map(([, nestedValue]) => findProviderStatusDetail(nestedValue, depth + 1))
    .find(Boolean);
}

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
  const manifest = mercadoPagoSignatureManifest(dataId, requestId, parts.ts);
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
  if (!response.ok) {
    const responseText = await response.text();
    let body: Record<string, unknown> | undefined;
    try {
      body = asRecord(JSON.parse(responseText) as unknown);
    } catch {
      body = undefined;
    }
    const error = asRecord(body?.error);
    const providerCauses = [...new Map(
      collectProviderDiagnostics(body).map((cause) => [`${cause.code ?? ''}|${cause.description ?? ''}`, cause]),
    ).values()].slice(0, 10);
    const providerCode = findProviderStatusDetail(body)
      ?? providerCauses.find((cause) => cause.code?.startsWith('cc_'))?.code
      ?? providerCauses.find((cause) => cause.code && cause.code !== 'failed')?.code
      ?? providerCauses.map((cause) => cause.code).find(Boolean)
      ?? providerDiagnosticCode(body?.code)
      ?? providerDiagnosticCode(body?.error)
      ?? providerDiagnosticCode(error?.code);
    throw new MercadoPagoRequestError(
      response.status,
      providerCode,
      safeProviderText(body?.message)
        ?? safeProviderText(body?.description)
        ?? safeProviderText(error?.message)
        ?? safeProviderText(error?.description),
      providerCauses.length ? providerCauses : undefined,
        safeProviderRequestId(response.headers.get('x-request-id')),
      body ? Object.keys(body).slice(0, 20) : undefined,
    );
  }
  return await response.json() as T;
}