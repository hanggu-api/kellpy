import { Router } from 'express';
import { randomUUID } from 'crypto';
import { VerificationAssetType, VerificationStatus } from '../lib/legacyEnums';
import Stripe from 'stripe';
import { requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { writeAuditLog } from '../lib/audit';
import {
  ConnectDocumentStorageError,
  ConnectIdentityDocumentSyncResult,
  syncConnectIdentityDocuments,
} from '../lib/stripeConnectIdentityDocuments';
import {
  createLivenessSession,
  getLivenessResult,
  getTemporaryLivenessCredentials,
  livenessConfigured,
  livenessCredentialsConfigured,
} from '../lib/awsVerification';
import {
  createUploadUrl,
  createVerificationAssetDownloadUrl,
  verifyVerificationAsset,
  verificationStorageConfigured,
} from '../lib/verificationStorage';
import { parseBody } from '../lib/validation';
import { z } from 'zod';
import logger from '../lib/logger';
import { config } from '../lib/config';

const router = Router();
router.use(requireAuth, userRateLimit);

const consentSchema = z.object({ consent: z.literal(true) });
const assetSchema = z.object({
  type: z.nativeEnum(VerificationAssetType),
  contentType: z.string().regex(/^[a-z]+\/[a-z0-9.+-]+$/i),
  sizeBytes: z.number().int().positive(),
});

const requiredProviderAssets: VerificationAssetType[] = [
  VerificationAssetType.ID_FRONT,
  VerificationAssetType.ID_BACK,
  VerificationAssetType.VEHICLE_PHOTO,
  VerificationAssetType.VEHICLE_VIDEO,
];

const limits: Record<VerificationAssetType, { max: number; types: string[] }> = {
  ID_FRONT: { max: 10 * 1024 * 1024, types: ['image/jpeg', 'image/png', 'application/pdf'] },
  ID_BACK: { max: 10 * 1024 * 1024, types: ['image/jpeg', 'image/png', 'application/pdf'] },
  VEHICLE_PHOTO: { max: 10 * 1024 * 1024, types: ['image/jpeg', 'image/png'] },
  VEHICLE_VIDEO: { max: 100 * 1024 * 1024, types: ['video/mp4', 'video/quicktime'] },
};

async function syncProviderIdentityDocuments(userId: string, ip: string | undefined, assets: {
  id: string;
  type: VerificationAssetType;
  s3Key: string;
  contentType: string;
  sizeBytes: number;
}[]): Promise<ConnectIdentityDocumentSyncResult> {
  const provider = await prisma.provider.findUnique({
    where: { userId },
    select: { id: true, stripeAccountId: true, stripeConnectProfileEncrypted: true },
  });
  if (!provider?.stripeAccountId) return { status: 'not_required', requirementsDue: [] };

  try {
    const result = await syncConnectIdentityDocuments({
      providerId: provider.id,
      accountId: provider.stripeAccountId,
      encryptedProfile: provider.stripeConnectProfileEncrypted,
      assets,
    });
    if (result.status === 'submitted') {
      await writeAuditLog({
        actorId: userId,
        action: 'STRIPE_CONNECT_IDENTITY_DOCUMENTS_SUBMITTED',
        entityType: 'Provider',
        entityId: provider.id,
        ip,
      });
    }
    return result;
  } catch (error) {
    if (error instanceof Stripe.errors.StripeError) {
      logger.error('Stripe identity document submission failed', {
        providerId: provider.id,
        stripeCode: error.code,
        stripeType: error.type,
        requestId: error.requestId,
      });
      return { status: 'stripe_error' };
    }
    if (error instanceof ConnectDocumentStorageError) {
      logger.error('Private identity documents could not be read for Stripe submission', {
        providerId: provider.id,
        errorName: error.cause instanceof Error ? error.cause.name : 'UnknownError',
      });
      return { status: 'storage_error' };
    }
    throw error;
  }
}

function respondToIdentityDocumentSync(
  result: ConnectIdentityDocumentSyncResult,
  res: import('express').Response,
): void {
  if (result.status === 'consent_required') {
    res.status(428).json({
      error: 'A Stripe exige seu documento. Reabra o cadastro de recebimentos e aceite o envio condicional de documentos.',
    });
    return;
  }
  if (result.status === 'assets_missing') {
    res.status(409).json({ error: 'Envie novamente as fotos frente e verso do documento de identidade.' });
    return;
  }
  if (result.status === 'stripe_error') {
    res.status(502).json({ error: 'A Stripe não conseguiu receber os documentos. Tente novamente mais tarde.' });
    return;
  }
  if (result.status === 'storage_error') {
    res.status(503).json({ error: 'Não foi possível acessar os documentos privados. Tente novamente mais tarde.' });
    return;
  }
  res.json({
    submitted: result.status === 'submitted',
    requirementsDue: result.requirementsDue,
  });
}

// Estado atual da verificação do usuário autenticado, sem expor referências
// privadas (s3Key nunca sai do backend aqui).
router.get('/me', asyncHandler(async (req, res) => {
  const isClient = req.auth!.role === 'CLIENT';
  const verification = await prisma.verificationCase.findUnique({
    where: { userId: req.auth!.userId },
    include: { assets: { select: { type: true, createdAt: true } } },
  });
  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    select: {
      vehicleType: true,
      vehicleBrand: true,
      vehicleModel: true,
      vehicleColor: true,
      vehicleYear: true,
      vehiclePlate: true,
      vehicleVerificationStatus: true,
      vehicleVerificationRejectionReason: true,
      vehicleVerificationReviewedAt: true,
    },
  });
  res.json({
    configured: verificationStorageConfigured,
    status: verification?.status ?? null,
    consentAt: verification?.consentAt ?? null,
    reviewedAt: verification?.reviewedAt ?? null,
    rejectionReason: verification?.rejectionReason ?? null,
    vehicleVerificationStatus: provider?.vehicleVerificationStatus ?? null,
    vehicleVerificationRejectionReason: provider?.vehicleVerificationRejectionReason ?? null,
    vehicleVerificationReviewedAt: provider?.vehicleVerificationReviewedAt ?? null,
    assets: verification?.assets ?? [],
    requiredAssets: requiredProviderAssets,
    vehicle: provider ?? null,
  });
}));

