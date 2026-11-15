CREATE TABLE IF NOT EXISTS "ClientStoreCart" (
  "userId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "User"("id") ON DELETE CASCADE,
  "storeId" TEXT
    REFERENCES "Store"("id") ON DELETE SET NULL,
  "cartJson" TEXT,
  "revision" INTEGER NOT NULL DEFAULT 0 CHECK ("revision" >= 0),
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS "ClientStoreCartEvent" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "userId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE CASCADE,
  "storeId" TEXT
    REFERENCES "Store"("id") ON DELETE SET NULL,
  "revision" INTEGER NOT NULL CHECK ("revision" > 0),
  "eventType" TEXT NOT NULL CHECK (
    "eventType" IN ('CART_CREATED', 'CART_UPDATED', 'STORE_CHANGED', 'CART_CLEARED')
  ),
  "itemCount" INTEGER NOT NULL CHECK ("itemCount" >= 0),
  "metadataJson" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ClientStoreCartEvent_userId_createdAt_idx"
  ON "ClientStoreCartEvent"("userId", "createdAt");
CREATE INDEX IF NOT EXISTS "ClientStoreCartEvent_storeId_createdAt_idx"
  ON "ClientStoreCartEvent"("storeId", "createdAt");
