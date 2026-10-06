ALTER TABLE "User"
ADD COLUMN "stripeOffSessionConsentAt" TIMESTAMP(3),
ADD COLUMN "stripeOffSessionConsentVersion" TEXT;
