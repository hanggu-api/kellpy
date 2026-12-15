export const POINT_MARKETPLACE_FEE_CENTS = 50;
export const POINT_STANDALONE_CHARGE_MAX_CENTS = 10_000_000;

export type PointTender = "PIX" | "DEBIT" | "CREDIT";
export type PointPaymentSource =
  | "RIDE"
  | "STANDALONE"
  | "PARTNER_APP"
  | "DELIVERY"
  | "MERCHANT_POS"
  | "KIOSK";

export type PointPaymentOrderInput = {
  source: PointPaymentSource;
  referenceId: string;
  amountCents: number;
  terminalId: string;
  description: string;
  expiresIn: "PT5M" | "PT16M";
  marketplaceFeeCents?: number;
  pointTender?: PointTender;
};

const pointPaymentTypes: Record<PointTender, string> = {
  PIX: "qr",
  DEBIT: "debit_card",
  CREDIT: "credit_card",
};

export function isPointTender(value: unknown): value is PointTender {
  return value === "PIX" || value === "DEBIT" || value === "CREDIT";
}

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
  return buildPointPaymentOrderPayload({
    source: "STANDALONE",
    referenceId: input.chargeId,
    amountCents: input.amountCents,
    terminalId: input.terminalId,
    description: input.description?.trim() || "Cobrança avulsa Kelpy",
    expiresIn: "PT5M",
  });
}

export function isValidPointChargeAmount(amountCents: number): boolean {
  return (
    Number.isSafeInteger(amountCents) &&
    amountCents > POINT_MARKETPLACE_FEE_CENTS
  );
}

export function isValidRidePointAmount(amountCents: number): boolean {
  return Number.isSafeInteger(amountCents) && amountCents > 0;
}

export function buildPointPaymentOrderPayload(
  input: PointPaymentOrderInput,
) {
  const feeCents = input.marketplaceFeeCents ?? 0;
  if (
    !Number.isSafeInteger(input.amountCents) ||
    input.amountCents <= 0 ||
    !Number.isSafeInteger(feeCents) ||
    feeCents < 0 ||
    feeCents >= input.amountCents ||
    !input.referenceId.trim() ||
    !input.terminalId.trim()
  ) {
    throw new RangeError("Invalid Point payment order");
  }
  return {
    type: "point",
    external_reference: input.referenceId,
    expiration_time: input.expiresIn,
    description: input.description.trim().slice(0, 250),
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
    ...(feeCents > 0 ? { marketplace_fee: feeCents / 100 } : {}),
  };
}

export function buildPointOrderPayload(input: {
  serviceId: string;
  category: string;
  amountCents: number;
  terminalId: string;
  pointTender?: PointTender;
}) {
  if (!isValidRidePointAmount(input.amountCents)) {
    throw new RangeError("Ride Point amount must be a positive number of cents");
  }
  return buildPointPaymentOrderPayload({
    source: "RIDE",
    referenceId: input.serviceId,
    amountCents: input.amountCents,
    terminalId: input.terminalId,
    description: `Corrida Kelpy ${input.category}`,
    expiresIn: "PT16M",
    pointTender: input.pointTender,
  });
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
  return buildPointPaymentOrderPayload({
    source: "DELIVERY",
    referenceId: input.orderId,
    amountCents: input.amountCents,
    terminalId: input.terminalId,
    description: `Pedido ${input.storeName}`,
    expiresIn: "PT16M",
    marketplaceFeeCents: POINT_MARKETPLACE_FEE_CENTS,
  });
}
