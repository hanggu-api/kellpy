import { Router } from 'express';
import { Prisma } from '@prisma/client';
import { requireAuth, requireRole } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { config } from '../lib/config';
import { isValidMercadoPagoSignature, MercadoPagoRequestError, mercadoPagoRequest } from '../lib/mercadoPago';
import {
  checkoutResultFromOrder,
  createOrderPayload,
  MercadoPagoOrder,
  mercadoPagoOrderForStorage,
  paymentStatusFromOrder,
} from '../lib/mercadoPagoOrders';
import { liveHub } from '../lib/ws';
import { writeAuditLog } from '../lib/audit';
import { checkoutSchema, parseBody, savedCardSchema } from '../lib/validation';
import logger from '../lib/logger';

const router = Router();

router.get('/public-config', (_req, res) => {
  res.json({ publicKey: config.mercadoPagoPublicKey ?? null });
});

function publicCard(card: {
  id?: string;
  last_four_digits?: string;
  payment_method?: { id?: string; name?: string; payment_type_id?: string };
  security_code?: { length?: number };
}) {
  return {
    id: card.id,
    brand: card.payment_method?.name ?? card.payment_method?.id ?? 'Cartão',
    last4: card.last_four_digits ?? '',
    paymentMethodId: card.payment_method?.id ?? null,
    paymentMethodType: card.payment_method?.payment_type_id ?? null,
    securityCodeLength: card.security_code?.length ?? 3,
  };
}

router.get('/cards', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.mercadoPagoAccessToken) { res.status(503).json({ error: 'Mercado Pago não está configurado' }); return; }
  const customer = await (prisma as any).mercadoPagoCustomer.findUnique({ where: { userId: req.auth!.userId } });
  if (!customer) { res.json({ cards: [] }); return; }
  const cards = await mercadoPagoRequest<Array<{
    id?: string;
    last_four_digits?: string;
    payment_method?: { id?: string; name?: string; payment_type_id?: string };
    security_code?: { length?: number };
  }>>(
    config.mercadoPagoAccessToken,
    `/v1/customers/${encodeURIComponent(customer.externalCustomerId)}/cards`,
  );
  res.json({ cards: cards.map(publicCard).filter((card) => card.id) });
}));

router.get('/checkout/:serviceId/config', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.mercadoPagoAccessToken) { res.status(503).json({ error: 'Mercado Pago não está configurado' }); return; }
  const service = await prisma.serviceRequest.findUnique({
    where: { id: req.params.serviceId },
    select: { id: true, clientId: true, status: true, paymentStatus: true, paymentMethod: true, finalAmount: true },
  });
  if (!service || service.clientId !== req.auth!.userId) {
    res.status(404).json({ error: 'Corrida não encontrada' });
    return;
  }
  if (service.status !== 'COMPLETED' || service.paymentMethod !== 'CARD' || service.paymentStatus === 'PAID') {
    res.status(409).json({ error: 'Esta corrida não está disponível para pagamento com cartão' });
    return;
  }
  const amount = toAmount(service.finalAmount);
  if (!Number.isFinite(amount) || amount <= 0) {
    res.status(409).json({ error: 'Valor final indisponível para pagamento' });
    return;
  }

  const customer = await (prisma as any).mercadoPagoCustomer.findUnique({ where: { userId: req.auth!.userId } });
  if (!customer) {
    res.json({ amount, customerId: null, cards: [] });
    return;
  }
  const cards = await mercadoPagoRequest<Array<{
    id?: string;
    last_four_digits?: string;
    payment_method?: { id?: string; name?: string; payment_type_id?: string };
    security_code?: { length?: number };
  }>>(
    config.mercadoPagoAccessToken,
    `/v1/customers/${encodeURIComponent(customer.externalCustomerId)}/cards`,
  );
  res.json({
    amount,
    customerId: customer.externalCustomerId,
    cards: cards.map(publicCard).filter((card) => card.id),
  });
}));

