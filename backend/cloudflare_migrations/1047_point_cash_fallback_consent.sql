ALTER TABLE "ServiceRequest"
ADD COLUMN "pointCashFallbackStatus" TEXT;

ALTER TABLE "ServiceRequest"
ADD COLUMN "pointCashFallbackRequestedAt" DATETIME;

ALTER TABLE "ServiceRequest"
ADD COLUMN "pointCashFallbackRespondedAt" DATETIME;
