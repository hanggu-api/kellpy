import { afterEach, describe, expect, it, vi } from 'vitest';
import type { NextFunction, Request, Response } from 'express';

const prismaMock = vi.hoisted(() => ({ user: { findUnique: vi.fn() } }));

vi.mock('./prisma', () => ({ prisma: prismaMock }));
vi.mock('./logger', () => ({ logger: { warn: vi.fn() }, default: { warn: vi.fn() } }));

import { requireAuth, signToken } from './auth';

function responseMock() {
  return {
    statusCode: 200,
    body: undefined as unknown,
    status(code: number) { this.statusCode = code; return this; },
    json(payload: unknown) { this.body = payload; return this; },
  } as unknown as Response & { statusCode: number; body: unknown };
}

async function authenticate(sessionVersion = 2) {
  const req = {
    headers: { authorization: `Bearer ${signToken('user-1', 'CLIENT', sessionVersion)}` },
    originalUrl: '/protected',
  } as Request;
  const res = responseMock();
  const next = vi.fn() as unknown as NextFunction;
  await requireAuth(req, res, next);
  return { req, res, next };
}

afterEach(() => vi.clearAllMocks());

describe('requireAuth session validation', () => {
  it('rejects missing or inactive users', async () => {
    prismaMock.user.findUnique.mockResolvedValueOnce(null).mockResolvedValueOnce({
      active: false, role: 'CLIENT', sessionVersion: 2,
    });

    const missing = await authenticate();
    const inactive = await authenticate();

    expect(missing.res.statusCode).toBe(401);
    expect(inactive.res.statusCode).toBe(401);
    expect(missing.next).not.toHaveBeenCalled();
    expect(inactive.next).not.toHaveBeenCalled();
  });

  it('rejects tokens revoked by a session version change', async () => {
    prismaMock.user.findUnique.mockResolvedValue({
      active: true, role: 'CLIENT', sessionVersion: 3,
    });

    const result = await authenticate(2);

    expect(result.res.statusCode).toBe(401);
    expect(result.next).not.toHaveBeenCalled();
  });

  it('returns unavailable instead of accepting token claims when the database fails', async () => {
    prismaMock.user.findUnique.mockRejectedValue(new Error('database unavailable'));

    const result = await authenticate();

    expect(result.res.statusCode).toBe(503);
    expect(result.next).not.toHaveBeenCalled();
  });

  it('uses the current database role for an active, current session', async () => {
    prismaMock.user.findUnique.mockResolvedValue({
      active: true, role: 'PROVIDER', sessionVersion: 2,
    });

    const result = await authenticate();

    expect(result.next).toHaveBeenCalledOnce();
    expect(result.req.auth).toMatchObject({ userId: 'user-1', role: 'PROVIDER', sessionVersion: 2 });
  });
});