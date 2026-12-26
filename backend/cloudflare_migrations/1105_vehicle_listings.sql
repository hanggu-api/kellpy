CREATE TABLE IF NOT EXISTS "VehicleListing" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "sellerUserId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "category" TEXT NOT NULL,
  "condition" TEXT NOT NULL DEFAULT 'USED',
  "status" TEXT NOT NULL DEFAULT 'DRAFT',
  "title" TEXT NOT NULL,
  "description" TEXT,
  "brand" TEXT,
  "model" TEXT,
  "version" TEXT,
  "manufactureYear" INTEGER,
  "modelYear" INTEGER,
  "fuelType" TEXT,
  "powerValue" REAL,
  "powerUnit" TEXT,
  "engineDisplacement" INTEGER,
  "electric" INTEGER NOT NULL DEFAULT 0 CHECK ("electric" IN (0, 1)),
  "batteryCapacity" REAL,
  "rangeKm" REAL,
  "color" TEXT,
  "mileageKm" INTEGER,
  "transmission" TEXT,
  "doors" INTEGER,
  "priceCents" INTEGER NOT NULL CHECK ("priceCents" >= 0),
  "city" TEXT NOT NULL,
  "state" TEXT NOT NULL,
  "metadata" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "VehicleListing_public_search_idx"
  ON "VehicleListing"("status","category","city","state","priceCents");
CREATE INDEX IF NOT EXISTS "VehicleListing_seller_idx"
  ON "VehicleListing"("sellerUserId","status","updatedAt");
