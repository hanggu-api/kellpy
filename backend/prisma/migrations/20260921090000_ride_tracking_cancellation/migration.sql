ALTER TABLE "ServiceRequest"
  ADD COLUMN "driverAcceptedAt" TIMESTAMP(3),
  ADD COLUMN "driverStartLat" DOUBLE PRECISION,
  ADD COLUMN "driverStartLng" DOUBLE PRECISION,
  ADD COLUMN "driverMovedAt" TIMESTAMP(3),
  ADD COLUMN "passenger500mNotifiedAt" TIMESTAMP(3),
  ADD COLUMN "driverArrivalNotifiedAt" TIMESTAMP(3);

ALTER TABLE "User"
  ADD COLUMN "pendingCancellationFee" DECIMAL(10,2) NOT NULL DEFAULT 0;
