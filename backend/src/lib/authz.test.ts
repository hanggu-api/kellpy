import { describe, it, expect, vi } from 'vitest';
import type { Request, Response, NextFunction } from 'express';
import { requireRole } from './auth';

function mockRes() {
  const res = {
    statusCode: 200,
    body: undefined as unknown,
    status(code: number) { this.statusCode = code; return this; },
    json(payload: unknown) { this.body = payload; return this; },
  };
  return res as unknown as Response & { statusCode: number; body: unknown };
}

const next: NextFunction = (() => undefined) as unknown as NextFunction;

describe('requireRole (testes negativos de autorizacao)', () => {
  it('nega 403 quando nao ha sessao autenticada', () => {
    const res = mockRes();
    const nextFn = vi.fn() as unknown as NextFunction;
    requireRole('ADMIN')({} as Request, res, nextFn);
    expect(res.statusCode).toBe(403);
    expect(nextFn).not.toHaveBeenCalled();
    expect(next).toBeDefined();
  });

  it('nega 403 quando o papel nao confere (CLIENT tentando rota ADMIN)', () => {
    const res = mockRes();
    const nextFn = vi.fn() as unknown as NextFunction;
    const req = { auth: { userId: 'u1', role: 'CLIENT' as const } } as Request;
    requireRole('ADMIN')(req, res, nextFn);
    expect(res.statusCode).toBe(403);
    expect(nextFn).not.toHaveBeenCalled();
  });

  it('nega 403 quando CLIENT acessa rota exclusiva de PROVIDER', () => {
    const res = mockRes();
    const nextFn = vi.fn() as unknown as NextFunction;
    const req = { auth: { userId: 'u2', role: 'CLIENT' as const } } as Request;
    requireRole('PROVIDER')(req, res, nextFn);
    expect(res.statusCode).toBe(403);
    expect(nextFn).not.toHaveBeenCalled();
  });

  it('permite quando o papel confere', () => {
    const res = mockRes();
    const nextFn = vi.fn() as unknown as NextFunction;
    const req = { auth: { userId: 'u3', role: 'ADMIN' as const } } as Request;
    requireRole('ADMIN')(req, res, nextFn);
    expect(nextFn).toHaveBeenCalledTimes(1);
  });

  it('permite um dos papeis listados (CLIENT ou PROVIDER)', () => {
    const res = mockRes();
    const nextFn = vi.fn() as unknown as NextFunction;
    const req = { auth: { userId: 'u4', role: 'PROVIDER' as const } } as Request;
    requireRole('CLIENT', 'PROVIDER')(req, res, nextFn);
    expect(nextFn).toHaveBeenCalledTimes(1);
  });
});
