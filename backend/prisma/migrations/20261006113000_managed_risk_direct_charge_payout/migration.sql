ALTER TABLE "DriverPayout"
  ALTER COLUMN "stripeTransferId" DROP NOT NULL,
  ADD COLUMN "stripePaymentIntentId" TEXT;

CREATE UNIQUE INDEX "DriverPayout_stripePaymentIntentId_key"
  ON "DriverPayout"("stripePaymentIntentId");