router.post('/client/liveness/session', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(consentSchema, req.body);
  if (parsed.error) { res.status(400).json({ error: 'Consentimento facial obrigatorio' }); return; }
  if (!livenessConfigured) { res.status(503).json({ error: 'Verificação facial ainda não configurada' }); return; }

  const existing = await prisma.verificationCase.findUnique({ where: { userId: req.auth!.userId } });
  if (existing?.status === VerificationStatus.APPROVED) {
    res.status(409).json({ error: 'Verificacao facial ja aprovada' }); return;
  }
  const sessionId = await createLivenessSession(randomUUID());
  const verification = await prisma.verificationCase.upsert({
    where: { userId: req.auth!.userId },
    create: { userId: req.auth!.userId, consentAt: new Date(), faceSessionId: sessionId, status: VerificationStatus.PENDING },
    update: { consentAt: new Date(), faceSessionId: sessionId, faceConfidence: null, status: VerificationStatus.PENDING, rejectionReason: null },
  });
  await writeAuditLog({ actorId: req.auth!.userId, action: 'FACE_LIVENESS_STARTED', entityType: 'VerificationCase', entityId: verification.id, ip: req.ip });
  res.status(201).json({ verificationId: verification.id, sessionId, status: verification.status });
}));

router.get('/client/liveness/credentials', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!livenessCredentialsConfigured) {
    res.status(503).json({ error: 'Credenciais temporarias de liveness ainda nao configuradas' });
    return;
  }
  const credentials = await getTemporaryLivenessCredentials(req.auth!.userId);
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'FACE_LIVENESS_CREDENTIALS_ISSUED',
    entityType: 'VerificationCase',
    metadata: { expiresAt: credentials.expiration, region: credentials.region },
    ip: req.ip,
  });
  res.json(credentials);
}));

