CREATE TABLE "PointPayment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "ownerType" TEXT NOT NULL CHECK ("ownerType" IN ('PROVIDER','STORE')),
  "ownerId" TEXT NOT NULL,
  "source" TEXT NOT NULL
    CHECK ("source" IN ('RIDE','STANDALONE','PARTNER_APP','DELIVERY','MERCHANT_POS','KIOSK')),
  "referenceId" TEXT NOT NULL,
  "payerId" TEXT,
  "destinationAccountId" TEXT NOT NULL,
  "terminalId" TEXT NOT NULL,
  "totalAmountCents" INTEGER NOT NULL
    CHECK ("totalAmountCents" BETWEEN 1 AND 9007199254740991),
  "currency" TEXT NOT NULL DEFAULT 'BRL' CHECK ("currency"='BRL'),
  "platformFeeCents" INTEGER NOT NULL CHECK (
    ("source"='DELIVERY' AND "platformFeeCents"=50)
    OR ("source"<>'DELIVERY' AND "platformFeeCents"=0)
  ),
  "receiverAmountCents" INTEGER NOT NULL
    CHECK ("receiverAmountCents"="totalAmountCents"-"platformFeeCents"),
  "pointTender" TEXT NOT NULL DEFAULT 'PIX'
    CHECK ("pointTender" IN ('PIX','DEBIT','CREDIT')),
  "description" TEXT,
  "idempotencyScope" TEXT NOT NULL,
  "idempotencyKey" TEXT NOT NULL,
  "providerIdempotencyKey" TEXT NOT NULL UNIQUE,
  "providerOrderId" TEXT UNIQUE,
  "status" TEXT NOT NULL CHECK (
    "status" IN ('PENDING','PAID','FAILED','REFUNDED','DISPUTED')
  ),
  "paidAt" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("idempotencyScope","idempotencyKey")
);

CREATE INDEX "PointPayment_ownerType_ownerId_createdAt_idx"
  ON "PointPayment"("ownerType","ownerId","createdAt" DESC);
CREATE INDEX "PointPayment_ownerType_ownerId_status_idx"
  ON "PointPayment"("ownerType","ownerId","status");
CREATE INDEX "PointPayment_source_referenceId_idx"
  ON "PointPayment"("source","referenceId");
CREATE UNIQUE INDEX "PointPayment_one_pending_per_terminal_idx"
  ON "PointPayment"("destinationAccountId","terminalId")
  WHERE "status"='PENDING';

ALTER TABLE "PointCharge"
  ADD COLUMN "pointTender" TEXT NOT NULL DEFAULT 'PIX'
    CHECK ("pointTender" IN ('PIX','DEBIT','CREDIT'));

ALTER TABLE "StoreStandalonePointCharge"
  ADD COLUMN "pointTender" TEXT NOT NULL DEFAULT 'PIX'
    CHECK ("pointTender" IN ('PIX','DEBIT','CREDIT'));

ALTER TABLE "IntegrationPointCharge"
  ADD COLUMN "pointTender" TEXT NOT NULL DEFAULT 'PIX'
    CHECK ("pointTender" IN ('PIX','DEBIT','CREDIT'));
