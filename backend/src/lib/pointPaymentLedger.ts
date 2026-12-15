import type { D1Database, D1PreparedStatement } from "@cloudflare/workers-types";
import type { PointPaymentSource, PointTender } from "./mercadoPagoPointOrder";
import { pointPlatformFeeCentsForSource } from "./paymentProcessor";

export type PointPaymentOwnerType = "PROVIDER" | "STORE";
export type PointPaymentStatus =
  | "PENDING"
  | "PAID"
  | "FAILED"
  | "REFUNDED"
  | "DISPUTED";

export type PointPaymentRecordInput = {
  id: string;
  ownerType: PointPaymentOwnerType;
  ownerId: string;
  source: PointPaymentSource;
  referenceId: string;
  payerId: string | null;
  destinationAccountId: string;
  terminalId: string;
  totalAmountCents: number;
  currency: "BRL";
  platformFeeCents: number;
  receiverAmountCents: number;
  pointTender: PointTender;
  description: string | null;
  idempotencyScope: string;
  idempotencyKey: string;
  providerIdempotencyKey: string;
  status: PointPaymentStatus;
  providerOrderId?: string | null;
  paidAt?: string | null;
  createdAt: string;
  updatedAt: string;
};

type PointPaymentRecord = Omit<
  PointPaymentRecordInput,
  "providerOrderId" | "paidAt"
> & {
  providerOrderId: string | null;
  paidAt: string | null;
};

const pointPaymentSources = new Set<PointPaymentSource>([
  "RIDE",
  "STANDALONE",
  "PARTNER_APP",
  "DELIVERY",
  "MERCHANT_POS",
  "KIOSK",
]);
const pointPaymentStatuses = new Set<PointPaymentStatus>([
  "PENDING",
  "PAID",
  "FAILED",
  "REFUNDED",
  "DISPUTED",
]);

export function isPointPaymentStatus(
  value: string,
): value is PointPaymentStatus {
  return pointPaymentStatuses.has(value as PointPaymentStatus);
}

export function normalizePointPaymentStatus(
  value: string,
): PointPaymentStatus {
  if (value === "AUTHORIZED") return "PENDING";
  if (!isPointPaymentStatus(value)) {
    throw new Error("POINT_PAYMENT_STATUS_INVALID");
  }
  return value;
}

export function isValidPointPaymentRecord(
  input: PointPaymentRecordInput,
): boolean {
  const expectedFee = pointPlatformFeeCentsForSource(input.source);
  return (
    input.id.length > 0 &&
    input.ownerId.length > 0 &&
    pointPaymentSources.has(input.source) &&
    input.referenceId.length > 0 &&
    (!input.payerId || input.payerId.length <= 200) &&
    input.destinationAccountId.length > 0 &&
    input.terminalId.length > 0 &&
    Number.isSafeInteger(input.totalAmountCents) &&
    input.totalAmountCents > expectedFee &&
    input.currency === "BRL" &&
    input.platformFeeCents === expectedFee &&
    input.receiverAmountCents === input.totalAmountCents - expectedFee &&
    ["PIX", "DEBIT", "CREDIT"].includes(input.pointTender) &&
    (!input.description || input.description.length <= 250) &&
    input.idempotencyScope.length > 0 &&
    input.idempotencyKey.length > 0 &&
    input.providerIdempotencyKey.length > 0 &&
    pointPaymentStatuses.has(input.status) &&
    Number.isFinite(Date.parse(input.createdAt)) &&
    Number.isFinite(Date.parse(input.updatedAt))
  );
}

function insertStatement(
  db: D1Database,
  input: PointPaymentRecordInput,
): D1PreparedStatement {
  if (!isValidPointPaymentRecord(input)) {
    throw new Error("POINT_PAYMENT_RECORD_INVALID");
  }
  return db
    .prepare(
      `INSERT INTO "PointPayment"
        ("id","ownerType","ownerId","source","referenceId","payerId",
         "destinationAccountId","terminalId","totalAmountCents","currency",
         "platformFeeCents","receiverAmountCents","pointTender","description",
         "idempotencyScope","idempotencyKey","providerIdempotencyKey",
         "providerOrderId","status","paidAt","createdAt","updatedAt")
       VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?, ?,?,?)
       ON CONFLICT("id") DO UPDATE SET
         "ownerType"=excluded."ownerType",
         "ownerId"=excluded."ownerId",
         "source"=excluded."source",
         "referenceId"=excluded."referenceId",
         "payerId"=excluded."payerId",
         "destinationAccountId"=excluded."destinationAccountId",
         "terminalId"=excluded."terminalId",
         "totalAmountCents"=excluded."totalAmountCents",
         "currency"=excluded."currency",
         "platformFeeCents"=excluded."platformFeeCents",
         "receiverAmountCents"=excluded."receiverAmountCents",
         "pointTender"=excluded."pointTender",
         "description"=excluded."description",
         "idempotencyScope"=excluded."idempotencyScope",
         "idempotencyKey"=excluded."idempotencyKey",
         "providerIdempotencyKey"=excluded."providerIdempotencyKey",
         "providerOrderId"=excluded."providerOrderId",
         "status"=excluded."status",
         "paidAt"=excluded."paidAt",
         "updatedAt"=excluded."updatedAt"
       WHERE "PointPayment"."status"='FAILED'
         AND excluded."status"='PENDING'`,
    )
    .bind(
      input.id,
      input.ownerType,
      input.ownerId,
      input.source,
      input.referenceId,
      input.payerId,
      input.destinationAccountId,
      input.terminalId,
      input.totalAmountCents,
      input.currency,
      input.platformFeeCents,
      input.receiverAmountCents,
      input.pointTender,
      input.description,
      input.idempotencyScope,
      input.idempotencyKey,
      input.providerIdempotencyKey,
      input.providerOrderId ?? null,
      input.status,
      input.paidAt ?? null,
      input.createdAt,
      input.updatedAt,
    );
}

