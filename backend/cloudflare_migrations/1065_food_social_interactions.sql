CREATE TABLE IF NOT EXISTS "StoreProductLike" (
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "productId" TEXT NOT NULL REFERENCES "StoreProduct"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("userId", "productId")
);

CREATE INDEX IF NOT EXISTS "StoreProductLike_productId_createdAt_idx"
  ON "StoreProductLike" ("productId", "createdAt");

CREATE TABLE IF NOT EXISTS "StoreProductComment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "productId" TEXT NOT NULL REFERENCES "StoreProduct"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "comment" TEXT NOT NULL
    CHECK (length(trim("comment")) BETWEEN 1 AND 500),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "StoreProductComment_productId_createdAt_idx"
  ON "StoreProductComment" ("productId", "createdAt");
