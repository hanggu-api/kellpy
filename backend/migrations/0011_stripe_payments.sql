ALTER TABLE "User" ADD COLUMN "stripeCustomerId" TEXT;
ALTER TABLE "User" ADD COLUMN "stripeDefaultPaymentMethodId" TEXT;
ALTER TABLE "User" ADD COLUMN "stripeOffSessionConsentAt" TEXT;
ALTER TABLE "User" ADD COLUMN "stripeOffSessionConsentVersion" TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS "User_stripeCustomerId_key"
ON "User"("stripeCustomerId");

ALTER TABLE "Provider" ADD COLUMN "stripeAccountId" TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS "Provider_stripeAccountId_key"
ON "Provider"("stripeAccountId");
