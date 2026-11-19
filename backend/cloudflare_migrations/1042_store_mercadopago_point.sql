CREATE TABLE "StoreMercadoPagoPointConnection" (
  "storeId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "Store"("id") ON DELETE CASCADE,
  "accountId" TEXT NOT NULL,
  "credentialsEncrypted" TEXT NOT NULL,
  "deviceId" TEXT,
  "connectedAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX "StoreMercadoPagoPointConnection_accountId_idx"
  ON "StoreMercadoPagoPointConnection"("accountId");

CREATE TABLE "StoreMercadoPagoPointOAuthState" (
  "stateHash" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "codeVerifierEncrypted" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL
);

CREATE INDEX "StoreMercadoPagoPointOAuthState_expiresAt_idx"
  ON "StoreMercadoPagoPointOAuthState"("expiresAt");

CREATE TABLE "StoreOrderPointPayment" (
  "orderId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "StoreOrder"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "providerOrderId" TEXT UNIQUE,
  "idempotencyKey" TEXT NOT NULL UNIQUE,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  "applicationFeeCents" INTEGER NOT NULL CHECK ("applicationFeeCents" >= 0),
  "status" TEXT NOT NULL
    CHECK ("status" IN ('PENDING','PAID','FAILED','REFUNDED','DISPUTED')),
  "paidAt" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX "StoreOrderPointPayment_storeId_status_createdAt_idx"
  ON "StoreOrderPointPayment"("storeId","status","createdAt");