router.delete('/cards/:cardId', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  if (!config.mercadoPagoAccessToken) { res.status(503).json({ error: 'Mercado Pago não está configurado' }); return; }
  const cardId = req.params.cardId.trim();
  if (!cardId) { res.status(400).json({ error: 'Cartão inválido' }); return; }
  const customer = await (prisma as any).mercadoPagoCustomer.findUnique({ where: { userId: req.auth!.userId } });
  if (!customer) { res.status(404).json({ error: 'Cartão não encontrado' }); return; }
  const cards = await mercadoPagoRequest<Array<{ id?: string | number }>>(
    config.mercadoPagoAccessToken,
    `/v1/customers/${encodeURIComponent(customer.externalCustomerId)}/cards`,
  );
  if (!cards.some((card) => String(card.id) === cardId)) {
    res.status(404).json({ error: 'Cartão não encontrado' });
    return;
  }
  await mercadoPagoRequest<unknown>(
    config.mercadoPagoAccessToken,
    `/v1/customers/${encodeURIComponent(customer.externalCustomerId)}/cards/${encodeURIComponent(cardId)}`,
    { method: 'DELETE' },
  );
  res.sendStatus(204);
}));

router.post('/cards', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
  const requestId = (req.header('x-request-id') ?? String(res.getHeader('x-request-id') ?? ''))
    .match(/^[0-9a-f-]{36}$/i)?.[0];
  let stage = 'validating_request';

  try {
    logger.info('Cadastro de cartão tokenizado recebido', { requestId });
    if (!config.mercadoPagoAccessToken) {
      res.status(503).json({ error: 'Mercado Pago não está configurado' });
      return;
    }
    const parsed = parseBody(savedCardSchema, req.body);
    if (parsed.error || !parsed.data) {
      res.status(400).json({ error: parsed.error ?? 'Token de cartão inválido' });
      return;
    }

    const userId = req.auth!.userId;
    stage = 'loading_client';
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: { email: true, name: true },
    });
    if (!user?.email) {
      res.status(409).json({
        error: 'Informe um e-mail válido no perfil antes de cadastrar cartão',
      });
      return;
    }

    stage = 'loading_payment_customer';
    let customer = await (prisma as any).mercadoPagoCustomer.findUnique({
      where: { userId },
    });
    if (!customer) {
      stage = 'creating_payment_customer';
      const created = await mercadoPagoRequest<{ id?: string }>(
        config.mercadoPagoAccessToken,
        '/v1/customers',
        {
          method: 'POST',
          headers: { 'X-Idempotency-Key': `customer:${userId}` },
          body: JSON.stringify({ email: user.email, first_name: user.name }),
        },
      );
      if (!created.id) {
        res.status(502).json({ error: 'Mercado Pago não retornou o cliente' });
        return;
      }

      stage = 'persisting_payment_customer';
      customer = await (prisma as any).mercadoPagoCustomer.upsert({
        where: { userId },
        update: { externalCustomerId: created.id },
        create: { userId, externalCustomerId: created.id },
      });
    }

    stage = 'checking_existing_cards';
    const customerCardsPath =
      `/v1/customers/${encodeURIComponent(customer.externalCustomerId)}/cards`;
    const existingCards = await mercadoPagoRequest<Array<{ id?: string | number }>>(
      config.mercadoPagoAccessToken,
      customerCardsPath,
    );
    if (existingCards.length > 0) {
      res.status(409).json({
        error: 'Você já possui um cartão cadastrado. Remova-o antes de adicionar outro.',
      });
      return;
    }

    stage = 'saving_tokenized_card';
    const card = await mercadoPagoRequest<{
      id?: string;
      last_four_digits?: string;
      payment_method?: { id?: string; name?: string };
    }>(
      config.mercadoPagoAccessToken,
      customerCardsPath,
      { method: 'POST', body: JSON.stringify({ token: parsed.data.token }) },
    );
    if (!card.id) {
      res.status(502).json({ error: 'Mercado Pago não retornou o cartão salvo' });
      return;
    }
    logger.info('Cartão tokenizado salvo', { requestId });
    res.status(201).json({ card: publicCard(card) });
  } catch (error) {
    logger.error('Falha ao cadastrar cartão tokenizado', {
      requestId,
      stage,
      error: error instanceof Error ? error.message : String(error),
      stack: error instanceof Error ? error.stack : undefined,
      ...(error instanceof MercadoPagoRequestError ? {
        providerStatus: error.statusCode,
        providerCode: error.providerCode,
        providerMessage: error.providerMessage,
        providerCauses: error.providerCauses,
        providerRequestId: error.providerRequestId,
        providerResponseKeys: error.providerResponseKeys,
      } : {}),
    });
    if (
      stage === 'saving_tokenized_card' &&
      error instanceof MercadoPagoRequestError &&
      error.statusCode === 400 &&
      error.providerCode === '132'
    ) {
      res.status(422).json({
        code: 'CARD_NOT_AVAILABLE',
        error: 'O Mercado Pago não aceita este cartão para cadastro. Confira se a bandeira é compatível com sua conta ou tente outro cartão de crédito.',
      });
      return;
    }
    throw error;
  }
}));

