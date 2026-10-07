ALTER TABLE "MercadoPagoSandboxAttempt"
ADD COLUMN "serviceRequestId" TEXT;

CREATE INDEX "MercadoPagoSandboxAttempt_serviceRequestId_createdAt_idx"
ON "MercadoPagoSandboxAttempt"("serviceRequestId", "createdAt");

ALTER TABLE "MercadoPagoSandboxAttempt"
ADD CONSTRAINT "MercadoPagoSandboxAttempt_serviceRequestId_fkey"
FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
