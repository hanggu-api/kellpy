DROP TABLE IF EXISTS "MercadoPagoSandboxSavedCard";
DROP TABLE IF EXISTS "MercadoPagoSandboxPlatformCard";
DROP TABLE IF EXISTS "MercadoPagoSandboxAttempt";
DROP TABLE IF EXISTS "MercadoPagoSandboxCustomer";

ALTER TABLE "Provider"
  DROP COLUMN IF EXISTS "mercadoPagoAccountId",
  DROP COLUMN IF EXISTS "mercadoPagoConnectedAt",
  DROP COLUMN IF EXISTS "mercadoPagoCredentialsEncrypted";

ALTER TABLE "User"
  DROP COLUMN IF EXISTS "mercadoPagoSandboxCustomerId",
  DROP COLUMN IF EXISTS "mercadoPagoSandboxDefaultCardId";
