ALTER TABLE "Store"
  ADD COLUMN "deliveryFeeCents" INTEGER NOT NULL DEFAULT 0
    CHECK ("deliveryFeeCents" >= 0);

ALTER TABLE "StoreProduct"
  ADD COLUMN "trackInventory" INTEGER NOT NULL DEFAULT 0
    CHECK ("trackInventory" IN (0, 1));

ALTER TABLE "StoreProduct"
  ADD COLUMN "stockQuantity" INTEGER NOT NULL DEFAULT 0
    CHECK ("stockQuantity" >= 0);

ALTER TABLE "StoreProduct"
  ADD COLUMN "compareAtPriceCents" INTEGER
    CHECK ("compareAtPriceCents" IS NULL OR "compareAtPriceCents" >= 0);

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryFeeCents" INTEGER NOT NULL DEFAULT 0
    CHECK ("deliveryFeeCents" >= 0);

ALTER TABLE "StoreOrderItem"
  ADD COLUMN "productName" TEXT;

ALTER TABLE "StoreOrderItem"
  ADD COLUMN "variantId" TEXT
    REFERENCES "StoreProductVariant"("id") ON DELETE SET NULL;

ALTER TABLE "StoreOrderItem"
  ADD COLUMN "variantName" TEXT;

CREATE TABLE "StoreProductVariant" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "productId" TEXT NOT NULL
    REFERENCES "StoreProduct"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "name" TEXT NOT NULL,
  "sku" TEXT,
  "priceCents" INTEGER
    CHECK ("priceCents" IS NULL OR "priceCents" >= 0),
  "stockQuantity" INTEGER NOT NULL DEFAULT 0
    CHECK ("stockQuantity" >= 0),
  "active" INTEGER NOT NULL DEFAULT 1
    CHECK ("active" IN (0, 1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("storeId", "sku")
);

CREATE INDEX "StoreProductVariant_productId_active_idx"
  ON "StoreProductVariant"("productId", "active");

CREATE INDEX "StoreOrder_delivery_status_created_idx"
  ON "StoreOrder"("deliveryMethod", "status", "createdAt");
