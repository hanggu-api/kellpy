-- Additive repair reviewed against the production schema.
BEGIN;

ALTER TABLE "ImportedPlace" ADD COLUMN "openNow" BOOLEAN;

ALTER TABLE "User"
  ADD COLUMN "appleId" TEXT,
  ADD COLUMN "authProvider" TEXT NOT NULL DEFAULT 'EMAIL',
  ADD COLUMN "avatarUrl" TEXT,
  ADD COLUMN "googleId" TEXT,
  ALTER COLUMN "passwordHash" SET DEFAULT '';

-- Backfill existing assets while keeping the column required.
ALTER TABLE "VerificationAsset"
  ADD COLUMN "updatedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP;

CREATE TABLE "SearchIntentMemory" (
  "key" TEXT NOT NULL,
  "query" TEXT NOT NULL,
  "interpretation" JSONB NOT NULL,
  "confirmations" INTEGER NOT NULL DEFAULT 0,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "SearchIntentMemory_pkey" PRIMARY KEY ("key")
);

CREATE TABLE "SearchPlaceReference" (
  "placeId" TEXT NOT NULL,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "SearchPlaceReference_pkey" PRIMARY KEY ("placeId")
);

CREATE TABLE "SearchResultCache" (
  "key" TEXT NOT NULL,
  "payload" JSONB NOT NULL,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "SearchResultCache_pkey" PRIMARY KEY ("key")
);

CREATE TABLE "SearchCatalogItem" (
  "id" TEXT NOT NULL,
  "kind" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "category" TEXT NOT NULL,
  "keywords" TEXT[],
  "merchantName" TEXT NOT NULL,
  "address" TEXT NOT NULL,
  "lat" DOUBLE PRECISION NOT NULL,
  "lng" DOUBLE PRECISION NOT NULL,
  "phone" TEXT,
  "whatsapp" TEXT,
  "orderUrl" TEXT,
  "website" TEXT,
  "available" BOOLEAN,
  "active" BOOLEAN NOT NULL DEFAULT true,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "SearchCatalogItem_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "SearchSelectionReceipt" (
  "id" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "intentKey" TEXT NOT NULL,
  "placeIds" TEXT[],
  "confirmed" BOOLEAN NOT NULL DEFAULT false,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "SearchSelectionReceipt_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "SearchResultCache_expiresAt_idx" ON "SearchResultCache"("expiresAt");
CREATE INDEX "SearchCatalogItem_active_category_idx" ON "SearchCatalogItem"("active", "category");
CREATE INDEX "SearchCatalogItem_lat_lng_idx" ON "SearchCatalogItem"("lat", "lng");
CREATE INDEX "SearchSelectionReceipt_expiresAt_idx" ON "SearchSelectionReceipt"("expiresAt");
CREATE UNIQUE INDEX "User_googleId_key" ON "User"("googleId");
CREATE UNIQUE INDEX "User_appleId_key" ON "User"("appleId");

COMMIT;