function toAmount(value: unknown): number {
  if (typeof value === 'number') return value;
  if (typeof value === 'string') return Number(value);
  if (value && typeof value === 'object' && 'toString' in value) return Number(String(value));
  return 0;
}

async function postDeferredCardFareBalance(
  tx: any,
  serviceId: string,
  clientId: string,
  amount: number,
): Promise<number> {
  const deferredAmount = Math.max(0, amount);
  const posted = await tx.serviceRequest.updateMany({
    where: { id: serviceId, deferredCardFareBalancePostedAt: null },
    data: {
      deferredCardFareBalance: deferredAmount,
      deferredCardFareBalancePostedAt: new Date(),
    },
  });
  if (posted.count === 1 && deferredAmount > 0) {
    await tx.user.update({
      where: { id: clientId },
      data: { pendingCardFareBalance: { increment: deferredAmount } },
    });
  }
  return deferredAmount;
}

async function restoreCarriedRideBalances(tx: any, service: {
  id: string;
  clientId: string;
  carriedCardFareBalance?: unknown;
  carriedCancellationFee?: unknown;
}): Promise<void> {
  const released = await tx.serviceRequest.updateMany({
    where: {
      id: service.id,
      carriedFareBalanceReleasedAt: null,
    },
    data: { carriedFareBalanceReleasedAt: new Date() },
  });
  if (released.count !== 1) return;

  const cardBalance = toAmount(service.carriedCardFareBalance);
  const cancellationFee = toAmount(service.carriedCancellationFee);
  if (cardBalance === 0 && cancellationFee === 0) return;
  await tx.user.update({
    where: { id: service.clientId },
    data: {
      ...(cardBalance > 0 ? { pendingCardFareBalance: { increment: cardBalance } } : {}),
      ...(cancellationFee > 0 ? { pendingCancellationFee: { increment: cancellationFee } } : {}),
    },
  });
}

