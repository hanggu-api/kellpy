CREATE TABLE "DriverPayout" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "paymentTransactionId" TEXT NOT NULL UNIQUE,
  "stripeAccountId" TEXT NOT NULL,
  "stripePaymentIntentId" TEXT NOT NULL UNIQUE,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  "currency" TEXT NOT NULL,
  "stripePayoutId" TEXT UNIQUE,
  "status" TEXT NOT NULL DEFAULT 'WAITING_FOR_BALANCE'
    CHECK ("status" IN ('WAITING_FOR_BALANCE', 'PENDING', 'IN_TRANSIT', 'PAID', 'FAILED', 'CANCELED')),
  "lastError" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  CONSTRAINT "DriverPayout_paymentTransactionId_fkey"
    FOREIGN KEY ("paymentTransactionId") REFERENCES "PaymentTransaction"("id") ON DELETE CASCADE
);

CREATE INDEX "DriverPayout_stripeAccountId_status_createdAt_idx"
ON "DriverPayout"("stripeAccountId", "status", "createdAt");
