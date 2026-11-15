CREATE TABLE IF NOT EXISTS "StoreReview" (
  "orderId" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "rating" INTEGER NOT NULL CHECK ("rating" BETWEEN 1 AND 5),
  "comment" TEXT CHECK ("comment" IS NULL OR length("comment") <= 500),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY ("orderId") REFERENCES "StoreOrder"("id") ON DELETE CASCADE,
  FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE,
  FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS "StoreReview_storeId_createdAt_idx"
  ON "StoreReview" ("storeId", "createdAt");
