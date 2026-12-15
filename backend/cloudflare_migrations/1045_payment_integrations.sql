CREATE TABLE "PaymentIntegration" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "ownerType" TEXT NOT NULL CHECK ("ownerType" IN ('PROVIDER','STORE')),
  "providerId" TEXT REFERENCES "Provider"("id") ON DELETE CASCADE,
  "storeId" TEXT REFERENCES "Store"("id") ON DELETE CASCADE,
  "name" TEXT NOT NULL,
  "tokenHash" TEXT NOT NULL UNIQUE,
  "sources" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL,
  "lastUsedAt" TEXT,
  "revokedAt" TEXT,
  CHECK (
    ("ownerType"='PROVIDER' AND "providerId" IS NOT NULL AND "storeId" IS NULL)
    OR
    ("ownerType"='STORE' AND "storeId" IS NOT NULL AND "providerId" IS NULL)
  )
);

CREATE INDEX "PaymentIntegration_providerId_createdAt_idx"
  ON "PaymentIntegration"("providerId","createdAt");
CREATE INDEX "PaymentIntegration_storeId_createdAt_idx"
  ON "PaymentIntegration"("storeId","createdAt");

CREATE TABLE "IntegrationPointCharge" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "integrationId" TEXT NOT NULL
    REFERENCES "PaymentIntegration"("id") ON DELETE CASCADE,
  "source" TEXT NOT NULL
    CHECK ("source" IN ('STANDALONE','PARTNER_APP','DELIVERY','MERCHANT_POS','KIOSK')),
  "referenceId" TEXT NOT NULL,
  "payerId" TEXT,
  "destinationAccountId" TEXT NOT NULL,
  "terminalId" TEXT NOT NULL,
  "totalAmountCents" INTEGER NOT NULL
    CHECK ("totalAmountCents" BETWEEN 1 AND 10000000),
  "platformFeeCents" INTEGER NOT NULL CHECK ("platformFeeCents" IN (0,50)),
  "receiverAmountCents" INTEGER NOT NULL CHECK ("receiverAmountCents" > 0),
  "description" TEXT,
  "idempotencyKey" TEXT NOT NULL,
  "providerIdempotencyKey" TEXT NOT NULL UNIQUE,
  "providerOrderId" TEXT UNIQUE,
  "status" TEXT NOT NULL
    CHECK ("status" IN ('PENDING','PAID','FAILED','REFUNDED','DISPUTED')),
  "paidAt" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("integrationId","idempotencyKey")
);

CREATE INDEX "IntegrationPointCharge_integrationId_createdAt_idx"
  ON "IntegrationPointCharge"("integrationId","createdAt");
