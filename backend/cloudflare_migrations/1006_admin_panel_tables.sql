CREATE TABLE IF NOT EXISTS "DemoPayout" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "amountCents" INTEGER NOT NULL,
  "currency" TEXT NOT NULL DEFAULT 'brl',
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "DemoPayout_providerId_createdAt_idx"
  ON "DemoPayout"("providerId", "createdAt");

CREATE TABLE IF NOT EXISTS "RideIncident" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceRequestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "eventKey" TEXT NOT NULL UNIQUE,
  "type" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'OBSERVING',
  "startedAt" TEXT NOT NULL,
  "detectedAt" TEXT,
  "endedAt" TEXT,
  "reviewedAt" TEXT,
  "reviewedById" TEXT,
  "reviewNote" TEXT,
  "maxDistanceM" REAL,
  "lastObservedAt" TEXT,
  "metadata" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "RideIncident_serviceRequestId_createdAt_idx"
  ON "RideIncident"("serviceRequestId", "createdAt");

CREATE INDEX IF NOT EXISTS "RideIncident_type_status_detectedAt_idx"
  ON "RideIncident"("type", "status", "detectedAt");
