CREATE TABLE "PointCharge" (
  "id" TEXT NOT NULL,
  "providerId" TEXT NOT NULL,
  "amount" DECIMAL(10,2) NOT NULL,
  "description" TEXT,
  "status" "PaymentStatus" NOT NULL DEFAULT 'PENDING',
  "idempotencyKey" TEXT NOT NULL,
  "externalId" TEXT,
  "providerPayload" JSONB,
  "paidAt" TIMESTAMP(3),
  "canceledAt" TIMESTAMP(3),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "PointCharge_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "PointCharge_idempotencyKey_key"
ON "PointCharge"("idempotencyKey");
CREATE UNIQUE INDEX "PointCharge_externalId_key"
ON "PointCharge"("externalId");
CREATE INDEX "PointCharge_providerId_createdAt_idx"
ON "PointCharge"("providerId", "createdAt");
CREATE INDEX "PointCharge_providerId_status_createdAt_idx"
ON "PointCharge"("providerId", "status", "createdAt");
CREATE UNIQUE INDEX "PointCharge_one_pending_per_provider_key"
ON "PointCharge"("providerId")
WHERE "status" = 'PENDING';

ALTER TABLE "PointCharge"
ADD CONSTRAINT "PointCharge_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
