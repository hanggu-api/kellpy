CREATE TABLE IF NOT EXISTS "ClientFavoriteStore" (
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("userId", "storeId")
);

CREATE INDEX IF NOT EXISTS "ClientFavoriteStore_storeId_idx"
  ON "ClientFavoriteStore" ("storeId");

CREATE TABLE IF NOT EXISTS "ClientFavoriteProduct" (
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "productId" TEXT NOT NULL REFERENCES "StoreProduct"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("userId", "productId")
);

CREATE INDEX IF NOT EXISTS "ClientFavoriteProduct_productId_idx"
  ON "ClientFavoriteProduct" ("productId");

CREATE TABLE IF NOT EXISTS "StoreReview" (
  "orderId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "StoreOrder"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "rating" INTEGER NOT NULL CHECK ("rating" BETWEEN 1 AND 5),
  "comment" TEXT CHECK ("comment" IS NULL OR length("comment") <= 500),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "StoreReview_storeId_createdAt_idx"
  ON "StoreReview" ("storeId", "createdAt");

CREATE TABLE IF NOT EXISTS "StoreProductReview" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "orderId" TEXT NOT NULL REFERENCES "StoreOrder"("id") ON DELETE CASCADE,
  "productId" TEXT NOT NULL REFERENCES "StoreProduct"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "rating" INTEGER NOT NULL CHECK ("rating" BETWEEN 1 AND 5),
  "comment" TEXT CHECK ("comment" IS NULL OR length("comment") <= 500),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("orderId", "productId")
);

CREATE INDEX IF NOT EXISTS "StoreProductReview_productId_createdAt_idx"
  ON "StoreProductReview" ("productId", "createdAt");
