ALTER TABLE "User"
  ADD COLUMN "pendingCardFareBalance" REAL NOT NULL DEFAULT 0;

ALTER TABLE "ServiceRequest"
  ADD COLUMN "carriedCardFareBalance" REAL NOT NULL DEFAULT 0;
ALTER TABLE "ServiceRequest"
  ADD COLUMN "carriedCancellationFee" REAL NOT NULL DEFAULT 0;
ALTER TABLE "ServiceRequest"
  ADD COLUMN "carriedFareBalanceReleasedAt" TEXT;
ALTER TABLE "ServiceRequest"
  ADD COLUMN "deferredCardFareBalance" REAL NOT NULL DEFAULT 0;
ALTER TABLE "ServiceRequest"
  ADD COLUMN "deferredCardFareBalancePostedAt" TEXT;
