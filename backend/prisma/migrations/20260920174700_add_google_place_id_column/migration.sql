-- Migration: 20260920174700_add_google_place_id_column
-- Adds googlePlaceId and cityContext columns that exist in schema.prisma but were missing from the DB.

-- Add googlePlaceId to ImportedPlace (if not exists)
ALTER TABLE "ImportedPlace"
  ADD COLUMN IF NOT EXISTS "googlePlaceId" TEXT;

-- Create unique index on googlePlaceId (if not exists)
CREATE UNIQUE INDEX IF NOT EXISTS "ImportedPlace_googlePlaceId_key"
  ON "ImportedPlace" ("googlePlaceId");

-- Add cityContext column (if not exists)
ALTER TABLE "ImportedPlace"
  ADD COLUMN IF NOT EXISTS "cityContext" TEXT NOT NULL DEFAULT 'Imperatriz-MA';
