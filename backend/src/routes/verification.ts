import { Router } from 'express';
import { randomUUID } from 'crypto';
import { VerificationAssetType, VerificationStatus } from '@prisma/client';
import { requireAuth, requireRole } from '../lib/auth';
import { userRateLimit } from '../lib/rateLimit';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { writeAuditLog } from '../lib/audit';
import {
  createLivenessSession,
  createUploadUrl,
  getLivenessResult,
  getTemporaryLivenessCredentials,
  livenessCredentialsConfigured,
  verifyVerificationAsset,
  verificationConfigured,
} from '../lib/awsVerification';
import { parseBody } from '../lib/validation';
import { z } from 'zod';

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
    select: { vehicleType: true, vehicleModel: true, vehicleColor: true, vehiclePlate: true },
  });
  res.json({
    configured: verificationConfigured,
    status: verification?.status ?? null,
    consentAt: verification?.consentAt ?? null,
    reviewedAt: verification?.reviewedAt ?? null,
    rejectionReason: verification?.rejectionReason ?? null,
    assets: verification?.assets ?? [],
    requiredAssets: requiredProviderAssets,
    vehicle: provider ?? null,
  });
}));

router.post('/client/liveness/session', requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const parsed = parseBody(consentSchema, req.body);
  if (parsed.error) { res.status(400).json({ error: 'Consentimento facial obrigatorio' }); return; }
  if (!verificationConfigured) { res.status(503).json({ error: 'Verificacao AWS ainda nao configurada' }); return; }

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
  if (!verificationConfigured) { res.status(503).json({ error: 'Armazenamento AWS ainda nao configurado' }); return; }
  const verification = await prisma.verificationCase.upsert({
    where: { userId: req.auth!.userId },
    create: { userId: req.auth!.userId },
    update: {},
  });
  const upload = await createUploadUrl({ userId: req.auth!.userId, type, contentType, sizeBytes });
  const asset = await prisma.verificationAsset.upsert({
    where: { caseId_type: { caseId: verification.id, type } },
    create: { caseId: verification.id, type, s3Key: upload.key, contentType, sizeBytes },
    update: { s3Key: upload.key, contentType, sizeBytes, createdAt: new Date() },
  });
  res.status(201).json({ assetId: asset.id, type: asset.type, uploadUrl: upload.uploadUrl, expiresIn: 600 });
}));

router.post('/provider/submit', requireRole('PROVIDER'), asyncHandler(async (req, res) => {
  const verification = await prisma.verificationCase.findUnique({ where: { userId: req.auth!.userId }, include: { assets: true } });
  if (!verification) { res.status(400).json({ error: 'Envie os arquivos obrigatorios antes de enviar' }); return; }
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
  const updated = await prisma.verificationCase.update({ where: { id: verification.id }, data: { status: VerificationStatus.IN_REVIEW, rejectionReason: null } });
  await writeAuditLog({ actorId: req.auth!.userId, action: 'PROVIDER_VERIFICATION_SUBMITTED', entityType: 'VerificationCase', entityId: updated.id, ip: req.ip });
  res.json({ verificationId: updated.id, status: updated.status });
}));

export default router;
