ALTER TABLE "Provider"
ADD COLUMN "mercadoPagoAccountId" TEXT,
ADD COLUMN "mercadoPagoCredentialsEncrypted" TEXT,
ADD COLUMN "mercadoPagoConnectedAt" TIMESTAMP(3),
ADD COLUMN "mercadoPagoPointDeviceId" TEXT;

CREATE UNIQUE INDEX "Provider_mercadoPagoAccountId_key"
ON "Provider"("mercadoPagoAccountId");

CREATE TABLE "MercadoPagoOAuthState" (
    "id" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "state" TEXT NOT NULL,
    "codeVerifierEncrypted" TEXT NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "MercadoPagoOAuthState_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "MercadoPagoOAuthState_state_key"
ON "MercadoPagoOAuthState"("state");
CREATE INDEX "MercadoPagoOAuthState_providerId_expiresAt_idx"
ON "MercadoPagoOAuthState"("providerId", "expiresAt");
CREATE INDEX "MercadoPagoOAuthState_expiresAt_idx"
ON "MercadoPagoOAuthState"("expiresAt");

ALTER TABLE "MercadoPagoOAuthState"
ADD CONSTRAINT "MercadoPagoOAuthState_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
