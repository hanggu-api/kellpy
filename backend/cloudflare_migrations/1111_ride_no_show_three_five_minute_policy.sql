UPDATE "RideCancellationPolicy"
SET "version"="version"+1,
    "stationaryWaitSeconds"=180,
    "movingWaitSeconds"=300,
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

UPDATE "RideCancellationPolicyScope"
SET "version"="version"+1,
    "policySnapshot"=json_set(
      "policySnapshot",
      '$.version',"version"+1,
      '$.stationaryWaitSeconds',180,
      '$.movingWaitSeconds',300
    ),
    "updatedAt"=CURRENT_TIMESTAMP;

INSERT OR IGNORE INTO "RideCancellationPolicyScopeVersion" (
  "scopeId","version","snapshot","updatedById","createdAt"
)
SELECT "id","version","policySnapshot","updatedById","updatedAt"
FROM "RideCancellationPolicyScope";
