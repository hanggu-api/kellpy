CREATE TABLE "PaymentTransaction" (
  "id" TEXT NOT NULL,
  "serviceRequestId" TEXT NOT NULL,
  "method" TEXT NOT NULL,
  "status" "PaymentStatus" NOT NULL DEFAULT 'PENDING',
  "amount" DECIMAL(10,2) NOT NULL,
  "idempotencyKey" TEXT NOT NULL,
  "externalId" TEXT,
  "checkoutUrl" TEXT,
  "providerPayload" JSONB,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "PaymentTransaction_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "PaymentTransaction_idempotencyKey_key" ON "PaymentTransaction"("idempotencyKey");
CREATE UNIQUE INDEX "PaymentTransaction_externalId_key" ON "PaymentTransaction"("externalId");
CREATE INDEX "PaymentTransaction_serviceRequestId_status_idx" ON "PaymentTransaction"("serviceRequestId", "status");

ALTER TABLE "PaymentTransaction"
  ADD CONSTRAINT "PaymentTransaction_serviceRequestId_fkey"
  FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id") ON DELETE CASCADE ON UPDATE CASCADE;