ALTER TABLE "ServiceRequest" ADD COLUMN "idempotencyKey" TEXT;

CREATE UNIQUE INDEX "ServiceRequest_clientId_idempotencyKey_key"
ON "ServiceRequest"("clientId", "idempotencyKey");
