import { Router } from 'express';
import { requireAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { randomUUID } from 'crypto';

const router = Router();

/**
 * Gera Cobrança Pix Instantânea para a corrida.
 */
router.post('/pix/generate', requireAuth, asyncHandler(async (req, res) => {
  const { serviceRequestId, amount } = req.body || {};
  if (!serviceRequestId) {
    res.status(400).json({ error: 'serviceRequestId e obrigatorio' });
    return;
  }

  const serviceRequest = await prisma.serviceRequest.findUnique({
    where: { id: serviceRequestId },
  });

  if (!serviceRequest) {
    res.status(404).json({ error: 'Solicitacao de corrida nao encontrada' });
    return;
  }

  const finalAmount = amount || (serviceRequest.suggestedPrice ? Number(serviceRequest.suggestedPrice) : 15.00);
  const pixId = `pix_${randomUUID().substring(0, 8)}`;
  
  // Código Copia e Cola Pix BR Code emulado/gerado no padrão EMV
  const qrCodeText = `00020126580014br.gov.bcb.pix0136velodireto-${pixId}@velodireto.com.br5204000053039865405${finalAmount.toFixed(2)}5802BR5910VeloDireto6009Imperatriz62070503***6304ABCD`;

  res.json({
    pixId,
    amount: finalAmount,
    qrCodeText,
    qrCodeUrl: `https://api.qrserver.com/v1/create-qr-code/?size=250x250&data=${encodeURIComponent(qrCodeText)}`,
    expiresInSeconds: 600,
    status: 'PENDING',
  });
}));

/**
 * Verifica Status do Pagamento Pix
 */
router.post('/pix/verify', requireAuth, asyncHandler(async (req, res) => {
  const { serviceRequestId } = req.body || {};
  if (!serviceRequestId) {
    res.status(400).json({ error: 'serviceRequestId e obrigatorio' });
    return;
  }

  const serviceRequest = await prisma.serviceRequest.findUnique({
    where: { id: serviceRequestId },
  });

  if (!serviceRequest) {
    res.status(404).json({ error: 'Corrida nao encontrada' });
    return;
  }

  // Se a corrida ja esta paga ou em andamento
  const isPaid = serviceRequest.paymentStatus === 'PAID';

  res.json({
    serviceRequestId,
    paymentStatus: isPaid ? 'PAID' : 'PENDING',
    paidAt: serviceRequest.paidAt,
  });
}));

export default router;
