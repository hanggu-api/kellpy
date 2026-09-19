-- Create migration: 20260917200000_add_google_places_cache
-- This migration adds tables for caching Google Places Autocomplete results
-- and Place Details to reduce API calls and costs.

CREATE TABLE "GooglePlaceSuggestion" (
    "id" TEXT NOT NULL,
    "searchInput" TEXT NOT NULL,
    "predictionPlaceId" TEXT NOT NULL,
    "description" TEXT NOT NULL,
    "mainText" TEXT,
    "secondaryText" TEXT,
    "distanceMeters" INTEGER,
    "types" TEXT NOT NULL DEFAULT '[]',
    "structuredFormatting" TEXT NOT NULL DEFAULT '{}',
    "lat" DOUBLE PRECISION,
    "lng" DOUBLE PRECISION,
    "isEstablishment" BOOLEAN NOT NULL DEFAULT false,
    "googleResponse" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "GooglePlaceSuggestion_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "GooglePlaceDetail" (
    "id" TEXT NOT NULL,
    "placeId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "formattedAddress" TEXT,
    "formattedPhoneNumber" TEXT,
    "internationalPhoneNumber" TEXT,
    "website" TEXT,
    "rating" DOUBLE PRECISION,
    "userRatingsTotal" INTEGER,
    "openingHours" TEXT,
    "weekdayText" TEXT,
    "priceLevel" INTEGER,
    "types" TEXT NOT NULL DEFAULT '[]',
    "googleResponse" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "GooglePlaceDetail_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "GooglePlaceSuggestion_searchInput_idx" ON "GooglePlaceSuggestion"("searchInput");
CREATE INDEX "GooglePlaceSuggestion_createdAt_idx" ON "GooglePlaceSuggestion"("createdAt");
CREATE INDEX "GooglePlaceSuggestion_placeId_idx" ON "GooglePlaceSuggestion"("predictionPlaceId");
CREATE UNIQUE INDEX "GooglePlaceSuggestion_searchInput_predictionPlaceId_key" ON "GooglePlaceSuggestion"("searchInput", "predictionPlaceId");
CREATE INDEX "GooglePlaceDetail_placeId_idx" ON "GooglePlaceDetail"("placeId");
CREATE UNIQUE INDEX "GooglePlaceDetail_placeId_key" ON "GooglePlaceDetail"("placeId");
