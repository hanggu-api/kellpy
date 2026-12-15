CREATE TABLE "StoreProductMedia" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "productId" TEXT NOT NULL
    REFERENCES "StoreProduct"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE', 'VIDEO')),
  "url" TEXT NOT NULL,
  "contentType" TEXT,
  "sizeBytes" INTEGER,
  "durationMs" INTEGER CHECK ("durationMs" IS NULL OR "durationMs" BETWEEN 1 AND 120000),
  "position" INTEGER NOT NULL DEFAULT 0 CHECK ("position" >= 0),
  "objectKey" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX "StoreProductMedia_product_position_idx"
  ON "StoreProductMedia"("productId", "position");
CREATE INDEX "StoreProductMedia_store_product_idx"
  ON "StoreProductMedia"("storeId", "productId");

CREATE TABLE "StoreProductMediaUpload" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "productId" TEXT NOT NULL
    REFERENCES "StoreProduct"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "objectKey" TEXT NOT NULL UNIQUE,
  "uploadId" TEXT NOT NULL,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE', 'VIDEO')),
  "contentType" TEXT NOT NULL,
  "expectedSizeBytes" INTEGER NOT NULL
    CHECK ("expectedSizeBytes" BETWEEN 1 AND 1073741824),
  "durationMs" INTEGER CHECK ("durationMs" IS NULL OR "durationMs" BETWEEN 1 AND 120000),
  "status" TEXT NOT NULL DEFAULT 'OPEN'
    CHECK ("status" IN ('OPEN', 'COMPLETED', 'CANCELLED')),
  "createdAt" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL
);

CREATE INDEX "StoreProductMediaUpload_product_status_idx"
  ON "StoreProductMediaUpload"("productId", "status", "expiresAt");

CREATE TABLE "StoreProductMediaUploadPart" (
  "uploadSessionId" TEXT NOT NULL
    REFERENCES "StoreProductMediaUpload"("id") ON DELETE CASCADE,
  "partNumber" INTEGER NOT NULL CHECK ("partNumber" BETWEEN 1 AND 10000),
  "etag" TEXT NOT NULL,
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" > 0),
  PRIMARY KEY ("uploadSessionId", "partNumber")
);

INSERT OR IGNORE INTO "StoreProductMedia" (
  "id", "storeId", "productId", "mediaType", "url", "position",
  "createdAt", "updatedAt"
)
SELECT
  "id" || ':legacy-image', "storeId", "id", 'IMAGE', "imageUrl", 0,
  "createdAt", "updatedAt"
FROM "StoreProduct"
WHERE "imageUrl" IS NOT NULL AND TRIM("imageUrl") <> '';
