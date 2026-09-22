import { Router } from 'express';
import { Prisma } from '@prisma/client';
import { requireAuth, requireRole } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { config } from '../lib/config';
import { isValidMercadoPagoSignature, mercadoPagoRequest } from '../lib/mercadoPago';
import { checkoutResultFromOrder, createOrderPayload, MercadoPagoOrder, paymentStatusFromOrder } from '../lib/mercadoPagoOrders';
import { liveHub } from '../lib/ws';
import { writeAuditLog } from '../lib/audit';
import { checkoutSchema, parseBody } from '../lib/validation';

const router = Router();

function toAmount(value: unknown): number {
  if (typeof value === 'number') return value;
  if (typeof value === 'string') return Number(value);
  if (value && typeof value === 'object' && 'toString' in value) return Number(String(value));
  return 0;
}

router.post('/checkout/:serviceId', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
   if (!config.mercadoPagoAccessToken) { res.status(503).json({ error: 'Mercado Pago não está configurado' }); return; }
   const parsed = parseBody(checkoutSchema, req.body ?? {});
   if (parsed.error) { res.status(400).json({ error: parsed.error }); return; }
   const service = await prisma.serviceRequest.findUnique({
     where: { id: req.params.serviceId },
     include: { client: { select: { email: true } } },
   });
   if (!service || service.clientId !== req.auth!.userId) { res.status(404).json({ error: 'Corrida não encontrada' }); return; }
   if (service.status !== 'COMPLETED') { res.status(409).json({ error: 'O pagamento é liberado após a conclusão da corrida' }); return; }
   if (!['PIX', 'CARD'].includes(service.paymentMethod)) { res.status(409).json({ error: 'Esta corrida foi escolhida para pagamento em dinheiro' }); return; }
   if (service.paymentStatus === 'PAID') { res.status(409).json({ error: 'A corrida já foi paga' }); return; }
   const amount = toAmount((service as any).finalAmount);
   if (!Number.isFinite(amount) || amount <= 0) { res.status(409).json({ error: 'Valor final indisponível para pagamento' }); return; }
   if (!service.client.email) { res.status(409).json({ error: 'Informe um e-mail válido no perfil antes de pagar' }); return; }
   const card = parsed.data?.cardToken
     ? {
         cardToken: parsed.data.cardToken,
         paymentMethodId: parsed.data.paymentMethodId!,
         paymentMethodType: parsed.data.paymentMethodType!,
         installments: parsed.data.installments,
       }
     : undefined;
   if (service.paymentMethod === 'CARD' && !card) {
     res.status(400).json({ error: 'Token do cartão é obrigatório para pagamento com cartão' });
     return;
   }
   if (service.paymentMethod === 'PIX' && card) {
     res.status(400).json({ error: 'Dados de cartão não são aceitos para pagamento Pix' });
     return;
   }
   const idempotencyKey = req.header('Idempotency-Key')?.trim() || `ride:${service.id}:checkout`;
   if (idempotencyKey.length < 8 || idempotencyKey.length > 100) { res.status(400).json({ error: 'Idempotency-Key inválida' }); return; }
   const existing = await (prisma as any).paymentTransaction.findUnique({ where: { idempotencyKey } });
   if (existing?.externalId && existing.providerPayload) {
     const order = existing.providerPayload as unknown as MercadoPagoOrder;
     res.json({ serviceId: service.id, amount, ...checkoutResultFromOrder(order) });
     return;
   }
   const order = await mercadoPagoRequest<MercadoPagoOrder>(
     config.mercadoPagoAccessToken,
     '/v1/orders',
     {
       method: 'POST',
       headers: { 'X-Idempotency-Key': idempotencyKey },
       body: JSON.stringify(createOrderPayload({ amount, serviceId: service.id, payerEmail: service.client.email, card })),
     },
   );
   if (!order.id) { res.status(502).json({ error: 'Mercado Pago retornou uma order inválida' }); return; }
   const result = checkoutResultFromOrder(order);
   const transaction = await (prisma as any).paymentTransaction.upsert({
     where: { idempotencyKey },
     update: { externalId: order.id, checkoutUrl: result.pix?.ticketUrl, amount, providerPayload: order as Prisma.InputJsonValue },
     create: { serviceRequestId: service.id, method: service.paymentMethod, amount, idempotencyKey, externalId: order.id, checkoutUrl: result.pix?.ticketUrl, providerPayload: order as Prisma.InputJsonValue },
   });
   await prisma.serviceRequest.update({ where: { id: service.id }, data: { paymentExternalId: order.id } as any });
   res.json({ serviceId: service.id, amount, ...result, paymentStatus: transaction.status === 'PENDING' ? result.paymentStatus : transaction.status });
}));

