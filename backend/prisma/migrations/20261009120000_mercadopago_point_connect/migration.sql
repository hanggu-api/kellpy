CREATE TABLE IF NOT EXISTS "MercadoPagoConnection" (
  "id" TEXT NOT NULL,
  "providerId" TEXT NOT NULL,
  "mercadoPagoUserId" TEXT NOT NULL,
  "accessTokenEncrypted" TEXT NOT NULL,
  "refreshTokenEncrypted" TEXT NOT NULL,
  "publicKey" TEXT,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "terminalId" TEXT,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "MercadoPagoConnection_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "MercadoPagoConnection_providerId_key"
  ON "MercadoPagoConnection"("providerId");
CREATE INDEX IF NOT EXISTS "MercadoPagoConnection_expiresAt_idx"
  ON "MercadoPagoConnection"("expiresAt");
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'MercadoPagoConnection_providerId_fkey'
  ) THEN
    ALTER TABLE "MercadoPagoConnection"
      ADD CONSTRAINT "MercadoPagoConnection_providerId_fkey"
      FOREIGN KEY ("providerId") REFERENCES "Provider"("id")
      ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS "MercadoPagoOAuthState" (
  "id" TEXT NOT NULL,
  "providerId" TEXT NOT NULL,
  "state" TEXT,
  "stateHash" TEXT,
  "codeVerifierEncrypted" TEXT NOT NULL,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "consumedAt" TIMESTAMP(3),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "MercadoPagoOAuthState_pkey" PRIMARY KEY ("id")
);

ALTER TABLE "MercadoPagoOAuthState"
  ADD COLUMN IF NOT EXISTS "stateHash" TEXT,
  ADD COLUMN IF NOT EXISTS "consumedAt" TIMESTAMP(3),
  ALTER COLUMN "state" DROP NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS "MercadoPagoOAuthState_stateHash_key"
  ON "MercadoPagoOAuthState"("stateHash");
CREATE INDEX IF NOT EXISTS "MercadoPagoOAuthState_providerId_expiresAt_idx"
  ON "MercadoPagoOAuthState"("providerId", "expiresAt");
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'MercadoPagoOAuthState_providerId_fkey'
  ) THEN
    ALTER TABLE "MercadoPagoOAuthState"
      ADD CONSTRAINT "MercadoPagoOAuthState_providerId_fkey"
      FOREIGN KEY ("providerId") REFERENCES "Provider"("id")
      ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;
END $$;
