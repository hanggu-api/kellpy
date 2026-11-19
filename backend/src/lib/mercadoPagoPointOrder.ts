export const POINT_MARKETPLACE_FEE_CENTS = 50;
export const POINT_STANDALONE_CHARGE_MAX_CENTS = 10_000_000;

export type PointTender = "PIX" | "DEBIT" | "CREDIT";

const pointPaymentTypes: Record<PointTender, string> = {
  PIX: "qr",
  DEBIT: "debit_card",
  CREDIT: "credit_card",
};

export function isValidStandalonePointChargeAmount(amountCents: number): boolean {
  return (
    Number.isSafeInteger(amountCents) &&
    amountCents > 0 &&
    amountCents <= POINT_STANDALONE_CHARGE_MAX_CENTS
  );
}

export function buildStandalonePointOrderPayload(input: {
  chargeId: string;
  amountCents: number;
  terminalId: string;
  description?: string;
}) {
  if (!isValidStandalonePointChargeAmount(input.amountCents)) {
    throw new RangeError("Point charge amount must be between R$ 0.01 and R$ 100,000.00");
  }
  const description = input.description?.trim() || "Cobrança avulsa Kelpy";
  return {
    type: "point",
    external_reference: input.chargeId,
    expiration_time: "PT5M",
    description: description.slice(0, 250),
    transactions: {
      payments: [{ amount: (input.amountCents / 100).toFixed(2) }],
    },
    config: {
      point: {
        terminal_id: input.terminalId,
        print_on_terminal: "no_ticket",
      },
    },
  };
}

export function isValidPointChargeAmount(amountCents: number): boolean {
  return (
    Number.isSafeInteger(amountCents) &&
    amountCents > POINT_MARKETPLACE_FEE_CENTS
  );
}

export function buildPointOrderPayload(input: {
  serviceId: string;
  category: string;
  amountCents: number;
  terminalId: string;
  pointTender?: PointTender;
}) {
  if (!isValidPointChargeAmount(input.amountCents)) {
    throw new RangeError("Point charge must exceed the fixed R$ 0.50 platform fee");
  }
  return {
    type: "point",
    external_reference: input.serviceId,
    expiration_time: "PT16M",
    description: `Corrida Kelpy ${input.category}`.slice(0, 250),
    transactions: {
      payments: [{ amount: (input.amountCents / 100).toFixed(2) }],
    },
    config: {
      point: {
        terminal_id: input.terminalId,
        print_on_terminal: "no_ticket",
      },
      ...(input.pointTender
        ? {
            payment_method: {
              default_type: pointPaymentTypes[input.pointTender],
            },
          }
        : {}),
    },
    marketplace_fee: POINT_MARKETPLACE_FEE_CENTS / 100,
  };
}

export function buildStorePointOrderPayload(input: {
  orderId: string;
  storeName: string;
  amountCents: number;
  terminalId: string;
}) {
  if (!isValidPointChargeAmount(input.amountCents)) {
    throw new RangeError("Point charge must exceed the fixed R$ 0.50 platform fee");
  }
  return {
    type: "point",
    external_reference: input.orderId,
    expiration_time: "PT16M",
    description: `Pedido ${input.storeName}`.slice(0, 250),
    transactions: {
      payments: [{ amount: (input.amountCents / 100).toFixed(2) }],
    },
    config: {
      point: {
        terminal_id: input.terminalId,
        print_on_terminal: "no_ticket",
      },
    },
    marketplace_fee: POINT_MARKETPLACE_FEE_CENTS / 100,
  };
}
