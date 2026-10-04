CREATE TABLE IF NOT EXISTS "RideLocation" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceRequestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "role" TEXT NOT NULL,
  "lat" REAL NOT NULL,
  "lng" REAL NOT NULL,
  "capturedAt" TEXT NOT NULL,
  "receivedAt" TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS "RideLocation_serviceRequestId_userId_capturedAt_idx"
ON "RideLocation"("serviceRequestId", "userId", "capturedAt");

CREATE INDEX IF NOT EXISTS "RideLocation_capturedAt_idx" ON "RideLocation"("capturedAt");