-- TripAdvisor scrape data (Imperatriz-MA).
-- ImportedPlace stays the main entity; these tables extend it with the rich
-- data scraped from TripAdvisor (restaurants + hotels).
--
-- ID convention:
--   TripAdvisorPlace.id          = 'taf:<tripadvisorPlaceId>'  (stable, dedup key)
--   ImportedPlace.googlePlaceId  = 'taf:<tripadvisorPlaceId>'  (unique index safe:
--                            never collides with ChIJ.../rg:/geo: ids)
--   children ids                 = 'taf:<placeId>:rev:<reviewId>' etc.

-- TripAdvisor Place Details (extends ImportedPlace)
CREATE TABLE "TripAdvisorPlace" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "importedPlaceId" TEXT NOT NULL REFERENCES "ImportedPlace"("id") ON DELETE CASCADE,
    "tripadvisorId" TEXT NOT NULL UNIQUE,
    "url" TEXT NOT NULL,
    "placeType" TEXT,          -- 'restaurant' | 'hotel'
    "rating" REAL,
    "reviewCount" INTEGER,
    "priceRange" TEXT,
    "cuisines" TEXT,           -- JSON array (restaurants)
    "meals" TEXT,              -- JSON array: ["Breakfast", "Lunch", "Dinner"]
    "features" TEXT,           -- JSON array: ["Reservations", "Takeout", "Delivery"]
    "dietaryRestrictions" TEXT,
    "awards" TEXT,             -- JSON array of awards/badges
    "ranking" TEXT,            -- e.g., "#5 of 120 Restaurants in Imperatriz"
    "hotelClass" TEXT,         -- hotels: traveler rating class
    "checkInTime" TEXT,        -- hotels
    "checkOutTime" TEXT,       -- hotels
    "hotelStyle" TEXT,         -- hotels: JSON array of styles/themes
    "languagesSpoken" TEXT,    -- hotels: JSON array
    "openingHours" TEXT,       -- restaurants: text form
    "phone" TEXT,
    "website" TEXT,
    "email" TEXT,
    "permanentlyClosed" INTEGER DEFAULT 0,
    "rawData" TEXT,            -- Full raw JSON for future parsing
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL
);

CREATE INDEX "TripAdvisorPlace_importedPlaceId_idx" ON "TripAdvisorPlace"("importedPlaceId");
CREATE INDEX "TripAdvisorPlace_placeType_idx" ON "TripAdvisorPlace"("placeType");

-- Reviews
CREATE TABLE "TripAdvisorReview" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "tripadvisorPlaceId" TEXT NOT NULL REFERENCES "TripAdvisorPlace"("id") ON DELETE CASCADE,
    "reviewId" TEXT NOT NULL,
    "authorName" TEXT,
    "authorLocation" TEXT,
    "authorContributionCount" INTEGER,
    "authorHelpfulVotes" INTEGER,
    "rating" INTEGER NOT NULL,
    "title" TEXT,
    "text" TEXT,
    "date" TEXT,
    "visitDate" TEXT,
    "photos" TEXT,
    "isVerified" INTEGER DEFAULT 0,
    "language" TEXT DEFAULT 'pt',
    "rawData" TEXT,
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "TripAdvisorReview_place_review_key" UNIQUE ("tripadvisorPlaceId", "reviewId")
);

CREATE INDEX "TripAdvisorReview_tripadvisorPlaceId_idx" ON "TripAdvisorReview"("tripadvisorPlaceId");
CREATE INDEX "TripAdvisorReview_rating_idx" ON "TripAdvisorReview"("rating");
CREATE INDEX "TripAdvisorReview_date_idx" ON "TripAdvisorReview"("date");

-- Photos
CREATE TABLE "TripAdvisorPhoto" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "tripadvisorPlaceId" TEXT NOT NULL REFERENCES "TripAdvisorPlace"("id") ON DELETE CASCADE,
    "photoId" TEXT NOT NULL,
    "url" TEXT NOT NULL,
    "thumbnailUrl" TEXT,
    "caption" TEXT,
    "authorName" TEXT,
    "authorLocation" TEXT,
    "date" TEXT,
    "type" TEXT,
    "width" INTEGER,
    "height" INTEGER,
    "rawData" TEXT,
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "TripAdvisorPhoto_place_photo_key" UNIQUE ("tripadvisorPlaceId", "photoId")
);

CREATE INDEX "TripAdvisorPhoto_tripadvisorPlaceId_idx" ON "TripAdvisorPhoto"("tripadvisorPlaceId");
CREATE INDEX "TripAdvisorPhoto_type_idx" ON "TripAdvisorPhoto"("type");

-- Restaurant Menus (only for restaurants)
CREATE TABLE "TripAdvisorMenu" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "tripadvisorPlaceId" TEXT NOT NULL REFERENCES "TripAdvisorPlace"("id") ON DELETE CASCADE,
    "sectionName" TEXT,
    "itemName" TEXT NOT NULL,
    "description" TEXT,
    "price" TEXT,
    "currency" TEXT DEFAULT 'BRL',
    "isVegetarian" INTEGER DEFAULT 0,
    "isVegan" INTEGER DEFAULT 0,
    "isGlutenFree" INTEGER DEFAULT 0,
    "isSpicy" INTEGER DEFAULT 0,
    "photoUrl" TEXT,
    "sortOrder" INTEGER DEFAULT 0,
    "rawData" TEXT,
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "TripAdvisorMenu_place_section_item_key" UNIQUE ("tripadvisorPlaceId", "sectionName", "itemName", "sortOrder")
);

CREATE INDEX "TripAdvisorMenu_tripadvisorPlaceId_idx" ON "TripAdvisorMenu"("tripadvisorPlaceId");

-- Hotel Amenities (only for hotels)
CREATE TABLE "TripAdvisorHotelAmenity" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "tripadvisorPlaceId" TEXT NOT NULL REFERENCES "TripAdvisorPlace"("id") ON DELETE CASCADE,
    "category" TEXT,
    "amenity" TEXT NOT NULL,
    "details" TEXT,
    "isIncluded" INTEGER DEFAULT 1,
    "rawData" TEXT,
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "TripAdvisorHotelAmenity_place_cat_amenity_key" UNIQUE ("tripadvisorPlaceId", "category", "amenity")
);

CREATE INDEX "TripAdvisorHotelAmenity_tripadvisorPlaceId_idx" ON "TripAdvisorHotelAmenity"("tripadvisorPlaceId");