router.post('/webhooks/mercadopago', asyncHandler(async (req, res) => {
  const dataId = String(req.body?.data?.id ?? req.query['data.id'] ?? '');
  if (!config.mercadoPagoWebhookSecret || !isValidMercadoPagoSignature(
    req.header('x-signature'), req.header('x-request-id'), dataId, config.mercadoPagoWebhookSecret,
  )) {
    res.status(401).json({ error: 'Assinatura inválida' });
    return;
  }
  if (req.body?.type !== 'order' && req.query.type !== 'order') { res.sendStatus(204); return; }
  if (!config.mercadoPagoAccessToken || !dataId) { res.sendStatus(204); return; }
  const order = await mercadoPagoRequest<MercadoPagoOrder>(config.mercadoPagoAccessToken, `/v1/orders/${encodeURIComponent(dataId)}`);
  const serviceId = order.external_reference;
  if (!serviceId || !order.id) { res.sendStatus(204); return; }
  const service = await prisma.serviceRequest.findUnique({ where: { id: serviceId }, select: { finalAmount: true, paymentMethod: true } as any }) as any;
  if (!service || service.paymentMethod === 'CASH') { res.sendStatus(204); return; }
  const transaction = await (prisma as any).paymentTransaction.findFirst({
    where: {
      serviceRequestId: serviceId,
      OR: [{ externalId: String(order.id) }, { status: { in: ['PENDING', 'FAILED'] } }],
    },
    orderBy: { createdAt: 'desc' },
  });
  const expectedAmount = toAmount(service.finalAmount);
  if (!transaction || Math.abs(toAmount(order.total_amount) - expectedAmount) > 0.01) {
    if (transaction) {
      await (prisma as any).paymentTransaction.update({
        where: { id: transaction.id },
        data: { status: 'FAILED', providerPayload: order as Prisma.InputJsonValue },
      });
    }
    await writeAuditLog({ action: 'PAYMENT_AMOUNT_MISMATCH', entityType: 'ServiceRequest', entityId: serviceId, metadata: { orderId: String(order.id), expectedAmount, receivedAmount: order.total_amount } });
    res.sendStatus(200);
    return;
  }
  const status = paymentStatusFromOrder(order);
  await prisma.$transaction([
    (prisma as any).paymentTransaction.update({ where: { id: transaction.id }, data: { status, providerPayload: order as Prisma.InputJsonValue } }),
    prisma.serviceRequest.update({ where: { id: serviceId }, data: { paymentStatus: status, paidAt: status === 'PAID' ? new Date() : undefined } as any }),
  ]);
  if (status === 'PAID') {
    liveHub.sendToService(serviceId, 'service:payment', { serviceId, paymentStatus: 'PAID' });
  }
  await writeAuditLog({ action: `MERCADO_PAGO_${status}`, entityType: 'ServiceRequest', entityId: serviceId, metadata: { orderId: String(order.id), amount: expectedAmount } });
  res.sendStatus(200);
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

  if (!serviceRequest || serviceRequest.clientId !== req.auth!.userId) {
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
