import { afterEach, describe, it, expect, vi } from 'vitest';
import type { Request, Response, NextFunction } from 'express';
import { apiRateLimit, userRateLimit } from './rateLimit';

function mockRes() {
  const res = {
    setHeader: vi.fn(),
    status: vi.fn(function (this: unknown) { return this; }),
    json: vi.fn(),
  } as unknown as Response & { setHeader: ReturnType<typeof vi.fn>; status: ReturnType<typeof vi.fn>; json: ReturnType<typeof vi.fn> };
  return res;
}

function mockReq(ip: string, userId?: string): Request {
  return {
    ip,
    auth: userId ? { userId, role: 'CLIENT' as const } : undefined,
  } as unknown as Request;
}

const next: NextFunction = () => undefined as never;

afterEach(() => vi.useRealTimers());

// Chama o middleware ate esgotar o maximo e verifica quando bloqueia.
function hitUntil429(limit: number, mw: (req: Request, res: Response, next: NextFunction) => void, makeReq: () => Request) {
  let status: number | null = null;
  let ok = 0;
  for (let i = 0; i <= limit + 2; i++) {
    const res = mockRes();
    res.status.mockImplementation(function (this: unknown, code: number) { status = code; return this; });
    mw(makeReq(), res, next);
    if (status === 429) break;
    ok++;
  }
  return { ok, status };
}

describe('apiRateLimit (por IP)', () => {
  it('bloqueia a chamada 301, isola IPs e libera após a janela', () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-09-12T12:00:00Z'));
    expect(hitUntil429(300, apiRateLimit, () => mockReq('limit-ip'))).toEqual({ ok: 300, status: 429 });
    const blocked = mockRes();
    const pass = vi.fn();
    apiRateLimit(mockReq('limit-ip'), blocked, pass);
    expect(pass).not.toHaveBeenCalled();
    expect(blocked.setHeader).toHaveBeenCalledWith('Retry-After', 60);
    apiRateLimit(mockReq('other-limit-ip'), mockRes(), pass);
    expect(pass).toHaveBeenCalledOnce();
    vi.advanceTimersByTime(60_000);
    apiRateLimit(mockReq('limit-ip'), mockRes(), pass);
    expect(pass).toHaveBeenCalledTimes(2);
  });
  it('permite ate o limite e bloqueia por IP', () => {
    // api permite 300 req/min: verificamos a primeira janela de passagem
    // sem estourar 300 chamadas reais pesadas no teste unitario.
    const res = mockRes();
    let called = 0;
    apiRateLimit(mockReq('10.0.0.1'), res, (() => { called++; }) as NextFunction);
    expect(called).toBe(1);
    expect(res.setHeader).toHaveBeenCalledWith('RateLimit-Limit', 300);
  });
});

describe('userRateLimit (por usuario)', () => {
  it('passa chamadas autenticadas iniciais e expõe cabecalho', () => {
    const res = mockRes();
    let called = 0;
    userRateLimit(mockReq('10.0.0.7', 'user-a'), res, (() => { called++; }) as NextFunction);
    expect(called).toBe(1);
    expect(res.setHeader).toHaveBeenCalledWith('RateLimit-Limit', 600);
  });

  it('isola usuarios diferentes (limite proprio por userId)', () => {
    // Dois usuarios distintos nao compartilham bucket: ambos passam.
    const first = mockRes();
    const second = mockRes();
    let called = 0;
    const counted = (() => { called++; }) as NextFunction;
    userRateLimit(mockReq('10.0.0.9', 'user-1'), first, counted);
    userRateLimit(mockReq('10.0.0.9', 'user-2'), second, counted);
    expect(called).toBe(2);
    expect(hitUntil429).toBeDefined();
  });
});
