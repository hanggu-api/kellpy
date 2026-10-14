CREATE TABLE "MercadoPagoPixPrepayment" (
  "id" TEXT NOT NULL,
  "clientId" TEXT NOT NULL,
  "serviceRequestId" TEXT,
  "providerId" TEXT,
  "requestHash" TEXT NOT NULL,
  "amount" DECIMAL(10,2) NOT NULL,
  "currency" TEXT NOT NULL DEFAULT 'brl',
  "idempotencyKey" TEXT NOT NULL,
  "externalPaymentId" TEXT,
  "status" TEXT NOT NULL DEFAULT 'PENDING',
  "qrCode" TEXT,
  "qrCodeBase64" TEXT,
  "ticketUrl" TEXT,
  "providerPayload" JSONB,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "nextAttemptAt" TIMESTAMP(3),
  "paidAt" TIMESTAMP(3),
  "refundedAt" TIMESTAMP(3),
  "refundExternalId" TEXT,
  "settlementReference" TEXT,
  "settledAt" TIMESTAMP(3),
  "settlementActorId" TEXT,
  "attempts" INTEGER NOT NULL DEFAULT 0,
  "lastError" TEXT,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,

  CONSTRAINT "MercadoPagoPixPrepayment_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "MercadoPagoPixPrepayment_clientId_fkey"
    FOREIGN KEY ("clientId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "MercadoPagoPixPrepayment_serviceRequestId_fkey"
    FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id") ON DELETE SET NULL ON UPDATE CASCADE,
  CONSTRAINT "MercadoPagoPixPrepayment_providerId_fkey"
    FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE SET NULL ON UPDATE CASCADE
);

CREATE UNIQUE INDEX "MercadoPagoPixPrepayment_serviceRequestId_key"
  ON "MercadoPagoPixPrepayment"("serviceRequestId");
CREATE UNIQUE INDEX "MercadoPagoPixPrepayment_idempotencyKey_key"
  ON "MercadoPagoPixPrepayment"("idempotencyKey");
CREATE UNIQUE INDEX "MercadoPagoPixPrepayment_externalPaymentId_key"
  ON "MercadoPagoPixPrepayment"("externalPaymentId");
CREATE INDEX "MercadoPagoPixPrepayment_status_expiresAt_idx"
  ON "MercadoPagoPixPrepayment"("status", "expiresAt");
CREATE INDEX "MercadoPagoPixPrepayment_providerId_status_createdAt_idx"
  ON "MercadoPagoPixPrepayment"("providerId", "status", "createdAt");
CREATE INDEX "MercadoPagoPixPrepayment_clientId_createdAt_idx"
  ON "MercadoPagoPixPrepayment"("clientId", "createdAt");
