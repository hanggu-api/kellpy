CREATE TABLE IF NOT EXISTS "PagarmeCustomer" (
  "userId" TEXT NOT NULL PRIMARY KEY REFERENCES "User"("id") ON DELETE CASCADE,
  "externalCustomerId" TEXT NOT NULL UNIQUE,
  "externalCardId" TEXT UNIQUE,
  "cardBrand" TEXT,
  "cardLastFour" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS "PagarmeRecipient" (
  "providerId" TEXT NOT NULL PRIMARY KEY REFERENCES "Provider"("id") ON DELETE CASCADE,
  "externalRecipientId" TEXT NOT NULL UNIQUE,
  "status" TEXT NOT NULL,
  "termsAcceptedAt" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);
