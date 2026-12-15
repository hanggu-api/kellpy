export type MercadoPagoOrderPayment = {
  id?: string | number;
  status?: string;
  status_detail?: string;
  amount?: string | number;
  payment_method?: {
    ticket_url?: string;
    qr_code?: string;
    qr_code_base64?: string;
  };
};

export type MercadoPagoOrder = {
  id?: string;
  status?: string;
  status_detail?: string;
  external_reference?: string;
  total_amount?: string | number;
  currency_id?: string;
  payer?: Record<string, unknown>;
  transactions?: { payments?: MercadoPagoOrderPayment[] };
};

export type CardCheckoutData = {
  cardToken: string;
  paymentMethodId: string;
  paymentMethodType: 'credit_card' | 'debit_card';
  installments?: number;
  identificationNumber?: string;
};

export type RideOrderDetails = {
  title: string;
  category: string;
  originAddress: string;
  destinationAddress: string;
  passengerName: string;
  identificationNumber?: string;
};

export function formatMercadoPagoAmount(amount: number): string {
  return amount.toFixed(2);
}

export function mercadoPagoOrderForStorage(order: MercadoPagoOrder): MercadoPagoOrder {
  if (!order.payer || !('identification' in order.payer)) return order;
  const payer = { ...order.payer };
  delete payer.identification;
  return { ...order, payer };
}

export function createOrderPayload(input: {
  amount: number;
  serviceId: string;
  payerEmail: string;
  card?: CardCheckoutData;
  captureMode?: 'automatic' | 'manual';
  ride: RideOrderDetails;
}): Record<string, unknown> {
  const amount = formatMercadoPagoAmount(input.amount);
  const route = `${input.ride.originAddress} → ${input.ride.destinationAddress}`;
  const [firstName, ...lastNameParts] = input.ride.passengerName.trim().split(/\s+/);
  const item = {
    title: `Corrida ${input.ride.category}: ${route}`.slice(0, 255),
    description: `${input.ride.title} | Origem: ${input.ride.originAddress} | Destino: ${input.ride.destinationAddress}`.slice(0, 255),
    external_code: input.serviceId,
    quantity: 1,
    unit_price: amount,
  };
  const payment = input.card
    ? {
        amount,
        payment_method: {
          id: input.card.paymentMethodId,
          type: input.card.paymentMethodType,
          token: input.card.cardToken,
          installments: input.card.installments ?? 1,
        },
      }
    : {
        amount,
        payment_method: { id: 'pix', type: 'bank_transfer' },
        expiration_time: 'P1D',
      };

  return {
    type: 'online',
    processing_mode: 'automatic',
    ...(input.card && input.captureMode ? { capture_mode: input.captureMode } : {}),
    total_amount: amount,
    description: item.title,
    external_reference: input.serviceId,
    items: [item],
    payer: {
      email: input.payerEmail,
      ...(firstName ? { first_name: firstName } : {}),
      ...(lastNameParts.length ? { last_name: lastNameParts.join(' ') } : {}),
      ...(input.ride.identificationNumber
        ? { identification: { type: 'CPF', number: input.ride.identificationNumber } }
        : {}),
    },
    transactions: { payments: [payment] },
  };
}

export function checkoutResultFromOrder(order: MercadoPagoOrder) {
  const payment = order.transactions?.payments?.[0];
  return {
    orderId: order.id,
    paymentId: payment?.id ? String(payment.id) : undefined,
    paymentStatus: paymentStatusFromOrder(order),
    pix: payment?.payment_method?.qr_code
      ? {
          qrCode: payment.payment_method.qr_code,
          qrCodeBase64: payment.payment_method.qr_code_base64,
          ticketUrl: payment.payment_method.ticket_url,
        }
      : undefined,
  };
}

export function paymentStatusFromOrder(
  order: MercadoPagoOrder,
): 'AUTHORIZED' | 'PAID' | 'FAILED' | 'REFUNDED' | 'PENDING' {
  const payment = order.transactions?.payments?.[0];
  const status = payment?.status ?? order.status;
  const detail = payment?.status_detail ?? order.status_detail;
  if (status === 'action_required' && detail === 'waiting_capture') return 'AUTHORIZED';
  if (status === 'approved' || (status === 'processed' && detail === 'accredited')) return 'PAID';
  if (status === 'refunded') return 'REFUNDED';
  if (status === 'charged_back') {
    if (payment?.status !== 'charged_back') return 'PENDING';
    if (detail === 'settled') return 'REFUNDED';
    if (detail === 'reimbursed') return 'PAID';
    return 'PENDING';
  }
  if (['rejected', 'failed', 'cancelled', 'canceled', 'expired'].includes(status ?? '')) return 'FAILED';
  return 'PENDING';
}
