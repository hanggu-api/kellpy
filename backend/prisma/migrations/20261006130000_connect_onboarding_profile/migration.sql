ALTER TABLE "Provider"
  ADD COLUMN "stripeConnectProfileEncrypted" TEXT,
  ADD COLUMN "stripeConnectTermsAcceptedAt" TIMESTAMP(3);
