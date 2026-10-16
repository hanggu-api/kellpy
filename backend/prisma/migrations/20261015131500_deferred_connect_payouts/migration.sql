ALTER TYPE "DriverPayoutStatus" ADD VALUE 'WAITING_FOR_CONNECT';

ALTER TABLE "DriverPayout"
  ALTER COLUMN "stripeAccountId" DROP NOT NULL,
  ADD COLUMN "stripeChargeId" TEXT;

CREATE UNIQUE INDEX "DriverPayout_stripeChargeId_key"
  ON "DriverPayout"("stripeChargeId");