router.get('/client/liveness/:sessionId', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const verification = await prisma.verificationCase.findFirst({ where: { userId: req.auth!.userId, faceSessionId: req.params.sessionId } });
  if (!verification) { res.status(404).json({ error: 'Sessao de verificacao nao encontrada' }); return; }
  const result = await getLivenessResult(req.params.sessionId);
  const confidence = result.Confidence ?? null;
  const status = result.Status === 'SUCCEEDED' && confidence != null && confidence >= 85
    ? VerificationStatus.APPROVED
    : result.Status === 'FAILED' || result.Status === 'EXPIRED'
      ? VerificationStatus.REJECTED
      : VerificationStatus.PENDING;
  const updated = await prisma.verificationCase.update({ where: { id: verification.id }, data: { status, faceConfidence: confidence } });
  if (status !== VerificationStatus.PENDING) {
    await writeAuditLog({ actorId: req.auth!.userId, action: status === VerificationStatus.APPROVED ? 'FACE_LIVENESS_APPROVED' : 'FACE_LIVENESS_REJECTED', entityType: 'VerificationCase', entityId: verification.id, metadata: { confidence }, ip: req.ip });
  }
  res.json({ status: updated.status, confidence: updated.faceConfidence });
}));

router.post('/provider/assets/presign', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const parsed = parseBody(assetSchema, req.body);
  if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados invalidos' }); return; }
  const { type, contentType, sizeBytes } = parsed.data;
  const limit = limits[type];
  if (!limit.types.includes(contentType) || sizeBytes > limit.max) {
    res.status(400).json({ error: 'Tipo ou tamanho de arquivo nao permitido' }); return;
  }
  if (!verificationStorageConfigured) { res.status(503).json({ error: 'Armazenamento Cloudflare R2 ainda não configurado' }); return; }
  const upload = await createUploadUrl({ userId: req.auth!.userId, type, contentType, sizeBytes });
  const asset = await prisma.$transaction(async (tx) => {
    const verification = await tx.verificationCase.upsert({
      where: { userId: req.auth!.userId },
      create: { userId: req.auth!.userId },
      update: {},
    });
    const savedAsset = await tx.verificationAsset.upsert({
      where: { caseId_type: { caseId: verification.id, type } },
      create: { caseId: verification.id, type, s3Key: upload.key, contentType, sizeBytes },
      update: { s3Key: upload.key, contentType, sizeBytes, createdAt: new Date() },
    });
    if (type === VerificationAssetType.ID_FRONT || type === VerificationAssetType.ID_BACK) {
      await tx.verificationCase.update({
        where: { id: verification.id },
        data: { status: VerificationStatus.PENDING, rejectionReason: null, reviewedAt: null },
      });
      await tx.provider.update({
        where: { userId: req.auth!.userId },
        data: { available: false },
      });
    } else {
      await tx.provider.update({
        where: { userId: req.auth!.userId },
        data: {
          vehicleVerificationStatus: VerificationStatus.PENDING,
          vehicleVerificationRejectionReason: null,
          vehicleVerificationReviewedAt: null,
          available: false,
        },
      });
    }
    return savedAsset;
  });
  res.status(201).json({ assetId: asset.id, type: asset.type, uploadUrl: upload.uploadUrl, expiresIn: 600 });
}));

router.get('/provider/assets/:type/url', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const type = Object.values(VerificationAssetType).find((assetType) => assetType === req.params.type);
  if (!type) { res.status(400).json({ error: 'Tipo de arquivo inválido' }); return; }
  const asset = await prisma.verificationAsset.findFirst({
    where: { type, case: { userId: req.auth!.userId } },
    select: { s3Key: true, contentType: true, sizeBytes: true },
  });
  if (!asset) { res.status(404).json({ error: 'Arquivo de verificação não encontrado' }); return; }

  try {
    if (!(await verifyVerificationAsset(asset))) {
      res.status(404).json({ error: 'Arquivo ainda não está disponível no armazenamento' });
      return;
    }
    const url = await createVerificationAssetDownloadUrl({
      s3Key: asset.s3Key,
      contentType: asset.contentType,
    });
    res.set('Cache-Control', 'no-store, private');
    res.json({ url, expiresIn: 60 });
  } catch (error) {
    logger.error('Could not create owner verification asset URL', {
      userId: req.auth!.userId,
      assetType: type,
      errorName: error instanceof Error ? error.name : 'UnknownError',
    });
    res.status(503).json({ error: 'Não foi possível acessar o armazenamento de verificação' });
  }
}));

