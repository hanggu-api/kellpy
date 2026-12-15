import {
  buildPointPaymentOrderPayload,
  POINT_MARKETPLACE_FEE_CENTS,
  type PointPaymentSource,
  type PointTender,
} from "./mercadoPagoPointOrder";
import {
  mercadoPagoPointRejectionDetails,
  type MercadoPagoPointRejectionDetails,
} from "./mercadoPagoPointDiagnostic";

export type PaymentAllocation = {
  receiverAccountId: string;
  amountCents: number;
};

export type PaymentIntent = {
  source: PointPaymentSource;
  referenceId: string;
  payerId?: string;
  destinationAccountId: string;
  totalAmountCents: number;
  currency: "BRL";
  pointTender: PointTender;
  allocations: PaymentAllocation[];
};

type CreatePointPaymentOrderInput = {
  accessToken: string;
  idempotencyKey: string;
  intent: PaymentIntent;
  terminalId: string;
  description: string;
  expiresIn: "PT5M" | "PT16M";
  fetcher?: (url: string, init?: RequestInit) => Promise<Response>;
};

type ValidatedPointOrder = {
  id: string;
  external_reference: string;
  status?: string;
  status_detail?: string;
  total_amount?: string | number;
  transactions: {
    payments: Array<{
      id?: string | number;
      amount: string | number;
      status?: string;
      status_detail?: string;
    }>;
  };
};

export type CreatePointPaymentOrderResult =
  | { kind: "created"; order: ValidatedPointOrder }
  | {
      kind: "rejected";
      httpStatus: number;
      requestId: string | null;
      diagnostic: MercadoPagoPointRejectionDetails;
    }
  | { kind: "uncertain"; httpStatus?: number }
  | { kind: "unsupported_split" }
  | { kind: "invalid_request" }
  | { kind: "invalid_response" };

const pointPaymentSources = new Set([
  "RIDE",
  "STANDALONE",
  "PARTNER_APP",
  "DELIVERY",
  "MERCHANT_POS",
  "KIOSK",
]);

