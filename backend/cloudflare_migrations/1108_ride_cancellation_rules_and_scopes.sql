ALTER TABLE "RideCancellationPolicy"
  ADD COLUMN "movementFeePercent" INTEGER NOT NULL DEFAULT 0;

UPDATE "RideCancellationPolicy"
SET "version"="version"+1,
    "movementThresholdM"=500,
    "movementFeeCents"=0,
    "movementFeePercent"=50,
    "stationaryWaitSeconds"=300,
    "movingWaitSeconds"=300,
    "arrivalFeePercent"=0,
    "noShowFeePercent"=100,
    "updatedAt"=CURRENT_TIMESTAMP
WHERE "id"=1;

INSERT OR IGNORE INTO "RideCancellationPolicyVersion" (
  "version","snapshot","updatedById","createdAt"
)
SELECT "version",json_object(
  'version',"version",
  'movementThresholdM',"movementThresholdM",
  'movementFeeCents',"movementFeeCents",
  'movementFeePercent',"movementFeePercent",
  'passengerAbsenceRadiusM',"passengerAbsenceRadiusM",
  'stationaryWaitSeconds',"stationaryWaitSeconds",
  'movingWaitSeconds',"movingWaitSeconds",
  'passengerMovementThresholdM',"passengerMovementThresholdM",
  'driverArrivalRadiusM',"driverArrivalRadiusM",
  'gpsFreshnessSeconds',"gpsFreshnessSeconds",
  'arrivalFeePercent',"arrivalFeePercent",
  'noShowFeePercent',"noShowFeePercent",
  'platformFeeCents',"platformFeeCents"
),"updatedById","updatedAt"
FROM "RideCancellationPolicy" WHERE "id"=1;

CREATE TABLE IF NOT EXISTS "RideCancellationPolicyScope" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "name" TEXT NOT NULL,
  "priority" INTEGER NOT NULL DEFAULT 0,
  "geofenceJson" TEXT NOT NULL,
  "version" INTEGER NOT NULL,
  "policySnapshot" TEXT NOT NULL,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0,1)),
  "updatedById" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS "RideCancellationPolicyScope_active_priority_idx"
  ON "RideCancellationPolicyScope"("active","priority" DESC,"id");

CREATE TABLE IF NOT EXISTS "RideCancellationPolicyScopeVersion" (
  "scopeId" TEXT NOT NULL,
  "version" INTEGER NOT NULL,
  "snapshot" TEXT NOT NULL,
  "updatedById" TEXT,
  "createdAt" TEXT NOT NULL,
  PRIMARY KEY ("scopeId","version")
);
