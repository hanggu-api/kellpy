ALTER TABLE "ServiceRequest"
ADD COLUMN "pointCashFallbackStatus" TEXT;

ALTER TABLE "ServiceRequest"
ADD COLUMN "pointCashFallbackRequestedAt" TIMESTAMP;

ALTER TABLE "ServiceRequest"
ADD COLUMN "pointCashFallbackRespondedAt" TIMESTAMP;
