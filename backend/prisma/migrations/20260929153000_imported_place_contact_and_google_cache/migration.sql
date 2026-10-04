-- Colunas de contato descobertas pelo scraper (enrich.py) e cache do
-- Google Places, para nao re-consultar a API paga.
ALTER TABLE "ImportedPlace"
  ADD COLUMN IF NOT EXISTS "email" TEXT,
  ADD COLUMN IF NOT EXISTS "instagram" TEXT,
  ADD COLUMN IF NOT EXISTS "facebook" TEXT,
  ADD COLUMN IF NOT EXISTS "whatsapp" TEXT,
  ADD COLUMN IF NOT EXISTS "social" TEXT,
  ADD COLUMN IF NOT EXISTS "enrichedAt" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "googleEnrichedAt" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "googleLookupStatus" TEXT;

CREATE TABLE IF NOT EXISTS "GooglePlaceDetail" (
  "placeId" TEXT NOT NULL PRIMARY KEY,
  "name" TEXT,
  "formattedAddress" TEXT,
  "formattedPhoneNumber" TEXT,
  "internationalPhoneNumber" TEXT,
  "website" TEXT,
  "googleMapsUri" TEXT,
  "rating" DOUBLE PRECISION,
  "userRatingsTotal" INTEGER,
  "primaryType" TEXT,
  "businessStatus" TEXT,
  "openingHours" TEXT,
  "weekdayText" TEXT,
  "priceLevel" INTEGER,
  "lat" DOUBLE PRECISION,
  "lng" DOUBLE PRECISION,
  "types" TEXT,
  "googleResponse" TEXT,
  "enrichedAt" TIMESTAMP(3),
  "updatedAt" TIMESTAMP(3) NOT NULL
);
