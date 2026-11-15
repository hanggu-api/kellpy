ALTER TABLE "Provider" ADD COLUMN "vehicleBrand" TEXT;
ALTER TABLE "Provider" ADD COLUMN "vehicleYear" TEXT;
ALTER TABLE "Provider" ADD COLUMN "mercadoPagoAccountId" TEXT;
ALTER TABLE "Provider" ADD COLUMN "mercadoPagoCredentialsEncrypted" TEXT;
ALTER TABLE "Provider" ADD COLUMN "mercadoPagoConnectedAt" TEXT;
ALTER TABLE "Provider" ADD COLUMN "mercadoPagoPointDeviceId" TEXT;
ALTER TABLE "Provider" ADD COLUMN "mercadoPagoPointAccountId" TEXT;
ALTER TABLE "Provider" ADD COLUMN "mercadoPagoPointCredentialsEncrypted" TEXT;
ALTER TABLE "Provider" ADD COLUMN "mercadoPagoPointConnectedAt" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeAccountId" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectProfileEncrypted" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectTermsAcceptedAt" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectLastErrorCode" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectLastErrorType" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectLastErrorParam" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectLastErrorStatus" INTEGER;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectLastErrorRequestId" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectLastErrorMessage" TEXT;
ALTER TABLE "Provider" ADD COLUMN "stripeConnectLastErrorAt" TEXT;
ALTER TABLE "Provider" ADD COLUMN "demoFaceVerifiedAt" TEXT;

CREATE UNIQUE INDEX "Provider_mercadoPagoAccountId_key"
  ON "Provider"("mercadoPagoAccountId") WHERE "mercadoPagoAccountId" IS NOT NULL;
CREATE UNIQUE INDEX "Provider_mercadoPagoPointAccountId_key"
  ON "Provider"("mercadoPagoPointAccountId") WHERE "mercadoPagoPointAccountId" IS NOT NULL;
CREATE UNIQUE INDEX "Provider_stripeAccountId_key"
  ON "Provider"("stripeAccountId") WHERE "stripeAccountId" IS NOT NULL;
