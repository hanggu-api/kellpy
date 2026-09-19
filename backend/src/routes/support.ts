import { Router } from 'express';
import { prisma } from '../lib/prisma';
import { requireAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';

const router = Router();
router.use(requireAuth);

router.post('/tickets', asyncHandler(async (req, res) => {
  const subject = String(req.body?.subject ?? '').trim();
  const message = String(req.body?.message ?? '').trim();
  if (subject.length < 3 || subject.length > 120 || message.length < 5 || message.length > 4000) {
    res.status(400).json({ error: 'Informe assunto e mensagem válidos' });
    return;
  }
  const ticket = await prisma.supportTicket.create({
    data: { userId: req.auth!.userId, subject, message },
    select: { id: true, subject: true, message: true, status: true, createdAt: true },
  });
  res.status(201).json(ticket);
}));

router.get('/tickets', asyncHandler(async (req, res) => {
  const tickets = await prisma.supportTicket.findMany({
    where: { userId: req.auth!.userId },
    orderBy: { createdAt: 'desc' },
    take: 50,
    select: { id: true, subject: true, message: true, status: true, createdAt: true },
  });
  res.json(tickets);
}));

export default router;
