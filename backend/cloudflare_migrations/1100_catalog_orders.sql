CREATE TABLE IF NOT EXISTS "CatalogOrder" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE RESTRICT,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE RESTRICT,
  "status" TEXT NOT NULL DEFAULT 'PENDING_PAYMENT',
  "totalCents" INTEGER NOT NULL CHECK ("totalCents" >= 0),
  "notes" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS "CatalogOrderItem" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "orderId" TEXT NOT NULL REFERENCES "CatalogOrder"("id") ON DELETE CASCADE,
  "offerId" TEXT NOT NULL REFERENCES "CatalogOffer"("id") ON DELETE RESTRICT,
  "variantId" TEXT REFERENCES "CatalogProductVariant"("id") ON DELETE SET NULL,
  "productName" TEXT NOT NULL,
  "variantName" TEXT,
  "quantity" INTEGER NOT NULL CHECK ("quantity" > 0),
  "unitPriceCents" INTEGER NOT NULL CHECK ("unitPriceCents" >= 0),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "CatalogOrder_user_created_idx" ON "CatalogOrder"("userId", "createdAt" DESC);
CREATE INDEX IF NOT EXISTS "CatalogOrder_store_status_idx" ON "CatalogOrder"("storeId", "status");
