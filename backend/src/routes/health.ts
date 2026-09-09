import { Router } from 'express';
import { prisma } from '../lib/prisma';

const router = Router();

router.get('/health', async (_req, res) => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    res.json({ status: 'ok', service: 'uber-backend', db: 'ok', version: '1.0.0' });
  } catch {
    res.status(503).json({ status: 'degraded', service: 'uber-backend', db: 'down', version: '1.0.0' });
  }
});

export default router;