export function pointPlatformFeeCentsForSource(
  source: PointPaymentSource,
): number {
  return source === "DELIVERY" ? POINT_MARKETPLACE_FEE_CENTS : 0;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function optionalText(value: unknown): string | undefined {
  return typeof value === "string" ? value : undefined;
}

function optionalAmount(value: unknown): string | number | undefined {
  return typeof value === "string" || typeof value === "number"
    ? value
    : undefined;
}

function parsePointOrder(value: unknown): ValidatedPointOrder | null {
  if (!isRecord(value) || typeof value.id !== "string") return null;
  if (typeof value.external_reference !== "string") return null;
  if (!isRecord(value.transactions) || !Array.isArray(value.transactions.payments)) {
    return null;
  }
  const payment = value.transactions.payments[0];
  if (!isRecord(payment)) return null;
  const amount = optionalAmount(payment.amount);
  if (amount === undefined) return null;

  return {
    id: value.id,
    external_reference: value.external_reference,
    status: optionalText(value.status),
    status_detail: optionalText(value.status_detail),
    total_amount: optionalAmount(value.total_amount),
    transactions: {
      payments: [
        {
          id:
            typeof payment.id === "string" || typeof payment.id === "number"
              ? payment.id
              : undefined,
          amount,
          status: optionalText(payment.status),
          status_detail: optionalText(payment.status_detail),
        },
      ],
    },
  };
}

function validRequest(input: CreatePointPaymentOrderInput): boolean {
  const { accessToken, idempotencyKey, intent } = input;
  const feeCents = pointPlatformFeeCentsForSource(intent.source);
  const allocationTotal = intent.allocations.reduce(
    (total, allocation) => total + allocation.amountCents,
    0,
  );
  const receiverAccountIds = intent.allocations.map(
    (allocation) => allocation.receiverAccountId,
  );
  return (
    accessToken.trim().length > 0 &&
    idempotencyKey.length >= 8 &&
    idempotencyKey.length <= 100 &&
    pointPaymentSources.has(intent.source) &&
    intent.referenceId.trim().length > 0 &&
    intent.referenceId.length <= 200 &&
    intent.destinationAccountId.trim().length > 0 &&
    intent.totalAmountCents > 0 &&
    Number.isSafeInteger(intent.totalAmountCents) &&
    intent.currency === "BRL" &&
    ["PIX", "DEBIT", "CREDIT"].includes(intent.pointTender) &&
    Number.isSafeInteger(feeCents) &&
    feeCents >= 0 &&
    feeCents < intent.totalAmountCents &&
    intent.allocations.length > 0 &&
    intent.allocations.every(
      (allocation) =>
        allocation.receiverAccountId.trim().length > 0 &&
        Number.isSafeInteger(allocation.amountCents) &&
        allocation.amountCents > 0,
    ) &&
    new Set(receiverAccountIds).size === receiverAccountIds.length &&
    (intent.allocations.length > 1 ||
      intent.allocations[0]?.receiverAccountId === intent.destinationAccountId) &&
    allocationTotal === intent.totalAmountCents - feeCents &&
    (!intent.payerId || intent.payerId.trim().length > 0) &&
    input.terminalId.trim().length > 0 &&
    input.terminalId.length <= 200 &&
    ["PT5M", "PT16M"].includes(input.expiresIn) &&
    typeof input.description === "string"
  );
}

function safeRequestId(response: Response): string | null {
  const requestId = response.headers.get("x-request-id");
  return requestId && /^[A-Za-z0-9._:-]{1,128}$/.test(requestId)
    ? requestId
    : null;
}

export async function createPointPaymentOrder(
  input: CreatePointPaymentOrderInput,
): Promise<CreatePointPaymentOrderResult> {
  if (!validRequest(input)) return { kind: "invalid_request" };
  if (input.intent.allocations.length > 1) {
    return { kind: "unsupported_split" };
  }

  const fetcher = input.fetcher ?? ((url, init) => fetch(url, init));
  let response: Response;
  try {
    response = await fetcher("https://api.mercadopago.com/v1/orders", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${input.accessToken}`,
        "Content-Type": "application/json",
        "X-Idempotency-Key": input.idempotencyKey,
      },
      body: JSON.stringify(
        buildPointPaymentOrderPayload({
          source: input.intent.source,
          referenceId: input.intent.referenceId,
          amountCents: input.intent.totalAmountCents,
          terminalId: input.terminalId,
          description: input.description,
          expiresIn: input.expiresIn,
          marketplaceFeeCents: pointPlatformFeeCentsForSource(input.intent.source),
          pointTender: input.intent.pointTender,
        }),
      ),
      signal: AbortSignal.timeout(20_000),
    });
  } catch {
    return { kind: "uncertain" };
  }

  if (!response.ok) {
    if (response.status < 400 || response.status >= 500) {
      return { kind: "uncertain", httpStatus: response.status };
    }
    let providerPayload: unknown = null;
    try {
      providerPayload = await response.clone().json();
    } catch {
      providerPayload = null;
    }
    return {
      kind: "rejected",
      httpStatus: response.status,
      requestId: safeRequestId(response),
      diagnostic: mercadoPagoPointRejectionDetails(providerPayload),
    };
  }

  let order: ValidatedPointOrder | null;
  try {
    order = parsePointOrder(await response.json());
  } catch {
    order = null;
  }
  const orderAmount = Number(order?.transactions?.payments?.[0]?.amount);
  if (
    !order?.id ||
    order.external_reference !== input.intent.referenceId ||
    !Number.isFinite(orderAmount) ||
    Math.round(orderAmount * 100) !== input.intent.totalAmountCents
  ) {
    return { kind: "invalid_response" };
  }
  return { kind: "created", order };
}
