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
  external_reference?: string;
  total_amount?: string | number;
  transactions?: { payments?: MercadoPagoOrderPayment[] };
};

export type CardCheckoutData = {
  cardToken: string;
  paymentMethodId: string;
  paymentMethodType: 'credit_card' | 'debit_card';
  installments?: number;
};

export function formatMercadoPagoAmount(amount: number): string {
  return amount.toFixed(2);
}

export function createOrderPayload(input: {
  amount: number;
  serviceId: string;
  payerEmail: string;
  card?: CardCheckoutData;
}): Record<string, unknown> {
  const payment = input.card
    ? {
        amount: formatMercadoPagoAmount(input.amount),
        payment_method: {
          id: input.card.paymentMethodId,
          type: input.card.paymentMethodType,
          token: input.card.cardToken,
          installments: input.card.installments ?? 1,
        },
      }
    : {
        amount: formatMercadoPagoAmount(input.amount),
        payment_method: { id: 'pix', type: 'bank_transfer' },
        expiration_time: 'P1D',
      };

  return {
    type: 'online',
    processing_mode: 'automatic',
    total_amount: formatMercadoPagoAmount(input.amount),
    external_reference: input.serviceId,
    payer: { email: input.payerEmail },
    transactions: { payments: [payment] },
  };
}

export function checkoutResultFromOrder(order: MercadoPagoOrder) {
  const payment = order.transactions?.payments?.[0];
  return {
    orderId: order.id,
    paymentId: payment?.id ? String(payment.id) : undefined,
    paymentStatus: payment?.status ?? order.status ?? 'PENDING',
    pix: payment?.payment_method?.qr_code
      ? {
          qrCode: payment.payment_method.qr_code,
          qrCodeBase64: payment.payment_method.qr_code_base64,
          ticketUrl: payment.payment_method.ticket_url,
        }
      : undefined,
  };
}

export function paymentStatusFromOrder(order: MercadoPagoOrder): 'PAID' | 'FAILED' | 'REFUNDED' | 'PENDING' {
  const status = order.transactions?.payments?.[0]?.status ?? order.status;
  if (status === 'approved') return 'PAID';
  if (status === 'refunded' || status === 'charged_back') return 'REFUNDED';
  if (status === 'rejected' || status === 'cancelled') return 'FAILED';
  return 'PENDING';
}
