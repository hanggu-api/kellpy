CREATE TABLE IF NOT EXISTS "MercadoPagoOAuthState" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "integration" TEXT NOT NULL DEFAULT 'online',
  "state" TEXT NOT NULL UNIQUE,
  "codeVerifierEncrypted" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  "consumedAt" TEXT,
  "completedAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "MercadoPagoOAuthState_providerId_expiresAt_idx"
  ON "MercadoPagoOAuthState"("providerId", "expiresAt");

CREATE INDEX IF NOT EXISTS "MercadoPagoOAuthState_providerId_integration_expiresAt_idx"
  ON "MercadoPagoOAuthState"("providerId", "integration", "expiresAt");

CREATE INDEX IF NOT EXISTS "MercadoPagoOAuthState_expiresAt_idx"
  ON "MercadoPagoOAuthState"("expiresAt");

CREATE TABLE IF NOT EXISTS "PointCharge" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "amount" REAL NOT NULL,
  "description" TEXT,
  "status" TEXT NOT NULL DEFAULT 'PENDING',
  "idempotencyKey" TEXT NOT NULL UNIQUE,
  "externalId" TEXT UNIQUE,
  "providerPayload" TEXT,
  "paidAt" TEXT,
  "canceledAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS "PointCharge_providerId_createdAt_idx"
  ON "PointCharge"("providerId", "createdAt");

CREATE INDEX IF NOT EXISTS "PointCharge_providerId_status_createdAt_idx"
  ON "PointCharge"("providerId", "status", "createdAt");
