CREATE VIEW "WalletEntryProjectionPartA" AS
SELECT
  'ride:' || sr."id" AS "id",
  'PROVIDER' AS "ownerType",
  sr."providerId" AS "ownerId",
  'driver' AS "context",
  'RIDE_EARNING' AS "kind",
  CASE sr."paymentStatus"
    WHEN 'PAID' THEN 'AVAILABLE'
    WHEN 'PENDING' THEN 'PENDING'
    WHEN 'REFUNDED' THEN 'REVERSED'
    WHEN 'DISPUTED' THEN 'BLOCKED'
    WHEN 'FAILED' THEN 'FAILED'
    ELSE 'BLOCKED'
  END AS "status",
  CAST(ROUND(COALESCE(sr."finalAmount", so."price", sr."suggestedPrice", 0) * 100) AS INTEGER) AS "amountCents",
  CAST(
    ROUND(COALESCE(sr."finalAmount", so."price", sr."suggestedPrice", 0) * 100) -
    ROUND(COALESCE(sr."finalAmount", so."price", sr."suggestedPrice", 0) * 0.975 * 100)
    AS INTEGER
  ) AS "feeCents",
  CAST(ROUND(COALESCE(sr."finalAmount", so."price", sr."suggestedPrice", 0) * 0.975 * 100) AS INTEGER) AS "netCents",
  'BRL' AS "currency",
  COALESCE(sr."paidAt", sr."updatedAt", sr."createdAt") AS "occurredAt",
  'ride' AS "referenceType",
  sr."id" AS "referenceId",
  'Corrida' AS "description"
FROM "ServiceRequest" sr
JOIN "ServiceOffer" so
  ON so."id"=sr."acceptedOfferId"
 AND so."providerId"=sr."providerId"
 AND so."status"='ACCEPTED'
WHERE sr."providerId" IS NOT NULL
  AND sr."status"='COMPLETED'

UNION ALL

SELECT
  'provider-point:' || pc."id",
  'PROVIDER',
  pc."providerId",
  'driver',
  'POINT_CHARGE',
  CASE pc."status"
    WHEN 'PAID' THEN 'AVAILABLE'
    WHEN 'PENDING' THEN 'PENDING'
    WHEN 'REFUNDED' THEN 'REVERSED'
    WHEN 'DISPUTED' THEN 'BLOCKED'
    WHEN 'FAILED' THEN 'FAILED'
    ELSE 'BLOCKED'
  END,
  CAST(ROUND(pc."amount" * 100) AS INTEGER),
  0,
  CAST(ROUND(pc."amount" * 100) AS INTEGER),
  'BRL',
  COALESCE(pc."paidAt", pc."updatedAt", pc."createdAt"),
  'point_charge',
  pc."id",
  COALESCE(pc."description", 'Cobrança Point')
FROM "PointCharge" pc

UNION ALL

SELECT
  'store-payment:' || p."id",
  'STORE',
  p."storeId",
  'merchant',
  'STORE_SALE',
  CASE p."status"
    WHEN 'PAID' THEN 'AVAILABLE'
    WHEN 'PENDING' THEN 'PENDING'
    WHEN 'REFUNDED' THEN 'REVERSED'
    WHEN 'DISPUTED' THEN 'BLOCKED'
    WHEN 'FAILED' THEN 'FAILED'
    ELSE 'BLOCKED'
  END,
  p."amountCents",
  p."applicationFeeCents",
  p."amountCents" - p."applicationFeeCents",
  'BRL',
  COALESCE(p."paidAt", p."updatedAt", p."createdAt"),
  'store_order',
  p."orderId",
  'Venda'
FROM "StoreOrderPayment" p
;

CREATE VIEW "WalletEntryProjectionPartB" AS

SELECT
  'store-point-payment:' || p."orderId",
  'STORE',
  p."storeId",
  'merchant',
  'STORE_SALE',
  CASE p."status"
    WHEN 'PAID' THEN 'AVAILABLE'
    WHEN 'PENDING' THEN 'PENDING'
    WHEN 'REFUNDED' THEN 'REVERSED'
    WHEN 'DISPUTED' THEN 'BLOCKED'
    WHEN 'FAILED' THEN 'FAILED'
    ELSE 'BLOCKED'
  END,
  p."amountCents",
  p."applicationFeeCents",
  p."amountCents" - p."applicationFeeCents",
  'BRL',
  COALESCE(p."paidAt", p."updatedAt", p."createdAt"),
  'store_order',
  p."orderId",
  'Venda Point'
FROM "StoreOrderPointPayment" p

UNION ALL

SELECT
  'store-standalone-point:' || p."id",
  'STORE',
  p."storeId",
  'merchant',
  'STORE_SALE',
  CASE p."status"
    WHEN 'PAID' THEN 'AVAILABLE'
    WHEN 'PENDING' THEN 'PENDING'
    WHEN 'REFUNDED' THEN 'REVERSED'
    WHEN 'DISPUTED' THEN 'BLOCKED'
    WHEN 'FAILED' THEN 'FAILED'
    ELSE 'BLOCKED'
  END,
  p."amountCents",
  0,
  p."amountCents",
  'BRL',
  COALESCE(p."paidAt", p."updatedAt", p."createdAt"),
  'point_charge',
  p."id",
  COALESCE(p."description", 'Cobrança Point')
FROM "StoreStandalonePointCharge" p

UNION ALL

SELECT
  'integration-point:' || c."id",
  i."ownerType",
  CASE i."ownerType"
    WHEN 'PROVIDER' THEN i."providerId"
    ELSE i."storeId"
  END,
  CASE i."ownerType"
    WHEN 'PROVIDER' THEN 'driver'
    ELSE 'merchant'
  END,
  CASE i."ownerType"
    WHEN 'PROVIDER' THEN 'POINT_CHARGE'
    ELSE 'STORE_SALE'
  END,
  CASE c."status"
    WHEN 'PAID' THEN 'AVAILABLE'
    WHEN 'PENDING' THEN 'PENDING'
    WHEN 'REFUNDED' THEN 'REVERSED'
    WHEN 'DISPUTED' THEN 'BLOCKED'
    WHEN 'FAILED' THEN 'FAILED'
    ELSE 'BLOCKED'
  END,
  c."totalAmountCents",
  c."platformFeeCents",
  c."receiverAmountCents",
  'BRL',
  COALESCE(c."paidAt", c."updatedAt", c."createdAt"),
  'point_charge',
  c."referenceId",
  COALESCE(c."description", 'Cobrança Point')
FROM "IntegrationPointCharge" c
JOIN "PaymentIntegration" i ON i."id"=c."integrationId";

CREATE VIEW "WalletEntryProjection" AS
SELECT * FROM "WalletEntryProjectionPartA"
UNION ALL
SELECT * FROM "WalletEntryProjectionPartB";

CREATE TABLE "WalletPayoutSnapshot" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "stripePayoutId" TEXT NOT NULL,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" >= 0),
  "currency" TEXT NOT NULL,
  "status" TEXT NOT NULL CHECK (
    "status" IN ('PENDING','IN_TRANSIT','PAID_OUT','FAILED','CANCELED')
  ),
  "arrivalDate" TEXT,
  "failureCode" TEXT,
  "createdAt" TEXT NOT NULL,
  "syncedAt" TEXT NOT NULL,
  UNIQUE ("providerId","stripePayoutId")
);

CREATE INDEX "WalletPayoutSnapshot_providerId_createdAt_idx"
  ON "WalletPayoutSnapshot"("providerId","createdAt" DESC);
