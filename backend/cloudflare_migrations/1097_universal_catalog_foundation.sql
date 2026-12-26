-- Universal catalog foundation.
-- This migration is additive: existing StoreProduct and order flows remain intact.

CREATE TABLE IF NOT EXISTS "CatalogCategory" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "parentId" TEXT REFERENCES "CatalogCategory"("id") ON DELETE SET NULL,
  "storeId" TEXT REFERENCES "Store"("id") ON DELETE CASCADE,
  "name" TEXT NOT NULL,
  "slug" TEXT NOT NULL,
  "path" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'ACTIVE',
  "source" TEXT NOT NULL DEFAULT 'CUSTOM',
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("storeId", "slug")
);

CREATE INDEX IF NOT EXISTS "CatalogCategory_parent_status_idx"
  ON "CatalogCategory"("parentId", "status");
CREATE INDEX IF NOT EXISTS "CatalogCategory_path_idx"
  ON "CatalogCategory"("path");

CREATE TABLE IF NOT EXISTS "CatalogAttributeDefinition" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "categoryId" TEXT NOT NULL REFERENCES "CatalogCategory"("id") ON DELETE CASCADE,
  "key" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "valueType" TEXT NOT NULL,
  "unit" TEXT,
  "required" INTEGER NOT NULL DEFAULT 0 CHECK ("required" IN (0, 1)),
  "multiple" INTEGER NOT NULL DEFAULT 0 CHECK ("multiple" IN (0, 1)),
  "variant" INTEGER NOT NULL DEFAULT 0 CHECK ("variant" IN (0, 1)),
  "filterable" INTEGER NOT NULL DEFAULT 0 CHECK ("filterable" IN (0, 1)),
  "searchable" INTEGER NOT NULL DEFAULT 0 CHECK ("searchable" IN (0, 1)),
  "position" INTEGER NOT NULL DEFAULT 0,
  "validation" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("categoryId", "key")
);

CREATE INDEX IF NOT EXISTS "CatalogAttributeDefinition_category_position_idx"
  ON "CatalogAttributeDefinition"("categoryId", "position");

CREATE TABLE IF NOT EXISTS "CatalogAttributeOption" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "attributeId" TEXT NOT NULL REFERENCES "CatalogAttributeDefinition"("id") ON DELETE CASCADE,
  "value" TEXT NOT NULL,
  "label" TEXT NOT NULL,
  "position" INTEGER NOT NULL DEFAULT 0,
  UNIQUE ("attributeId", "value")
);

CREATE TABLE IF NOT EXISTS "CatalogProduct" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "categoryId" TEXT NOT NULL REFERENCES "CatalogCategory"("id") ON DELETE RESTRICT,
  "name" TEXT NOT NULL,
  "slug" TEXT NOT NULL,
  "description" TEXT,
  "brand" TEXT,
  "manufacturer" TEXT,
  "condition" TEXT NOT NULL DEFAULT 'NEW',
  "status" TEXT NOT NULL DEFAULT 'DRAFT',
  "metadata" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("storeId", "slug")
);

CREATE INDEX IF NOT EXISTS "CatalogProduct_store_status_idx"
  ON "CatalogProduct"("storeId", "status");
CREATE INDEX IF NOT EXISTS "CatalogProduct_category_status_idx"
  ON "CatalogProduct"("categoryId", "status");

CREATE TABLE IF NOT EXISTS "CatalogProductAttributeValue" (
  "productId" TEXT NOT NULL REFERENCES "CatalogProduct"("id") ON DELETE CASCADE,
  "attributeId" TEXT NOT NULL REFERENCES "CatalogAttributeDefinition"("id") ON DELETE CASCADE,
  "valueText" TEXT,
  "valueNumber" REAL,
  "valueBoolean" INTEGER CHECK ("valueBoolean" IS NULL OR "valueBoolean" IN (0, 1)),
  "valueJson" TEXT,
  PRIMARY KEY ("productId", "attributeId")
);

CREATE INDEX IF NOT EXISTS "CatalogProductAttributeValue_attribute_number_idx"
  ON "CatalogProductAttributeValue"("attributeId", "valueNumber");

CREATE TABLE IF NOT EXISTS "CatalogProductVariant" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "productId" TEXT NOT NULL REFERENCES "CatalogProduct"("id") ON DELETE CASCADE,
  "sku" TEXT,
  "name" TEXT NOT NULL,
  "priceCents" INTEGER CHECK ("priceCents" IS NULL OR "priceCents" >= 0),
  "weightGrams" INTEGER CHECK ("weightGrams" IS NULL OR "weightGrams" >= 0),
  "dimensions" TEXT,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("productId", "sku")
);

CREATE INDEX IF NOT EXISTS "CatalogProductVariant_product_active_idx"
  ON "CatalogProductVariant"("productId", "active");

CREATE TABLE IF NOT EXISTS "CatalogVariantAttributeValue" (
  "variantId" TEXT NOT NULL REFERENCES "CatalogProductVariant"("id") ON DELETE CASCADE,
  "attributeId" TEXT NOT NULL REFERENCES "CatalogAttributeDefinition"("id") ON DELETE CASCADE,
  "valueText" TEXT,
  "valueNumber" REAL,
  "valueJson" TEXT,
  PRIMARY KEY ("variantId", "attributeId")
);

CREATE TABLE IF NOT EXISTS "CatalogProductIdentifier" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "productId" TEXT NOT NULL REFERENCES "CatalogProduct"("id") ON DELETE CASCADE,
  "variantId" TEXT REFERENCES "CatalogProductVariant"("id") ON DELETE CASCADE,
  "type" TEXT NOT NULL,
  "value" TEXT NOT NULL,
  UNIQUE ("type", "value")
);

CREATE TABLE IF NOT EXISTS "CatalogOffer" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "productId" TEXT NOT NULL REFERENCES "CatalogProduct"("id") ON DELETE CASCADE,
  "variantId" TEXT REFERENCES "CatalogProductVariant"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "sku" TEXT,
  "priceCents" INTEGER NOT NULL CHECK ("priceCents" >= 0),
  "compareAtPriceCents" INTEGER CHECK ("compareAtPriceCents" IS NULL OR "compareAtPriceCents" >= 0),
  "status" TEXT NOT NULL DEFAULT 'ACTIVE',
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("storeId", "productId", "variantId")
);

CREATE INDEX IF NOT EXISTS "CatalogOffer_store_status_price_idx"
  ON "CatalogOffer"("storeId", "status", "priceCents");

CREATE TABLE IF NOT EXISTS "CatalogInventoryBalance" (
  "offerId" TEXT NOT NULL REFERENCES "CatalogOffer"("id") ON DELETE CASCADE,
  "locationKey" TEXT NOT NULL DEFAULT 'default',
  "quantity" INTEGER NOT NULL DEFAULT 0 CHECK ("quantity" >= 0),
  "reservedQuantity" INTEGER NOT NULL DEFAULT 0 CHECK ("reservedQuantity" >= 0),
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("offerId", "locationKey")
);

CREATE INDEX IF NOT EXISTS "CatalogInventoryBalance_location_idx"
  ON "CatalogInventoryBalance"("locationKey", "quantity");
