import { afterEach, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  verificationAsset: { findUnique: vi.fn() },
}));

const storageMock = vi.hoisted(() => ({
  createVerificationAssetDownloadUrl: vi.fn(async () => 'https://s3.example.test/signed'),
  verifyVerificationAsset: vi.fn(async () => true),
}));

vi.mock('../lib/prisma', () => ({ prisma: prismaMock }));
vi.mock('../lib/verificationStorage', () => storageMock);
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: { userId: string; role: string } }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'admin-1', role: 'ADMIN' };
    next();
  },
  requireRole: (...roles: string[]) =>
    (req: { auth?: { role: string } }, res: { status: (code: number) => { json: (body: unknown) => void } }, next: () => void) => {
      if (req.auth && roles.includes(req.auth.role)) next();
      else res.status(403).json({ error: 'Acesso negado' });
    },
}));
vi.mock('../lib/rateLimit', () => ({ userRateLimit: (_req: unknown, _res: unknown, next: () => void) => next() }));
vi.mock('../lib/audit', () => ({ writeAuditLog: vi.fn(async () => undefined) }));

import adminRoutes from './admin';

afterEach(() => vi.clearAllMocks());

it('returns a short-lived preview URL to admins without exposing the S3 key', async () => {
  prismaMock.verificationAsset.findUnique.mockResolvedValue({
    s3Key: 'verification/provider-1/id_front/private-object',
    contentType: 'image/jpeg',
    sizeBytes: 4096,
  } as never);

  const app = express();
  app.use(express.json());
  app.use('/admin', adminRoutes);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/admin`;
    const response = await fetch(`${url}/verification/cases/case-1/assets/ID_FRONT/url`);
    const body = await response.json();

    expect(response.status, JSON.stringify({
      body,
      verifyCalls: storageMock.verifyVerificationAsset.mock.calls,
      downloadCalls: storageMock.createVerificationAssetDownloadUrl.mock.calls,
    })).toBe(200);
    expect(body).toEqual({ url: 'https://s3.example.test/signed', expiresIn: 60 });
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }

  expect(storageMock.verifyVerificationAsset).toHaveBeenCalledWith({
    s3Key: 'verification/provider-1/id_front/private-object',
    contentType: 'image/jpeg',
    sizeBytes: 4096,
  });
  expect(storageMock.createVerificationAssetDownloadUrl).toHaveBeenCalledWith({
    s3Key: 'verification/provider-1/id_front/private-object',
    contentType: 'image/jpeg',
  });
});