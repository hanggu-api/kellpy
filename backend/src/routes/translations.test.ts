import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  translation: {
    findMany: vi.fn(),
    count: vi.fn(),
    findFirst: vi.fn(),
    upsert: vi.fn(),
  },
  $transaction: vi.fn(),
}));

vi.mock('../lib/prisma', () => ({ prisma: prismaMock }));
vi.mock('../lib/rateLimit', () => ({
  userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: express.Request, res: express.Response, next: express.NextFunction) => {
    const authorization = req.header('authorization');
    if (!authorization) {
      res.status(401).json({ error: 'Token não informado' });
      return;
    }
    req.auth = {
      userId: authorization === 'Bearer admin' ? 'admin-1' : 'client-1',
      role: authorization === 'Bearer admin' ? 'ADMIN' : 'CLIENT',
    };
    next();
  },
  requireRole: (...roles: string[]) => (
    req: express.Request,
    res: express.Response,
    next: express.NextFunction,
  ) => {
    if (!req.auth || !roles.includes(req.auth.role)) {
      res.status(403).json({ error: 'Acesso negado' });
      return;
    }
    next();
  },
}));

import translationRoutes from './translations';

const app = express();
app.use(express.json());
app.use('/translations', translationRoutes);

let server: ReturnType<typeof app.listen>;
let baseUrl: string;

beforeAll(async () => {
  server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}/translations`;
});

afterAll(async () => {
  server.closeAllConnections();
  await new Promise<void>((resolve, reject) =>
    server.close((error) => error ? reject(error) : resolve()),
  );
});

beforeEach(() => {
  vi.clearAllMocks();
  prismaMock.translation.findMany.mockResolvedValue([]);
  prismaMock.translation.count.mockResolvedValue(0);
  prismaMock.translation.findFirst.mockResolvedValue(null);
  prismaMock.translation.upsert.mockResolvedValue({});
  prismaMock.$transaction.mockResolvedValue([]);
});

describe('translation endpoints', () => {
  it('keeps locale reads public', async () => {
    const response = await fetch(`${baseUrl}/en`);

    expect(response.status).toBe(200);
    expect(prismaMock.translation.findMany).toHaveBeenCalledOnce();
  });

  it('keeps manifest reads public', async () => {
    const response = await fetch(`${baseUrl}/en/manifest`);

    expect(response.status).toBe(200);
    expect(prismaMock.translation.count).toHaveBeenCalledOnce();
  });
});

describe('POST /translations/sync', () => {
  const payload = {
    locale: 'pt_BR',
    translations: { 'rides.title': 'Corridas' },
  };

  it('rejects unauthenticated requests', async () => {
    const response = await fetch(`${baseUrl}/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
    });

    expect(response.status).toBe(401);
    expect(prismaMock.translation.findMany).not.toHaveBeenCalled();
  });

  it('rejects authenticated non-admin requests', async () => {
    const response = await fetch(`${baseUrl}/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: 'Bearer client' },
      body: JSON.stringify(payload),
    });

    expect(response.status).toBe(403);
    expect(prismaMock.translation.findMany).not.toHaveBeenCalled();
  });

  it('syncs valid translations for admins using the shared Prisma client', async () => {
    const response = await fetch(`${baseUrl}/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: 'Bearer admin' },
      body: JSON.stringify(payload),
    });

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({ synced: 1, conflicts: [] });
    expect(prismaMock.translation.findMany).toHaveBeenCalledWith({
      where: { locale: 'pt_BR', key: { in: ['rides.title'] } },
      select: { key: true, value: true, updatedAt: true },
    });
    expect(prismaMock.$transaction).toHaveBeenCalledOnce();
  });

  it('preserves conflicts when an existing translation changed after lastSync', async () => {
    prismaMock.translation.findMany.mockResolvedValueOnce([{
      key: 'rides.title',
      value: 'Corridas atualizadas',
      updatedAt: new Date('2026-01-02T00:00:00.000Z'),
    }]);
    const response = await fetch(`${baseUrl}/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: 'Bearer admin' },
      body: JSON.stringify({
        ...payload,
        lastSync: '2026-01-01T00:00:00.000Z',
      }),
    });

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({ synced: 0, conflicts: ['rides.title'] });
    expect(prismaMock.$transaction).not.toHaveBeenCalled();
  });

  it.each([
    ['translations must be an object', { locale: 'pt_BR', translations: [] }],
    ['translation values must be strings', { locale: 'pt_BR', translations: { greeting: 1 } }],
    ['translation keys must be bounded', {
      locale: 'pt_BR',
      translations: { ['k'.repeat(201)]: 'value' },
    }],
    ['translation values must be bounded', {
      locale: 'pt_BR',
      translations: { greeting: 'v'.repeat(10_001) },
    }],
    ['translation batches are bounded', {
      locale: 'pt_BR',
      translations: Object.fromEntries(Array.from({ length: 1_001 }, (_, index) => [`key-${index}`, 'value'])),
    }],
    ['lastSync must be a valid timestamp', {
      locale: 'pt_BR',
      translations: { greeting: 'Olá' },
      lastSync: 'not-a-date',
    }],
  ])('rejects invalid payloads: %s', async (_caseName, body) => {
    const response = await fetch(`${baseUrl}/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: 'Bearer admin' },
      body: JSON.stringify(body),
    });

    expect(response.status).toBe(400);
    expect(prismaMock.translation.findMany).not.toHaveBeenCalled();
  });
});
