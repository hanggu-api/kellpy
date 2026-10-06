ALTER TABLE "Provider"
ADD COLUMN "stripeAccountId" TEXT;

CREATE UNIQUE INDEX "Provider_stripeAccountId_key"
ON "Provider"("stripeAccountId");
