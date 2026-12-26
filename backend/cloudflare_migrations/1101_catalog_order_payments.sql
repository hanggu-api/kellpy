CREATE TABLE IF NOT EXISTS "CatalogOrderPayment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "orderId" TEXT NOT NULL REFERENCES "CatalogOrder"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE RESTRICT,
  "provider" TEXT NOT NULL,
  "method" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'PENDING',
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" >= 0),
  "externalId" TEXT,
  "providerPayload" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE UNIQUE INDEX IF NOT EXISTS "CatalogOrderPayment_external_idx"
  ON "CatalogOrderPayment"("provider", "externalId") WHERE "externalId" IS NOT NULL;
CREATE INDEX IF NOT EXISTS "CatalogOrderPayment_order_status_idx"
  ON "CatalogOrderPayment"("orderId", "status");