router.post('/provider/submit', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const verification = await prisma.verificationCase.findUnique({ where: { userId: req.auth!.userId }, include: { assets: true } });
  if (!verification) { res.status(400).json({ error: 'Envie os arquivos obrigatorios antes de enviar' }); return; }
  const provider = await prisma.provider.findUnique({
    where: { userId: req.auth!.userId },
    select: { vehicleVerificationStatus: true },
  });
  if (!provider) { res.status(404).json({ error: 'Perfil de motorista não encontrado' }); return; }
  if (requiredProviderAssets.some((type) => !verification.assets.some((asset) => asset.type === type))) {
    res.status(400).json({ error: 'Documento frente/verso, foto e video do veiculo sao obrigatorios' }); return;
  }
  let uploadedAssets: boolean[];
  try {
    uploadedAssets = await Promise.all(requiredProviderAssets.map(async (type) => {
      const asset = verification.assets.find((candidate) => candidate.type === type)!;
      const limit = limits[type];
      if (!limit.types.includes(asset.contentType) || asset.sizeBytes > limit.max) return false;
      return verifyVerificationAsset(asset);
    }));
  } catch {
    res.status(503).json({ error: 'Nao foi possivel validar os arquivos no armazenamento' });
    return;
  }
  if (uploadedAssets.some((isUploaded) => !isUploaded)) {
    res.status(409).json({ error: 'Um ou mais arquivos estão ausentes ou não correspondem ao envio' });
    return;
  }
  const identityDocuments = verification.status === VerificationStatus.APPROVED
    ? { status: 'not_required' as const, requirementsDue: [] }
    : await syncProviderIdentityDocuments(req.auth!.userId, req.ip, verification.assets);
  if (identityDocuments.status === 'consent_required' || identityDocuments.status === 'assets_missing') {
    respondToIdentityDocumentSync(identityDocuments, res);
    return;
  }
  const [updated, updatedProvider] = await prisma.$transaction([
    verification.status === VerificationStatus.APPROVED
      ? prisma.verificationCase.findUniqueOrThrow({ where: { id: verification.id } })
      : prisma.verificationCase.update({
          where: { id: verification.id },
          data: { status: VerificationStatus.IN_REVIEW, rejectionReason: null, reviewedAt: null },
        }),
    provider.vehicleVerificationStatus === VerificationStatus.APPROVED
      ? prisma.provider.findUniqueOrThrow({ where: { userId: req.auth!.userId } })
      : prisma.provider.update({
          where: { userId: req.auth!.userId },
          data: {
            vehicleVerificationStatus: VerificationStatus.IN_REVIEW,
            vehicleVerificationRejectionReason: null,
            vehicleVerificationReviewedAt: null,
          },
        }),
  ]);
  await writeAuditLog({
    actorId: req.auth!.userId,
    action: 'PROVIDER_VERIFICATION_SUBMITTED',
    entityType: 'VerificationCase',
    entityId: updated.id,
    metadata: { identityStatus: updated.status, vehicleStatus: updatedProvider.vehicleVerificationStatus },
    ip: req.ip,
  });
  res.json({
    verificationId: updated.id,
    status: updated.status,
    vehicleStatus: updatedProvider.vehicleVerificationStatus,
    stripeDocumentsSubmitted: identityDocuments.status === 'submitted',
  });
}));

router.post('/provider/sync-stripe-documents', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  if (config.ridePointOnly) {
    res.status(410).json({
      code: 'STRIPE_FLOW_RETIRED',
      error: 'O envio de documentos à Stripe está desativado no modo Point-only.',
    });
    return;
  }
  const verification = await prisma.verificationCase.findUnique({
    where: { userId: req.auth!.userId },
    select: { assets: { where: { type: { in: [VerificationAssetType.ID_FRONT, VerificationAssetType.ID_BACK] } } } },
  });
  const result = await syncProviderIdentityDocuments(req.auth!.userId, req.ip, verification?.assets ?? []);
  respondToIdentityDocumentSync(result, res);
}));

export default router;