router.post('/checkout/:serviceId', requireAuth, requireRole('CLIENT'), asyncHandler(async (req, res) => {
   const requestId = (req.header('x-request-id') ?? String(res.getHeader('x-request-id') ?? ''))
     .match(/^[0-9a-f-]{36}$/i)?.[0];
   logger.info('Checkout de pagamento recebido', {
     requestId,
     serviceId: req.params.serviceId,
   });
   res.once('finish', () => logger.info('Checkout de pagamento finalizado', {
     requestId,
     serviceId: req.params.serviceId,
     httpStatus: res.statusCode,
   }));
   if (!config.mercadoPagoAccessToken) { res.status(503).json({ error: 'Mercado Pago não está configurado' }); return; }
   const parsed = parseBody(checkoutSchema, req.body ?? {});
   if (parsed.error || !parsed.data) { res.status(400).json({ error: parsed.error ?? 'Dados do cartão inválidos' }); return; }
   const service = await prisma.serviceRequest.findUnique({
     where: { id: req.params.serviceId },
     include: { client: { select: { email: true, name: true } } },
   });
   if (!service || service.clientId !== req.auth!.userId) { res.status(404).json({ error: 'Corrida não encontrada' }); return; }
   if (service.status !== 'COMPLETED') { res.status(409).json({ error: 'O pagamento é liberado após a conclusão da corrida' }); return; }
   if (!['PIX', 'CARD'].includes(service.paymentMethod)) { res.status(409).json({ error: 'Esta corrida foi escolhida para pagamento em dinheiro' }); return; }
   if (service.paymentStatus === 'PAID') { res.status(409).json({ error: 'A corrida já foi paga' }); return; }
   const paymentExternalId = service.paymentExternalId;
   const authorization = service.paymentMethod === 'CARD' && paymentExternalId
     ? await (prisma as any).paymentTransaction.findUnique({
         where: { externalId: paymentExternalId },
       })
     : null;
   const preauthorizedOrderId = authorization?.idempotencyKey === `ride:${service.id}:authorization` &&
     authorization.status === 'AUTHORIZED'
     ? paymentExternalId
     : null;
   const isPreauthorizedRide = preauthorizedOrderId !== null;
   const amount = isPreauthorizedRide
     ? toAmount(authorization.amount)
     : toAmount((service as any).finalAmount);
   if (!Number.isFinite(amount) || amount <= 0) { res.status(409).json({ error: 'Valor final indisponível para pagamento' }); return; }
   const payerEmail = service.client.email;
   const card = parsed.data?.cardToken
     ? {
         cardToken: parsed.data.cardToken,
         paymentMethodId: parsed.data.paymentMethodId!,
         paymentMethodType: parsed.data.paymentMethodType!,
         installments: parsed.data.installments,
       }
     : undefined;
   if (service.paymentMethod === 'CARD' && !isPreauthorizedRide && !card) {
     res.status(400).json({ error: 'Token do cartão é obrigatório para pagamento com cartão' });
     return;
   }
   if (service.paymentMethod === 'PIX' && card) {
     res.status(400).json({ error: 'Dados de cartão não são aceitos para pagamento Pix' });
     return;
   }

   if (preauthorizedOrderId) {
     const order = await mercadoPagoRequest<MercadoPagoOrder>(
       config.mercadoPagoAccessToken,
       `/v1/orders/${encodeURIComponent(preauthorizedOrderId)}/capture`,
       {
         method: 'POST',
         headers: { 'X-Idempotency-Key': `ride:${service.id}:capture` },
       },
     );
     if (!order.id) { res.status(502).json({ error: 'Mercado Pago retornou uma Order de captura inválida' }); return; }
     const result = checkoutResultFromOrder(order);
     await prisma.$transaction(async (tx) => {
       const paymentTransaction = await (tx as any).paymentTransaction.findUnique({
         where: { externalId: String(order.id) },
       });
       const nextStatus = paymentTransaction?.status === 'PAID'
         ? 'PAID'
         : result.paymentStatus;
       await (tx as any).paymentTransaction.update({
         where: { externalId: String(order.id) },
         data: { status: nextStatus, providerPayload: mercadoPagoOrderForStorage(order) as Prisma.InputJsonValue },
       });
       await tx.serviceRequest.updateMany({
         where: { id: service.id, paymentStatus: { not: 'PAID' } },
         data: {
           paymentStatus: nextStatus,
           ...(nextStatus === 'PAID' ? { paidAt: new Date() } : {}),
         } as any,
       });
       if (nextStatus === 'PAID') {
         await postDeferredCardFareBalance(
           tx,
           service.id,
           service.clientId,
           toAmount((service as any).finalAmount) - amount,
         );
       } else if (nextStatus === 'FAILED') {
         await restoreCarriedRideBalances(tx, service);
       }
     }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
     if (result.paymentStatus === 'PAID') {
       liveHub.sendToService(service.id, 'service:payment', { serviceId: service.id, paymentStatus: 'PAID' });
       liveHub.sendToUser(service.clientId, 'service:payment', { serviceId: service.id, paymentStatus: 'PAID' });
     }
     res.json({
       serviceId: service.id,
       amount,
       ...result,
       paymentStatus: result.paymentStatus,
     });
     return;
   }
   if (!payerEmail) { res.status(409).json({ error: 'Informe um e-mail válido no perfil antes de pagar' }); return; }
   const idempotencyKey = req.header('Idempotency-Key')?.trim() || `ride:${service.id}:checkout`;
   if (idempotencyKey.length < 8 || idempotencyKey.length > 100) { res.status(400).json({ error: 'Idempotency-Key inválida' }); return; }
   const existing = await (prisma as any).paymentTransaction.findUnique({ where: { idempotencyKey } });
   if (existing && (
     existing.serviceRequestId !== service.id ||
     existing.method !== service.paymentMethod ||
     Math.abs(toAmount(existing.amount) - amount) > 0.01
   )) {
     res.status(409).json({ error: 'Idempotency-Key já utilizada em outro pagamento' });
     return;
   }
   if (existing?.externalId && existing.providerPayload) {
     const order = existing.providerPayload as unknown as MercadoPagoOrder;
     logger.info('Checkout de pagamento reutilizado', {
       requestId: req.header('x-request-id'),
       serviceId: service.id,
       orderId: order.id,
     });
     res.json({ serviceId: service.id, amount, ...checkoutResultFromOrder(order) });
     return;
   }
   logger.info('Checkout enviado ao Mercado Pago', {
     requestId,
     serviceId: service.id,
     amount,
     paymentMethod: service.paymentMethod,
     card: card ? {
       paymentMethodId: card.paymentMethodId,
       paymentMethodType: card.paymentMethodType,
       installments: card.installments ?? 1,
     } : undefined,
   });
   let order: MercadoPagoOrder;
   try {
     order = await mercadoPagoRequest<MercadoPagoOrder>(
       config.mercadoPagoAccessToken,
       '/v1/orders',
       {
         method: 'POST',
         headers: { 'X-Idempotency-Key': idempotencyKey },
         body: JSON.stringify(createOrderPayload({
           amount,
           serviceId: service.id,
           payerEmail,
           card: card ? { ...card, identificationNumber: parsed.data.identificationNumber } : undefined,
           ride: {
             title: service.title,
             category: service.category,
             originAddress: service.originAddress,
             destinationAddress: service.destAddress ?? 'Destino não informado',
             passengerName: service.client.name,
             identificationNumber: parsed.data.identificationNumber,
           },
         })),
       },
     );
   } catch (error) {
     if (error instanceof MercadoPagoRequestError && error.statusCode === 402) {
       const insufficientFundsCodes = new Set([
         'cc_rejected_insufficient_amount',
         'cc_rejected_insufficient_funds',
         'insufficient_funds',
       ]);
       const insufficientFunds = [
         error.providerCode,
         ...(error.providerCauses ?? []).map((cause) => cause.code),
       ].some((code) => code && insufficientFundsCodes.has(code.toLowerCase()));
       logger.warn('Mercado Pago recusou pagamento da corrida', {
         requestId,
         serviceId: service.id,
         providerStatus: error.statusCode,
         providerCode: error.providerCode,
         providerMessage: error.providerMessage,
         providerCauses: error.providerCauses,
         providerRequestId: error.providerRequestId,
         providerResponseKeys: error.providerResponseKeys,
       });
       res.status(402).json({
         code: insufficientFunds ? 'CARD_INSUFFICIENT_FUNDS' : 'CARD_PAYMENT_NOT_PROCESSED',
         error: insufficientFunds
           ? 'O pagamento não foi aprovado porque o cartão não tem limite ou saldo disponível suficiente. Verifique com o banco ou use outro meio de pagamento.'
           : 'O Mercado Pago não concluiu o processamento. Confira no app do banco se houve cobrança antes de tentar novamente; se não houver lançamento, tente mais tarde ou use outro meio de pagamento.',
       });
       return;
     }
     logger.error('Falha ao criar checkout no Mercado Pago', {
       requestId,
       serviceId: service.id,
       error: error instanceof Error ? error.message : String(error),
       ...(error instanceof MercadoPagoRequestError ? {
         providerStatus: error.statusCode,
         providerCode: error.providerCode,
         providerMessage: error.providerMessage,
         providerCauses: error.providerCauses,
         providerRequestId: error.providerRequestId,
         providerResponseKeys: error.providerResponseKeys,
       } : {}),
     });
     throw error;
   }
   if (!order.id) { res.status(502).json({ error: 'Mercado Pago retornou uma order inválida' }); return; }
   const result = checkoutResultFromOrder(order);
   logger.info('Mercado Pago criou Order de pagamento', {
     requestId,
     serviceId: service.id,
     orderId: order.id,
     paymentId: result.paymentId,
     orderStatus: order.status,
     orderStatusDetail: order.status_detail,
     paymentStatus: order.transactions?.payments?.[0]?.status,
     paymentStatusDetail: order.transactions?.payments?.[0]?.status_detail,
     resultStatus: result.paymentStatus,
     amount,
   });
   const transaction = await (prisma as any).paymentTransaction.upsert({
     where: { idempotencyKey },
     update: { externalId: order.id, checkoutUrl: result.pix?.ticketUrl, amount, providerPayload: mercadoPagoOrderForStorage(order) as Prisma.InputJsonValue },
     create: { serviceRequestId: service.id, method: service.paymentMethod, amount, idempotencyKey, externalId: order.id, checkoutUrl: result.pix?.ticketUrl, providerPayload: mercadoPagoOrderForStorage(order) as Prisma.InputJsonValue },
   });
   await prisma.serviceRequest.update({ where: { id: service.id }, data: { paymentExternalId: order.id } as any });
   logger.info('Checkout Mercado Pago registrado no banco local', {
     requestId,
     serviceId: service.id,
     transactionId: transaction.id,
     orderId: order.id,
     paymentStatus: result.paymentStatus,
   });
   if (result.paymentStatus !== 'PENDING') {
     const paidAt = result.paymentStatus === 'PAID' ? new Date() : null;
     await prisma.$transaction([
       (prisma as any).paymentTransaction.update({ where: { id: transaction.id }, data: { status: result.paymentStatus } }),
       prisma.serviceRequest.update({
         where: { id: service.id },
         data: { paymentStatus: result.paymentStatus, paidAt } as any,
       }),
     ]);
   }
   if (result.paymentStatus === 'PAID') {
     liveHub.sendToService(service.id, 'service:payment', { serviceId: service.id, paymentStatus: 'PAID' });
     liveHub.sendToUser(service.clientId, 'service:payment', { serviceId: service.id, paymentStatus: 'PAID' });
   }
   res.json({ serviceId: service.id, amount, ...result, paymentStatus: transaction.status === 'PENDING' ? result.paymentStatus : transaction.status });
}));

router.post('/webhooks/mercadopago', asyncHandler(async (req, res) => {
  const dataId = String(req.body?.data?.id ?? req.query['data.id'] ?? '');
  if (!config.mercadoPagoWebhookSecret || !isValidMercadoPagoSignature(
    req.header('x-signature'), req.header('x-request-id'), dataId, config.mercadoPagoWebhookSecret,
  )) {
    logger.warn('Webhook Mercado Pago rejeitado por assinatura inválida', {
      orderId: dataId || undefined,
      requestId: req.header('x-request-id'),
    });
    res.status(401).json({ error: 'Assinatura inválida' });
    return;
  }
  const notificationType = req.body?.type ?? req.query.type;
  if (notificationType !== 'order' && notificationType !== 'chargebacks') {
    res.sendStatus(204);
    return;
  }
  if (!config.mercadoPagoAccessToken || !dataId) { res.sendStatus(204); return; }
  let order: MercadoPagoOrder;
  try {
    order = await mercadoPagoRequest<MercadoPagoOrder>(config.mercadoPagoAccessToken, `/v1/orders/${encodeURIComponent(dataId)}`);
  } catch (error) {
    logger.warn('Mercado Pago order não consultável', { dataId, error: error instanceof Error ? error.message : String(error) });
    if (error instanceof MercadoPagoRequestError && error.statusCode === 404) {
      // IDs inexistentes não serão resolvidos por uma nova entrega.
      res.sendStatus(200);
      return;
    }
    throw error;
  }
  if (String(order.id ?? '') !== dataId) {
    logger.error('Webhook Mercado Pago retornou uma Order diferente da consultada', {
      requestedOrderId: dataId,
      returnedOrderId: order.id,
    });
    res.sendStatus(200);
    return;
  }
  const serviceId = order.external_reference;
  if (!serviceId || !order.id) { res.sendStatus(204); return; }
  const service = await prisma.serviceRequest.findUnique({
    where: { id: serviceId },
    select: {
      clientId: true,
      finalAmount: true,
      paymentMethod: true,
      paymentStatus: true,
      carriedCardFareBalance: true,
      carriedCancellationFee: true,
    } as any,
  }) as any;
  if (!service || !['CARD', 'PIX'].includes(service.paymentMethod)) { res.sendStatus(204); return; }
  const orderId = String(order.id);
  const transaction = await (prisma as any).paymentTransaction.findUnique({
    where: { externalId: orderId },
  }) ?? (service.paymentMethod === 'CARD'
    ? await (prisma as any).paymentTransaction.findUnique({
        where: { idempotencyKey: `ride:${serviceId}:authorization` },
      })
    : null);
  if (transaction?.externalId && transaction.externalId !== orderId) {
    logger.warn('Webhook Mercado Pago ignorado para uma autorização substituída', {
      serviceId,
      orderId,
      transactionId: transaction.id,
    });
    res.sendStatus(200);
    return;
  }
  const expectedAmount = transaction ? toAmount(transaction.amount) : toAmount(service.finalAmount);
  const receivedAmount = toAmount(order.total_amount);
  if (Math.abs(receivedAmount - expectedAmount) > 0.01) {
    logger.error('Webhook Mercado Pago com valor divergente', {
      serviceId,
      orderId: order.id,
      expectedAmount,
      receivedAmount: order.total_amount,
    });
    await writeAuditLog({ action: 'PAYMENT_AMOUNT_MISMATCH', entityType: 'ServiceRequest', entityId: serviceId, metadata: { orderId: String(order.id), expectedAmount, receivedAmount: order.total_amount } });
    res.sendStatus(200);
    return;
  }

  const status = paymentStatusFromOrder(order);
  if (transaction && transaction.serviceRequestId !== serviceId) {
    logger.error('Webhook Mercado Pago referencia Order associada a outra corrida', {
      serviceId,
      orderId: order.id,
      transactionId: transaction.id,
    });
    res.sendStatus(200);
    return;
  }
  if (transaction?.method && transaction.method !== service.paymentMethod) {
    logger.warn('Webhook Mercado Pago ignorado após alteração da forma de pagamento', {
      serviceId,
      orderId: order.id,
      transactionMethod: transaction.method,
      currentMethod: service.paymentMethod,
    });
    res.sendStatus(200);
    return;
  }
  const nextStatus = transaction?.status === 'PAID' && status !== 'REFUNDED'
    ? 'PAID'
    : status;
  const idempotencyKey = transaction?.idempotencyKey ?? `mercadopago:${order.id}`;
  const servicePaymentStatus = service.paymentStatus === 'PAID' && nextStatus !== 'REFUNDED'
    ? 'PAID'
    : nextStatus;
  await prisma.$transaction(async (tx) => {
    await (tx as any).paymentTransaction.upsert({
      where: { idempotencyKey },
      update: {
        status: nextStatus,
        externalId: orderId,
        providerPayload: mercadoPagoOrderForStorage(order) as Prisma.InputJsonValue,
      },
      create: {
        serviceRequestId: serviceId,
        method: service.paymentMethod,
        amount: expectedAmount,
        idempotencyKey,
        externalId: orderId,
        status: nextStatus,
        providerPayload: mercadoPagoOrderForStorage(order) as Prisma.InputJsonValue,
      },
    });
    await tx.serviceRequest.update({
      where: { id: serviceId },
      data: {
        paymentStatus: servicePaymentStatus,
        paymentExternalId: String(order.id),
        ...(service.paymentStatus !== 'PAID' && nextStatus === 'PAID' ? { paidAt: new Date() } : {}),
      } as any,
    });
    if (transaction?.idempotencyKey === `ride:${serviceId}:authorization` && nextStatus === 'PAID') {
      await postDeferredCardFareBalance(
        tx,
        serviceId,
        service.clientId,
        toAmount(service.finalAmount) - expectedAmount,
      );
    } else if (nextStatus === 'FAILED') {
      await restoreCarriedRideBalances(tx, { id: serviceId, ...service });
    }
  }, { isolationLevel: Prisma.TransactionIsolationLevel.Serializable });
  logger.info('Webhook Mercado Pago reconciliado', {
    serviceId,
    orderId: order.id,
    paymentStatus: nextStatus,
    transactionCreated: !transaction,
  });
  if (nextStatus === 'PAID') {
    liveHub.sendToService(serviceId, 'service:payment', { serviceId, paymentStatus: 'PAID' });
  }
  await writeAuditLog({ action: `MERCADO_PAGO_${nextStatus}`, entityType: 'ServiceRequest', entityId: serviceId, metadata: { orderId: String(order.id), amount: expectedAmount } });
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
