ALTER TABLE "ServiceRequest"
  ADD COLUMN "baseFare" DECIMAL(10,2),
  ADD COLUMN "finalAmount" DECIMAL(10,2),
  ADD COLUMN "routeDistanceM" INTEGER,
  ADD COLUMN "routeDurationS" INTEGER,
  ADD COLUMN "expiresAt" TIMESTAMP(3),
  ADD COLUMN "paymentExternalId" TEXT;

CREATE TYPE "FareAdjustmentType" AS ENUM ('WAITING', 'TRAFFIC_DELAY', 'STOP', 'ROUTE_CHANGE');

ALTER TYPE "PaymentStatus" ADD VALUE IF NOT EXISTS 'FAILED';
ALTER TYPE "PaymentStatus" ADD VALUE IF NOT EXISTS 'REFUNDED';

CREATE TABLE "FareAdjustment" (
  "id" TEXT NOT NULL,
  "serviceRequestId" TEXT NOT NULL,
  "type" "FareAdjustmentType" NOT NULL,
  "amount" DECIMAL(10,2) NOT NULL,
  "reason" TEXT NOT NULL,
  "startedAt" TIMESTAMP(3),
  "endedAt" TIMESTAMP(3),
  "metadata" JSONB,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "FareAdjustment_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "ServiceRequest_status_expiresAt_idx" ON "ServiceRequest"("status", "expiresAt");
CREATE INDEX "FareAdjustment_serviceRequestId_createdAt_idx" ON "FareAdjustment"("serviceRequestId", "createdAt");

ALTER TABLE "FareAdjustment"
  ADD CONSTRAINT "FareAdjustment_serviceRequestId_fkey"
  FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id") ON DELETE CASCADE ON UPDATE CASCADE;
