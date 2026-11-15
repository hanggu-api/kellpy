ALTER TABLE "StoreOrder"
  ADD COLUMN "paymentMethod" TEXT NOT NULL DEFAULT 'CONTACT_STORE'
    CHECK ("paymentMethod" IN (
      'CONTACT_STORE', 'PIX', 'CASH_ON_DELIVERY', 'CARD_ON_DELIVERY',
      'CASH_AT_PICKUP', 'CARD_AT_PICKUP'
    ));

ALTER TABLE "StoreOrder"
  ADD COLUMN "paymentStatus" TEXT NOT NULL DEFAULT 'UNPAID'
    CHECK ("paymentStatus" IN (
      'UNPAID', 'PENDING', 'PAID', 'FAILED', 'REFUNDED', 'DISPUTED'
    ));

CREATE TABLE "StoreMercadoPagoConnection" (
  "storeId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "Store"("id") ON DELETE CASCADE,
  "accountId" TEXT NOT NULL,
  "accessTokenEncrypted" TEXT NOT NULL,
  "refreshTokenEncrypted" TEXT NOT NULL,
  "publicKey" TEXT,
  "expiresAt" TEXT NOT NULL,
  "connectedAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX "StoreMercadoPagoConnection_accountId_idx"
  ON "StoreMercadoPagoConnection"("accountId");

CREATE TABLE "StoreMercadoPagoOAuthState" (
  "stateHash" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "codeVerifierEncrypted" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL
);

CREATE INDEX "StoreMercadoPagoOAuthState_expiresAt_idx"
  ON "StoreMercadoPagoOAuthState"("expiresAt");

CREATE TABLE "StoreOrderPayment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "orderId" TEXT NOT NULL UNIQUE
    REFERENCES "StoreOrder"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "providerPaymentId" TEXT NOT NULL UNIQUE,
  "idempotencyKey" TEXT NOT NULL UNIQUE,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  "applicationFeeCents" INTEGER NOT NULL CHECK ("applicationFeeCents" >= 0),
  "status" TEXT NOT NULL
    CHECK ("status" IN ('PENDING', 'PAID', 'FAILED', 'REFUNDED', 'DISPUTED')),
  "pixQrCode" TEXT,
  "pixQrCodeBase64" TEXT,
  "pixTicketUrl" TEXT,
  "expiresAt" TEXT,
  "paidAt" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX "StoreOrderPayment_storeId_status_createdAt_idx"
  ON "StoreOrderPayment"("storeId", "status", "createdAt");
