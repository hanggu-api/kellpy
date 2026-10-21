ALTER TABLE "MercadoPagoOAuthState"
ADD COLUMN "integration" TEXT NOT NULL DEFAULT 'online';

ALTER TABLE "Provider"
ADD COLUMN "mercadoPagoPointAccountId" TEXT,
ADD COLUMN "mercadoPagoPointCredentialsEncrypted" TEXT,
ADD COLUMN "mercadoPagoPointConnectedAt" TIMESTAMP(3);

UPDATE "Provider"
SET
  "mercadoPagoPointAccountId" = "mercadoPagoAccountId",
  "mercadoPagoPointCredentialsEncrypted" = "mercadoPagoCredentialsEncrypted",
  "mercadoPagoPointConnectedAt" = "mercadoPagoConnectedAt"
WHERE "mercadoPagoAccountId" IS NOT NULL
   OR "mercadoPagoCredentialsEncrypted" IS NOT NULL
   OR "mercadoPagoConnectedAt" IS NOT NULL;

CREATE UNIQUE INDEX "Provider_mercadoPagoPointAccountId_key"
ON "Provider"("mercadoPagoPointAccountId");

CREATE INDEX "MercadoPagoOAuthState_providerId_integration_expiresAt_idx"
ON "MercadoPagoOAuthState"("providerId", "integration", "expiresAt");
