ALTER TYPE "ServiceStatus" ADD VALUE 'PAYMENT_AUTHORIZING';
ALTER TYPE "PaymentStatus" ADD VALUE 'AUTHORIZED';

ALTER TABLE "User"
  ADD COLUMN "pendingCardFareBalance" DECIMAL(10,2) NOT NULL DEFAULT 0;

ALTER TABLE "ServiceRequest"
  ADD COLUMN "carriedCardFareBalance" DECIMAL(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN "carriedCancellationFee" DECIMAL(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN "carriedFareBalanceReleasedAt" TIMESTAMP(3),
  ADD COLUMN "deferredCardFareBalance" DECIMAL(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN "deferredCardFareBalancePostedAt" TIMESTAMP(3);
