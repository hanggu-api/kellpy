import {
  mercadoPagoOrderForStorage,
  paymentStatusFromOrder,
  type MercadoPagoOrder,
} from './mercadoPagoOrders';
import { isValidRidePointAmount } from './mercadoPagoPointOrder';

export type RideCompletionPointTransaction = {
  id: string;
  status: string;
  amount: number;
  externalId: string | null;
  providerPayload: string | null;
};

export type RidePointCompletionSettlement = {
  kind: 'CASH' | 'MERCADOPAGO_POINT';
  paidAt: string;
  amount: number;
  pointTransactionId: string | null;
  pointTransactionStatus: 'FAILED' | 'PAID' | null;
  pointExternalId: string | null;
  pointProviderPayload: string | null;
};

export type RidePointCompletionResult =
  | { settlement: RidePointCompletionSettlement }
  | { code: string; error: string; status: number };

function storedOrder(order: MercadoPagoOrder, cancellationConfirmed: boolean): string {
  return JSON.stringify({
    provider: 'mercadopago_point',
    order: mercadoPagoOrderForStorage(order),
    completionSettlement: {
      cancellationConfirmed,
      orderStatus: String(order.status ?? '').toLowerCase(),
    },
  });
}

function cashSettlement(
  amount: number,
  transaction: RideCompletionPointTransaction | null,
  paidAt: string,
  order?: MercadoPagoOrder,
): RidePointCompletionResult {
  return {
    settlement: {
      kind: 'CASH',
      paidAt,
      amount,
      pointTransactionId: transaction?.id ?? null,
      pointTransactionStatus: transaction ? 'FAILED' : null,
      pointExternalId: transaction?.externalId ?? null,
      pointProviderPayload: order
        ? storedOrder(order, true)
        : JSON.stringify({
            provider: 'mercadopago_point',
            ...(transaction?.externalId ? { orderId: transaction.externalId } : {}),
            completionSettlement: {
              cancellationConfirmed: true,
              orderStatus: transaction?.externalId ? 'already_terminal' : 'not_created',
            },
          }),
    },
  };
}

function paidPointSettlement(
  amount: number,
  transaction: RideCompletionPointTransaction,
  order: MercadoPagoOrder,
  paidAt: string,
): RidePointCompletionResult {
  return {
    settlement: {
      kind: 'MERCADOPAGO_POINT',
      paidAt,
      amount,
      pointTransactionId: transaction.id,
      pointTransactionStatus: 'PAID',
      pointExternalId: order.id ?? transaction.externalId,
      pointProviderPayload: JSON.stringify({
        provider: 'mercadopago_point',
        order: mercadoPagoOrderForStorage(order),
      }),
    },
  };
}

function completionError(code: string, error: string, status = 409): RidePointCompletionResult {
  return { code, error, status };
}

function isTerminalOrderStatus(status: string): boolean {
  return ['canceled', 'cancelled', 'expired', 'failed', 'refunded'].includes(status);
}

