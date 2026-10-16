ALTER TABLE "Provider"
  ADD COLUMN "stripeConnectLastErrorCode" TEXT,
  ADD COLUMN "stripeConnectLastErrorType" TEXT,
  ADD COLUMN "stripeConnectLastErrorParam" TEXT,
  ADD COLUMN "stripeConnectLastErrorStatus" INTEGER,
  ADD COLUMN "stripeConnectLastErrorRequestId" TEXT,
  ADD COLUMN "stripeConnectLastErrorMessage" TEXT,
  ADD COLUMN "stripeConnectLastErrorAt" TIMESTAMP(3);
