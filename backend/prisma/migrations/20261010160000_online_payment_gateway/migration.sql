ALTER TABLE "ServiceRequest"
ADD COLUMN "paymentGateway" TEXT;

CREATE TABLE "PagBankConnection" (
  "id" TEXT NOT NULL,
  "providerId" TEXT NOT NULL,
  "accountId" TEXT NOT NULL,
  "accessTokenEncrypted" TEXT NOT NULL,
  "refreshTokenEncrypted" TEXT NOT NULL,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,

  CONSTRAINT "PagBankConnection_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "PagBankConnection_providerId_fkey"
    FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE UNIQUE INDEX "PagBankConnection_providerId_key"
  ON "PagBankConnection"("providerId");
CREATE INDEX "PagBankConnection_expiresAt_idx"
  ON "PagBankConnection"("expiresAt");

CREATE TABLE "PagBankOAuthState" (
  "id" TEXT NOT NULL,
  "providerId" TEXT NOT NULL,
  "stateHash" TEXT NOT NULL,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "consumedAt" TIMESTAMP(3),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT "PagBankOAuthState_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "PagBankOAuthState_providerId_fkey"
    FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE UNIQUE INDEX "PagBankOAuthState_stateHash_key"
  ON "PagBankOAuthState"("stateHash");
CREATE INDEX "PagBankOAuthState_providerId_expiresAt_idx"
  ON "PagBankOAuthState"("providerId", "expiresAt");

CREATE TABLE "PagBankSavedCard" (
  "id" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "tokenEncrypted" TEXT NOT NULL,
  "brand" TEXT NOT NULL,
  "last4" TEXT NOT NULL,
  "expMonth" INTEGER,
  "expYear" INTEGER,
  "isDefault" BOOLEAN NOT NULL DEFAULT false,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,

  CONSTRAINT "PagBankSavedCard_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "PagBankSavedCard_userId_fkey"
    FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE INDEX "PagBankSavedCard_userId_isDefault_createdAt_idx"
  ON "PagBankSavedCard"("userId", "isDefault", "createdAt");
