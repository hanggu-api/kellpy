ALTER TABLE "ServiceRequest"
  ADD COLUMN "arrivedAt" TIMESTAMP(3),
  ADD COLUMN "waitingStartedAt" TIMESTAMP(3),
  ADD COLUMN "waitingFreeUntil" TIMESTAMP(3),
  ADD COLUMN "waitingChargedAt" TIMESTAMP(3),
  ADD COLUMN "waitingSeconds" INTEGER,
  ADD COLUMN "waitingFee" DECIMAL(10,2),
  ADD COLUMN "lastProviderLocationAt" TIMESTAMP(3);