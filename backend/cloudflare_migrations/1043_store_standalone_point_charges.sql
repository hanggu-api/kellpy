CREATE TABLE "StoreStandalonePointCharge" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "providerOrderId" TEXT UNIQUE,
  "idempotencyKey" TEXT NOT NULL,
  "amountCents" INTEGER NOT NULL
    CHECK ("amountCents" BETWEEN 1 AND 10000000),
  "description" TEXT,
  "status" TEXT NOT NULL
    CHECK ("status" IN ('PENDING','PAID','FAILED','REFUNDED','DISPUTED')),
  "paidAt" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("storeId","idempotencyKey")
);

CREATE UNIQUE INDEX "StoreStandalonePointCharge_one_pending_per_store_idx"
  ON "StoreStandalonePointCharge"("storeId")
  WHERE "status"='PENDING';