function sameRequest(
  stored: PointPaymentRecord,
  input: PointPaymentRecordInput,
): boolean {
  return (
    stored.ownerType === input.ownerType &&
    stored.ownerId === input.ownerId &&
    stored.source === input.source &&
    stored.referenceId === input.referenceId &&
    stored.payerId === input.payerId &&
    stored.destinationAccountId === input.destinationAccountId &&
    stored.terminalId === input.terminalId &&
    stored.totalAmountCents === input.totalAmountCents &&
    stored.currency === input.currency &&
    stored.platformFeeCents === input.platformFeeCents &&
    stored.receiverAmountCents === input.receiverAmountCents &&
    stored.pointTender === input.pointTender &&
    stored.description === input.description &&
    stored.idempotencyScope === input.idempotencyScope &&
    stored.idempotencyKey === input.idempotencyKey &&
    stored.providerIdempotencyKey === input.providerIdempotencyKey
  );
}

export async function persistPointPayment(
  db: D1Database,
  input: PointPaymentRecordInput,
): Promise<PointPaymentRecord> {
  if (input.status === "PENDING") {
    const active = await db
      .prepare(
        `SELECT "id" FROM "PointPayment"
         WHERE "destinationAccountId"=? AND "terminalId"=?
           AND "status"='PENDING' AND "id"<>? LIMIT 1`,
      )
      .bind(input.destinationAccountId, input.terminalId, input.id)
      .first<{ id: string }>();
    if (active) throw new Error("POINT_PAYMENT_TERMINAL_BUSY");
  }
  try {
    await insertStatement(db, input).run();
  } catch (error) {
    if (
      input.status === "PENDING" &&
      error instanceof Error &&
      error.message.includes("PointPayment.destinationAccountId") &&
      error.message.includes("PointPayment.terminalId")
    ) {
      throw new Error("POINT_PAYMENT_TERMINAL_BUSY");
    }
    throw error;
  }
  const stored = await db
    .prepare(
      `SELECT "id","ownerType","ownerId","source","referenceId","payerId",
              "destinationAccountId","terminalId","totalAmountCents","currency",
              "platformFeeCents","receiverAmountCents","pointTender","description",
              "idempotencyScope","idempotencyKey","providerIdempotencyKey",
              "providerOrderId","status","paidAt","createdAt","updatedAt"
       FROM "PointPayment" WHERE "id"=? LIMIT 1`,
    )
    .bind(input.id)
    .first<PointPaymentRecord>();
  if (!stored || !sameRequest(stored, input)) {
    throw new Error("POINT_PAYMENT_IDEMPOTENCY_CONFLICT");
  }
  return stored;
}

export function pointPaymentOrderStatement(
  db: D1Database,
  input: {
    id: string;
    providerOrderId: string;
    status: PointPaymentStatus;
    paidAt: string | null;
    updatedAt: string;
  },
): D1PreparedStatement {
  if (!pointPaymentStatuses.has(input.status)) {
    throw new Error("POINT_PAYMENT_STATUS_INVALID");
  }
  return db
    .prepare(
      `UPDATE "PointPayment"
       SET "providerOrderId"=COALESCE("providerOrderId",?),
           "status"=?,
           "paidAt"=COALESCE(?,"paidAt"),
           "updatedAt"=?
       WHERE "id"=? AND ("providerOrderId" IS NULL OR "providerOrderId"=?)`,
    )
    .bind(
      input.providerOrderId,
      input.status,
      input.paidAt,
      input.updatedAt,
      input.id,
      input.providerOrderId,
    );
}

export function pointPaymentStatusStatement(
  db: D1Database,
  input: {
    id: string;
    status: PointPaymentStatus;
    paidAt: string | null;
    updatedAt: string;
  },
): D1PreparedStatement {
  if (!pointPaymentStatuses.has(input.status)) {
    throw new Error("POINT_PAYMENT_STATUS_INVALID");
  }
  return db
    .prepare(
      `UPDATE "PointPayment"
       SET "status"=?,"paidAt"=COALESCE(?,"paidAt"),"updatedAt"=?
       WHERE "id"=?`,
    )
    .bind(input.status, input.paidAt, input.updatedAt, input.id);
}
