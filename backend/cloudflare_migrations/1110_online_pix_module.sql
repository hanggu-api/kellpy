CREATE TABLE "OnlinePixRecipientConnection" (
  "recipientType" TEXT NOT NULL
    CHECK ("recipientType" IN ('PROVIDER', 'STORE')),
  "recipientId" TEXT NOT NULL,
  "ownerUserId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "accountId" TEXT NOT NULL,
  "accessTokenEncrypted" TEXT NOT NULL,
  "refreshTokenEncrypted" TEXT NOT NULL,
  "publicKey" TEXT,
  "expiresAt" TEXT NOT NULL,
  "connectedAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  PRIMARY KEY ("recipientType", "recipientId")
);

CREATE INDEX "OnlinePixRecipientConnection_ownerUserId_idx"
  ON "OnlinePixRecipientConnection"("ownerUserId");
CREATE INDEX "OnlinePixRecipientConnection_accountId_idx"
  ON "OnlinePixRecipientConnection"("accountId");

CREATE TABLE "OnlinePixOAuthState" (
  "stateHash" TEXT NOT NULL PRIMARY KEY,
  "recipientType" TEXT NOT NULL
    CHECK ("recipientType" IN ('PROVIDER', 'STORE')),
  "recipientId" TEXT NOT NULL,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "codeVerifierEncrypted" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL
);

CREATE INDEX "OnlinePixOAuthState_expiresAt_idx"
  ON "OnlinePixOAuthState"("expiresAt");
CREATE INDEX "OnlinePixOAuthState_recipient_idx"
  ON "OnlinePixOAuthState"("recipientType", "recipientId");

CREATE TABLE "OnlinePixPayment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "sourceType" TEXT NOT NULL
    CHECK ("sourceType" IN (
      'RIDE_DEBT', 'STORE_ORDER', 'PHARMACY_ORDER',
      'RESTAURANT_ORDER', 'BUSINESS_PAYMENT'
    )),
  "sourceId" TEXT NOT NULL,
  "recipientType" TEXT NOT NULL
    CHECK ("recipientType" IN ('PROVIDER', 'STORE')),
  "recipientId" TEXT NOT NULL,
  "accountId" TEXT NOT NULL,
  "payerUserId" TEXT REFERENCES "User"("id") ON DELETE SET NULL,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  "currency" TEXT NOT NULL DEFAULT 'BRL' CHECK ("currency" = 'BRL'),
  "idempotencyKey" TEXT NOT NULL UNIQUE,
  "externalReference" TEXT NOT NULL UNIQUE,
  "providerPaymentId" TEXT UNIQUE,
  "status" TEXT NOT NULL
    CHECK ("status" IN (
      'CREATING', 'PENDING', 'PAID', 'FAILED',
      'REFUNDED', 'DISPUTED', 'EXPIRED'
    )),
  "pixQrCode" TEXT,
  "pixQrCodeBase64" TEXT,
  "pixTicketUrl" TEXT,
  "expiresAt" TEXT,
  "paidAt" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX "OnlinePixPayment_source_idx"
  ON "OnlinePixPayment"("sourceType", "sourceId");
CREATE INDEX "OnlinePixPayment_recipient_status_createdAt_idx"
  ON "OnlinePixPayment"("recipientType", "recipientId", "status", "createdAt");
