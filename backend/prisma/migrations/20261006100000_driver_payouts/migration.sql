CREATE TYPE "DriverPayoutStatus" AS ENUM (
  'WAITING_FOR_BALANCE',
  'PENDING',
  'IN_TRANSIT',
  'PAID',
  'FAILED',
  'CANCELED'
);

CREATE TABLE "DriverPayout" (
  "id" TEXT NOT NULL,
  "paymentTransactionId" TEXT NOT NULL,
  "stripeAccountId" TEXT NOT NULL,
  "stripeTransferId" TEXT NOT NULL,
  "stripePayoutId" TEXT,
  "amountCents" INTEGER NOT NULL,
  "currency" TEXT NOT NULL DEFAULT 'brl',
  "status" "DriverPayoutStatus" NOT NULL DEFAULT 'WAITING_FOR_BALANCE',
  "lastError" TEXT,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,

  CONSTRAINT "DriverPayout_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "DriverPayout_paymentTransactionId_fkey"
    FOREIGN KEY ("paymentTransactionId") REFERENCES "PaymentTransaction"("id")
    ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE UNIQUE INDEX "DriverPayout_paymentTransactionId_key"
  ON "DriverPayout"("paymentTransactionId");
CREATE UNIQUE INDEX "DriverPayout_stripeTransferId_key"
  ON "DriverPayout"("stripeTransferId");
CREATE UNIQUE INDEX "DriverPayout_stripePayoutId_key"
  ON "DriverPayout"("stripePayoutId");
CREATE INDEX "DriverPayout_stripeAccountId_status_createdAt_idx"
  ON "DriverPayout"("stripeAccountId", "status", "createdAt");
