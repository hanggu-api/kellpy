CREATE TABLE IF NOT EXISTS "ClientLocation" (
  "userId" TEXT NOT NULL PRIMARY KEY REFERENCES "User"("id") ON DELETE CASCADE,
  "lat" REAL NOT NULL,
  "lng" REAL NOT NULL,
  "accuracyM" REAL,
  "capturedAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);
