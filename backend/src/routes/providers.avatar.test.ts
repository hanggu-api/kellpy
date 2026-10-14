import { afterEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  user: { update: vi.fn() },
}));

vi.mock('../lib/prisma', () => ({ prisma: prismaMock }));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: unknown }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'provider-user-1', role: 'PROVIDER' };
    next();
  },
  requireRole: (..._roles: unknown[]) => (_req: unknown, _res: unknown, next: () => void) => next(),
  signToken: vi.fn(),
}));
vi.mock('../lib/rateLimit', () => ({
  userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock('../lib/audit', () => ({ writeAuditLog: vi.fn(async () => undefined) }));
vi.mock('../lib/fcm', () => ({ sendPushToUser: vi.fn(async () => undefined) }));
vi.mock('../lib/ws', () => ({ liveHub: { sendToService: vi.fn(), sendToUser: vi.fn(), broadcastToProviders: vi.fn() } }));
vi.mock('../lib/logger', () => ({ default: { info: vi.fn(), warn: vi.fn(), error: vi.fn() } }));

import router from './providers';
import { writeAuditLog } from '../lib/audit';

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json({ limit: '1mb' }));
  app.use('/providers', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/providers`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
}

afterEach(() => vi.clearAllMocks());

// JPEG mínimo válido: assinatura FF D8 FF.
const jpegBytes = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46]);
const jpegDataUrl = `data:image/jpeg;base64,${jpegBytes.toString('base64')}`;

describe('PUT /providers/me/avatar', () => {
  it('saves a valid base64 JPEG data URL on the user', async () => {
    prismaMock.user.update.mockResolvedValueOnce({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/me/avatar`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ avatarUrl: jpegDataUrl }),
      });
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ avatarUrl: jpegDataUrl });
    });

    expect(prismaMock.user.update).toHaveBeenCalledWith({
      where: { id: 'provider-user-1' },
      data: { avatarUrl: jpegDataUrl },
    });
    expect(writeAuditLog).toHaveBeenCalledWith(expect.objectContaining({
      action: 'PROVIDER_AVATAR_UPDATED',
      entityType: 'User',
    }));
  });

  it('rejects payloads that are not a real image', async () => {
    await withApi(async (url) => {
      const notAnImage = await fetch(`${url}/me/avatar`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ avatarUrl: `data:image/jpeg;base64,${Buffer.from('hello world').toString('base64')}` }),
      });
      expect(notAnImage.status).toBe(400);

      const notADataUrl = await fetch(`${url}/me/avatar`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ avatarUrl: 'https://example.com/photo.jpg' }),
      });
      expect(notADataUrl.status).toBe(400);
    });

    expect(prismaMock.user.update).not.toHaveBeenCalled();
  });

  it('clears the avatar when an empty string is sent', async () => {
    prismaMock.user.update.mockResolvedValueOnce({});

    await withApi(async (url) => {
      const response = await fetch(`${url}/me/avatar`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ avatarUrl: '' }),
      });
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ avatarUrl: null });
    });

    expect(prismaMock.user.update).toHaveBeenCalledWith({
      where: { id: 'provider-user-1' },
      data: { avatarUrl: null },
    });
    expect(writeAuditLog).toHaveBeenCalledWith(expect.objectContaining({
      action: 'PROVIDER_AVATAR_REMOVED',
    }));
  });
});