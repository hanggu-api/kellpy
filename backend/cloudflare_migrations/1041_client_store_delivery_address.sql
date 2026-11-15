CREATE TABLE IF NOT EXISTS "ClientStoreDeliveryAddress" (
  "userId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "User"("id") ON DELETE CASCADE,
  "deliveryAddress" TEXT NOT NULL
    CHECK (length(trim("deliveryAddress")) BETWEEN 1 AND 200),
  "residenceType" TEXT NOT NULL
    CHECK ("residenceType" IN ('HOUSE', 'APARTMENT')),
  "complement" TEXT
    CHECK ("complement" IS NULL OR length(trim("complement")) <= 120),
  "latitude" REAL,
  "longitude" REAL,
  "updatedAt" TEXT NOT NULL,
  CHECK (
    ("latitude" IS NULL AND "longitude" IS NULL) OR
    ("latitude" BETWEEN -90 AND 90 AND "longitude" BETWEEN -180 AND 180)
  )
);
