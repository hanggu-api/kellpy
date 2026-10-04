import { Router } from 'express';
import { asyncHandler } from '../lib/asyncHandler';
import { requireAuth } from '../lib/auth';
import { prisma } from '../lib/prisma';

const router = Router();
router.use(requireAuth);

router.get('/', asyncHandler(async (req, res) => {
  const rows = await prisma.notification.findMany({
    where: { userId: req.auth!.userId },
    orderBy: { createdAt: 'desc' },
    take: 100,
  });
  res.json(rows.map((row) => ({ ...row, amount: row.amount?.toNumber() ?? null })));
}));

router.patch('/:id/read', asyncHandler(async (req, res) => {
  const row = await prisma.notification.updateMany({
    where: { id: req.params.id, userId: req.auth!.userId },
    data: { readAt: new Date() },
  });
  if (!row.count) return res.status(404).json({ error: 'Notificação não encontrada' });
  res.status(204).send();
}));

router.patch('/read-all', asyncHandler(async (req, res) => {
  await prisma.notification.updateMany({
    where: { userId: req.auth!.userId, readAt: null },
    data: { readAt: new Date() },
  });
  res.status(204).send();
}));

export default router;
