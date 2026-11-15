import { afterEach, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  verificationAsset: { findUnique: vi.fn(), findFirst: vi.fn() },
  verificationCase: { findUnique: vi.fn(), update: vi.fn() },
  provider: { update: vi.fn() },
  $transaction: vi.fn(),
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

async function requestAdmin(path: string, body?: unknown) {
  const app = express();
  app.use(express.json());
  app.use('/admin', adminRoutes);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/admin${path}`;
    return await fetch(url, {
      method: body === undefined ? 'GET' : 'POST',
      headers: { 'Content-Type': 'application/json' },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
}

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

it('approves identity without changing the independent vehicle status', async () => {
  prismaMock.verificationCase.findUnique.mockResolvedValue({
    id: 'case-1',
    status: 'IN_REVIEW',
    assets: [
      { type: 'ID_FRONT', s3Key: 'front', contentType: 'image/jpeg', sizeBytes: 10 },
      { type: 'ID_BACK', s3Key: 'back', contentType: 'image/jpeg', sizeBytes: 10 },
    ],
    user: { provider: { id: 'provider-1', vehicleVerificationStatus: 'PENDING' } },
  } as never);
  prismaMock.verificationCase.update.mockResolvedValue({
    id: 'case-1',
    status: 'APPROVED',
    reviewedAt: new Date(),
  } as never);

  const response = await requestAdmin('/verification/cases/case-1/approve', { scope: 'identity' });

  expect(response.status).toBe(200);
  expect(prismaMock.verificationCase.update).toHaveBeenCalledWith(expect.objectContaining({
    where: { id: 'case-1' },
    data: expect.objectContaining({ status: 'APPROVED' }),
  }));
  expect(prismaMock.provider.update).not.toHaveBeenCalled();
});

it('approves vehicle without changing identity status', async () => {
  prismaMock.verificationCase.findUnique.mockResolvedValue({
    id: 'case-1',
    status: 'APPROVED',
    assets: [
      { type: 'VEHICLE_PHOTO', s3Key: 'photo', contentType: 'image/jpeg', sizeBytes: 10 },
      { type: 'VEHICLE_VIDEO', s3Key: 'video', contentType: 'video/mp4', sizeBytes: 10 },
    ],
    user: { provider: { id: 'provider-1', vehicleVerificationStatus: 'IN_REVIEW' } },
  } as never);
  prismaMock.provider.update.mockResolvedValue({
    id: 'provider-1',
    vehicleVerificationStatus: 'APPROVED',
    vehicleVerificationReviewedAt: new Date(),
  } as never);

  const response = await requestAdmin('/verification/cases/case-1/approve', { scope: 'vehicle' });

  expect(response.status).toBe(200);
  expect(prismaMock.provider.update).toHaveBeenCalledWith(expect.objectContaining({
    where: { id: 'provider-1' },
    data: expect.objectContaining({ vehicleVerificationStatus: 'APPROVED' }),
  }));
  expect(prismaMock.verificationCase.update).not.toHaveBeenCalled();
});

it('allows an admin to approve uploaded vehicle documents before the driver submits the case', async () => {
  prismaMock.verificationCase.findUnique.mockResolvedValue({
    id: 'case-1',
    status: 'APPROVED',
    assets: [
      { type: 'VEHICLE_PHOTO', s3Key: 'photo', contentType: 'image/jpeg', sizeBytes: 10 },
      { type: 'VEHICLE_VIDEO', s3Key: 'video', contentType: 'video/mp4', sizeBytes: 10 },
    ],
    user: { provider: { id: 'provider-1', vehicleVerificationStatus: 'PENDING' } },
  } as never);
  prismaMock.provider.update.mockResolvedValue({
    id: 'provider-1',
    vehicleVerificationStatus: 'APPROVED',
    vehicleVerificationReviewedAt: new Date(),
  } as never);

  const response = await requestAdmin('/verification/cases/case-1/approve', { scope: 'vehicle' });

  expect(response.status).toBe(200);
  expect(storageMock.verifyVerificationAsset).toHaveBeenCalledTimes(2);
  expect(prismaMock.provider.update).toHaveBeenCalledWith(expect.objectContaining({
    where: { id: 'provider-1' },
    data: expect.objectContaining({ vehicleVerificationStatus: 'APPROVED' }),
  }));
});

it('rejects only the vehicle and deactivates the provider until re-review', async () => {
  prismaMock.verificationCase.findUnique.mockResolvedValue({
    id: 'case-1',
    status: 'APPROVED',
    assets: [
      { type: 'VEHICLE_PHOTO', s3Key: 'photo', contentType: 'image/jpeg', sizeBytes: 10 },
      { type: 'VEHICLE_VIDEO', s3Key: 'video', contentType: 'video/mp4', sizeBytes: 10 },
    ],
    user: { provider: { id: 'provider-1', vehicleVerificationStatus: 'IN_REVIEW' } },
  } as never);
  prismaMock.provider.update.mockResolvedValue({
    id: 'provider-1',
    vehicleVerificationStatus: 'REJECTED',
    vehicleVerificationReviewedAt: new Date(),
  } as never);

  const response = await requestAdmin('/verification/cases/case-1/reject', {
    scope: 'vehicle',
    reason: 'Placa ilegível',
  });

  expect(response.status).toBe(200);
  expect(prismaMock.provider.update).toHaveBeenCalledWith(expect.objectContaining({
    where: { id: 'provider-1' },
    data: expect.objectContaining({
      available: false,
      vehicleVerificationStatus: 'REJECTED',
      vehicleVerificationRejectionReason: 'Placa ilegível',
    }),
  }));
  expect(prismaMock.verificationCase.update).not.toHaveBeenCalled();
});

it('requires a rejection reason and review scope', async () => {
  const noScope = await requestAdmin('/verification/cases/case-1/reject', { reason: 'Documento ilegível' });
  expect(noScope.status).toBe(400);

  const noReason = await requestAdmin('/verification/cases/case-1/reject', {
    scope: 'vehicle',
    reason: '  ',
  });
  expect(noReason.status).toBe(400);
  expect(prismaMock.verificationCase.findUnique).not.toHaveBeenCalled();
});