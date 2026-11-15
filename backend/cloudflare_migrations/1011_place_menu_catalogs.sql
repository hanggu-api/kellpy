CREATE TABLE IF NOT EXISTS "PlaceMenuCatalog" (
  "placeKey" TEXT NOT NULL PRIMARY KEY,
  "name" TEXT NOT NULL,
  "lat" REAL,
  "lng" REAL,
  "source" TEXT NOT NULL,
  "sourceLabel" TEXT,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1))
);

CREATE TABLE IF NOT EXISTS "PlaceMenuCatalogChunk" (
  "placeKey" TEXT NOT NULL REFERENCES "PlaceMenuCatalog"("placeKey")
    ON DELETE CASCADE,
  "chunkIndex" INTEGER NOT NULL,
  "payload" TEXT NOT NULL,
  PRIMARY KEY ("placeKey", "chunkIndex")
);
