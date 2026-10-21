import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const prismaMock = vi.hoisted(() => ({
  verificationCase: {
    findUnique: vi.fn(),
    update: vi.fn(),
  },
  provider: {
    findUnique: vi.fn(),
  },
}));

const awsMock = vi.hoisted(() => ({
  createLivenessSession: vi.fn(),
  getLivenessResult: vi.fn(),
  getTemporaryLivenessCredentials: vi.fn(),
  livenessConfigured: true,
  livenessCredentialsConfigured: true,
}));

const storageMock = vi.hoisted(() => ({
  createUploadUrl: vi.fn(),
  getVerificationAssetBytes: vi.fn(),
  verifyVerificationAsset: vi.fn(),
  createVerificationAssetDownloadUrl: vi.fn(),
  verificationStorageConfigured: true,
}));

const connectDocumentsMock = vi.hoisted(() => ({
  syncConnectIdentityDocuments: vi.fn(),
  ConnectDocumentStorageError: class extends Error {},
}));
const configMock = vi.hoisted(() => ({ ridePointOnly: false }));

vi.mock('../lib/prisma', () => ({ prisma: prismaMock }));
vi.mock('../lib/awsVerification', () => awsMock);
vi.mock('../lib/verificationStorage', () => storageMock);
vi.mock('../lib/stripeConnectIdentityDocuments', () => connectDocumentsMock);
vi.mock('../lib/config', () => ({ config: configMock }));
vi.mock('../lib/auth', () => ({
  requireAuth: (req: { auth?: { userId: string; role: string } }, _res: unknown, next: () => void) => {
    req.auth = { userId: 'provider-user-1', role: 'PROVIDER' };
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

import router from './verification';

const requiredAssets = [
  { type: 'ID_FRONT', s3Key: 'front', contentType: 'image/jpeg', sizeBytes: 100 },
  { type: 'ID_BACK', s3Key: 'back', contentType: 'image/jpeg', sizeBytes: 100 },
  { type: 'VEHICLE_PHOTO', s3Key: 'photo', contentType: 'image/jpeg', sizeBytes: 100 },
  { type: 'VEHICLE_VIDEO', s3Key: 'video', contentType: 'video/mp4', sizeBytes: 100 },
];

async function withApi(run: (url: string) => Promise<void>) {
  const app = express();
  app.use(express.json());
  app.use('/verification', router);
  const server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  try {
    await run(`http://127.0.0.1:${(server.address() as AddressInfo).port}/verification`);
  } finally {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
  }
}

afterEach(() => vi.clearAllMocks());

beforeEach(() => {
  configMock.ridePointOnly = false;
  storageMock.verificationStorageConfigured = true;
  awsMock.livenessConfigured = true;
  awsMock.livenessCredentialsConfigured = true;
  prismaMock.provider.findUnique.mockResolvedValue(null);
  connectDocumentsMock.syncConnectIdentityDocuments.mockResolvedValue({
    status: 'not_required',
    requirementsDue: [],
  });
});

describe('provider verification submission', () => {
  it('retires Stripe identity-document sync in Point-only mode', async () => {
    configMock.ridePointOnly = true;

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/sync-stripe-documents`, {
        method: 'POST',
      });

      expect(response.status).toBe(410);
      expect(await response.json()).toMatchObject({
        code: 'STRIPE_FLOW_RETIRED',
      });
    });

    expect(connectDocumentsMock.syncConnectIdentityDocuments).not.toHaveBeenCalled();
  });

  it('reports Cloudflare R2 as unconfigured without creating an upload record', async () => {
    storageMock.verificationStorageConfigured = false;

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/assets/presign`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          type: 'ID_FRONT',
          contentType: 'image/jpeg',
          sizeBytes: 100,
        }),
      });

      expect(response.status).toBe(503);
      expect(await response.json()).toEqual({
        error: 'Armazenamento Cloudflare R2 ainda não configurado',
      });
    });

    expect(prismaMock.verificationCase.findUnique).not.toHaveBeenCalled();
  });

  it('does not submit until every S3 object matches its recorded metadata', async () => {
    prismaMock.verificationCase.findUnique.mockResolvedValue({ id: 'case-1', assets: requiredAssets } as never);
    prismaMock.verificationCase.update.mockResolvedValue({ id: 'case-1', status: 'IN_REVIEW' } as never);
    storageMock.verifyVerificationAsset
      .mockResolvedValueOnce(true)
      .mockResolvedValueOnce(true)
      .mockResolvedValueOnce(false);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/submit`, { method: 'POST' });

      expect(response.status).toBe(409);
      expect(await response.json()).toMatchObject({ error: 'Um ou mais arquivos estão ausentes ou não correspondem ao envio' });
    });

    expect(storageMock.verifyVerificationAsset).toHaveBeenCalledTimes(4);
    expect(prismaMock.verificationCase.update).not.toHaveBeenCalled();
  });

  it('does not contact S3 or Stripe when a provider has no connected Stripe account', async () => {
    prismaMock.verificationCase.findUnique.mockResolvedValue({ assets: [] } as never);

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/sync-stripe-documents`, { method: 'POST' });

      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ submitted: false, requirementsDue: [] });
    });

    expect(storageMock.getVerificationAssetBytes).not.toHaveBeenCalled();
    expect(connectDocumentsMock.syncConnectIdentityDocuments).not.toHaveBeenCalled();
  });

  it('requires renewed consent before sending documents when Stripe asks for identity verification', async () => {
    prismaMock.provider.findUnique.mockResolvedValue({
      id: 'provider-1',
      stripeAccountId: 'acct_1',
      stripeConnectProfileEncrypted: 'encrypted-profile',
    } as never);
    prismaMock.verificationCase.findUnique.mockResolvedValue({ assets: [] } as never);
    connectDocumentsMock.syncConnectIdentityDocuments.mockResolvedValue({
      status: 'consent_required',
      requirementsDue: ['identity.individual.documents.primary_verification'],
    });

    await withApi(async (url) => {
      const response = await fetch(`${url}/provider/sync-stripe-documents`, { method: 'POST' });

      expect(response.status).toBe(428);
      expect(await response.json()).toEqual({
        error: 'A Stripe exige seu documento. Reabra o cadastro de recebimentos e aceite o envio condicional de documentos.',
      });
    });

    expect(connectDocumentsMock.syncConnectIdentityDocuments).toHaveBeenCalledWith(
      expect.objectContaining({
        providerId: 'provider-1',
        accountId: 'acct_1',
        encryptedProfile: 'encrypted-profile',
        assets: [],
      }),
    );
  });
});