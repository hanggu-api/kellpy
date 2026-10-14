CREATE TABLE "PagBankPlatformApplication" (
  "id" TEXT NOT NULL DEFAULT 'platform',
  "clientId" TEXT NOT NULL,
  "clientSecretEncrypted" TEXT NOT NULL,
  "accountId" TEXT NOT NULL,
  "redirectUri" TEXT NOT NULL,
  "publicKey" TEXT,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,

  CONSTRAINT "PagBankPlatformApplication_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "PagBankPlatformApplication_clientId_key"
  ON "PagBankPlatformApplication"("clientId");
