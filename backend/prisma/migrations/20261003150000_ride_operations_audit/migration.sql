ALTER TABLE "ServiceRequest"
  ADD COLUMN "plannedRoutePolyline" TEXT;

CREATE TABLE "RideIncident" (
  "id" TEXT NOT NULL,
  "serviceRequestId" TEXT NOT NULL,
  "eventKey" TEXT NOT NULL,
  "type" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'OBSERVING',
  "startedAt" TIMESTAMP(3) NOT NULL,
  "detectedAt" TIMESTAMP(3),
  "endedAt" TIMESTAMP(3),
  "reviewedAt" TIMESTAMP(3),
  "reviewedById" TEXT,
  "reviewNote" TEXT,
  "maxDistanceM" DOUBLE PRECISION,
  "lastObservedAt" TIMESTAMP(3),
  "metadata" JSONB,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "RideIncident_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "RideIncident_eventKey_key" ON "RideIncident"("eventKey");
CREATE INDEX "RideIncident_serviceRequestId_createdAt_idx" ON "RideIncident"("serviceRequestId", "createdAt");
CREATE INDEX "RideIncident_type_status_detectedAt_idx" ON "RideIncident"("type", "status", "detectedAt");

ALTER TABLE "RideIncident"
  ADD CONSTRAINT "RideIncident_serviceRequestId_fkey"
  FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id")
  ON DELETE CASCADE ON UPDATE CASCADE;