export async function resolveRidePointCompletion(
  input: {
    serviceId: string;
    finalAmount: number | null;
    transaction: RideCompletionPointTransaction | null;
    accessToken?: string;
  },
): Promise<RidePointCompletionResult> {
  const amount = Number(input.finalAmount);
  const amountCents = Math.round(amount * 100);
  if (!Number.isFinite(amount) || !isValidRidePointAmount(amountCents)) {
    return completionError(
      'POINT_COMPLETION_AMOUNT_INVALID',
      'O valor final da corrida não está disponível para concluir o pagamento.',
    );
  }

  const paidAt = new Date().toISOString();
  const transaction = input.transaction;
  if (
    transaction &&
    (
      !isValidRidePointAmount(Math.round(Number(transaction.amount) * 100)) ||
      Math.round(Number(transaction.amount) * 100) !== amountCents
    )
  ) {
    return completionError(
      'POINT_ORDER_INTEGRITY_FAILED',
      'Não foi possível validar o valor da cobrança Point.',
    );
  }
  if (!transaction) return cashSettlement(amount, null, paidAt);
  if (transaction.status === 'PAID') {
    return {
      settlement: {
        kind: 'MERCADOPAGO_POINT',
        paidAt,
        amount,
        pointTransactionId: transaction.id,
        pointTransactionStatus: 'PAID',
        pointExternalId: transaction.externalId,
        pointProviderPayload: transaction.providerPayload,
      },
    };
  }
  if (!transaction.externalId) {
    if (['FAILED', 'REFUNDED'].includes(transaction.status)) {
      return cashSettlement(amount, transaction, paidAt);
    }
    return completionError(
      'POINT_ORDER_RESULT_UNCERTAIN',
      'A cobrança Point ainda pode estar em processamento. Atualize o status antes de concluir a corrida.',
    );
  }
  if (!input.accessToken) {
    return completionError(
      'POINT_ORDER_STATUS_UNAVAILABLE',
      'Não foi possível confirmar a cobrança Point desta corrida.',
      502,
    );
  }
  const url = `https://api.mercadopago.com/v1/orders/${encodeURIComponent(transaction.externalId)}`;
  const loadOrder = async (): Promise<{ response: Response; order: MercadoPagoOrder | null }> => {
    const response = await fetch(url, {
      headers: { Authorization: `Bearer ${input.accessToken}` },
      signal: AbortSignal.timeout(15_000),
    });
    if (!response.ok) return { response, order: null };
    try {
      return { response, order: (await response.json()) as MercadoPagoOrder };
    } catch {
      return { response, order: null };
    }
  };
  const validOrder = (order: MercadoPagoOrder | null): order is MercadoPagoOrder => {
    const orderAmount = Number(order?.transactions?.payments?.[0]?.amount);
    return Boolean(
      order &&
      order.id === transaction.externalId &&
      order.external_reference === input.serviceId &&
      (!order.currency_id || order.currency_id === 'BRL') &&
      Number.isFinite(orderAmount) &&
      Math.round(orderAmount * 100) === amountCents,
    );
  };
  const statusError = (integrityFailed: boolean) =>
    completionError(
      integrityFailed ? 'POINT_ORDER_INTEGRITY_FAILED' : 'POINT_ORDER_STATUS_UNAVAILABLE',
      integrityFailed
        ? 'Não foi possível validar a cobrança Point. O pagamento direto não foi registrado.'
        : 'Não foi possível confirmar o estado da cobrança Point. Tente novamente.',
      502,
    );

  let current: { response: Response; order: MercadoPagoOrder | null };
  try {
    current = await loadOrder();
  } catch {
    return statusError(false);
  }
  if (!current.response.ok || !validOrder(current.order)) {
    return statusError(current.response.ok);
  }
  if (paymentStatusFromOrder(current.order) === 'PAID') {
    return paidPointSettlement(amount, transaction, current.order, paidAt);
  }
  if (isTerminalOrderStatus(String(current.order.status ?? '').toLowerCase())) {
    return cashSettlement(amount, transaction, paidAt, current.order);
  }

  const digest = new Uint8Array(
    await crypto.subtle.digest(
      'SHA-256',
      new TextEncoder().encode(`point-cancel:ride-completion:${transaction.externalId}`),
    ),
  );
  const idempotencyKey = Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join('');
  try {
    await fetch(`${url}/cancel`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${input.accessToken}`,
        'X-Idempotency-Key': idempotencyKey,
      },
      signal: AbortSignal.timeout(15_000),
    });
  } catch {
    // The following read determines whether cancellation succeeded despite a transport failure.
  }

  let verified: { response: Response; order: MercadoPagoOrder | null };
  try {
    verified = await loadOrder();
  } catch {
    return completionError(
      'POINT_ORDER_CANCELLATION_UNCONFIRMED',
      'O cancelamento da cobrança Point não pôde ser confirmado. Tente novamente.',
      502,
    );
  }
  if (!verified.response.ok || !validOrder(verified.order)) {
    return completionError(
      verified.response.ok ? 'POINT_ORDER_INTEGRITY_FAILED' : 'POINT_ORDER_CANCELLATION_UNCONFIRMED',
      'Não foi possível validar o cancelamento da cobrança Point. O pagamento direto não foi registrado.',
      502,
    );
  }
  if (paymentStatusFromOrder(verified.order) === 'PAID') {
    return paidPointSettlement(amount, transaction, verified.order, paidAt);
  }
  if (!isTerminalOrderStatus(String(verified.order.status ?? '').toLowerCase())) {
    return completionError(
      'POINT_ORDER_CANCELLATION_UNCONFIRMED',
      'O Mercado Pago ainda não confirmou o cancelamento. O pagamento direto não foi registrado.',
    );
  }
  return cashSettlement(amount, transaction, paidAt, verified.order);
}
