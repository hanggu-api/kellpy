CREATE TABLE IF NOT EXISTS "RideCancellationPolicy" (
  "id" INTEGER NOT NULL PRIMARY KEY CHECK ("id" = 1),
  "version" INTEGER NOT NULL,
  "movementThresholdM" INTEGER NOT NULL,
  "movementFeeCents" INTEGER NOT NULL,
  "passengerAbsenceRadiusM" INTEGER NOT NULL,
  "stationaryWaitSeconds" INTEGER NOT NULL,
  "movingWaitSeconds" INTEGER NOT NULL,
  "passengerMovementThresholdM" INTEGER NOT NULL,
  "driverArrivalRadiusM" INTEGER NOT NULL,
  "gpsFreshnessSeconds" INTEGER NOT NULL,
  "arrivalFeePercent" INTEGER NOT NULL,
  "noShowFeePercent" INTEGER NOT NULL,
  "platformFeeCents" INTEGER NOT NULL,
  "updatedById" TEXT,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS "RideCancellationPolicyVersion" (
  "version" INTEGER NOT NULL PRIMARY KEY,
  "snapshot" TEXT NOT NULL,
  "updatedById" TEXT,
  "createdAt" TEXT NOT NULL
);

INSERT OR IGNORE INTO "RideCancellationPolicy" (
  "id","version","movementThresholdM","movementFeeCents","passengerAbsenceRadiusM",
  "stationaryWaitSeconds","movingWaitSeconds","passengerMovementThresholdM",
  "driverArrivalRadiusM","gpsFreshnessSeconds","arrivalFeePercent","noShowFeePercent",
  "platformFeeCents","updatedAt"
) VALUES (1,1,1000,700,50,180,300,10,300,90,100,100,50,CURRENT_TIMESTAMP);

INSERT OR IGNORE INTO "RideCancellationPolicyVersion" ("version","snapshot","createdAt")
SELECT "version",json_object(
  'version',"version",
  'movementThresholdM',"movementThresholdM",
  'movementFeeCents',"movementFeeCents",
  'passengerAbsenceRadiusM',"passengerAbsenceRadiusM",
  'stationaryWaitSeconds',"stationaryWaitSeconds",
  'movingWaitSeconds',"movingWaitSeconds",
  'passengerMovementThresholdM',"passengerMovementThresholdM",
  'driverArrivalRadiusM',"driverArrivalRadiusM",
  'gpsFreshnessSeconds',"gpsFreshnessSeconds",
  'arrivalFeePercent',"arrivalFeePercent",
  'noShowFeePercent',"noShowFeePercent",
  'platformFeeCents',"platformFeeCents"
),"updatedAt"
FROM "RideCancellationPolicy" WHERE "id"=1;

ALTER TABLE "ServiceRequest" ADD COLUMN "cancellationPolicyVersion" INTEGER;
ALTER TABLE "ServiceRequest" ADD COLUMN "cancellationPolicySnapshot" TEXT;
ALTER TABLE "ServiceRequest" ADD COLUMN "passengerArrivalLat" REAL;
ALTER TABLE "ServiceRequest" ADD COLUMN "passengerArrivalLng" REAL;
ALTER TABLE "ServiceRequest" ADD COLUMN "passengerArrivalCapturedAt" TEXT;
ALTER TABLE "ServiceRequest" ADD COLUMN "cancellationVerificationStatus" TEXT;

CREATE TABLE IF NOT EXISTS "RideFinancialLedger" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceRequestId" TEXT NOT NULL,
  "entryType" TEXT NOT NULL,
  "debtorUserId" TEXT NOT NULL,
  "creditorProviderId" TEXT,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  "status" TEXT NOT NULL DEFAULT 'PENDING',
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("serviceRequestId","entryType")
);

CREATE INDEX IF NOT EXISTS "RideFinancialLedger_debtorUserId_status_idx"
  ON "RideFinancialLedger"("debtorUserId","status");

CREATE INDEX IF NOT EXISTS "RideFinancialLedger_creditorProviderId_status_idx"
  ON "RideFinancialLedger"("creditorProviderId","status");

CREATE TABLE IF NOT EXISTS "RideDebtPayment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "debtorUserId" TEXT NOT NULL,
  "creditorProviderId" TEXT,
  "paymentType" TEXT NOT NULL,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  "status" TEXT NOT NULL DEFAULT 'PENDING',
  "idempotencyKey" TEXT NOT NULL UNIQUE,
  "externalId" TEXT,
  "providerPayload" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS "RideDebtPaymentAllocation" (
  "paymentId" TEXT NOT NULL,
  "ledgerEntryId" TEXT NOT NULL,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  PRIMARY KEY ("paymentId","ledgerEntryId")
);

CREATE TABLE IF NOT EXISTS "RideCancellationProposal" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceRequestId" TEXT NOT NULL,
  "providerId" TEXT NOT NULL,
  "clientId" TEXT NOT NULL,
  "status" TEXT NOT NULL,
  "reason" TEXT NOT NULL,
  "amountCents" INTEGER NOT NULL DEFAULT 0,
  "refundPaymentId" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  "acceptedAt" TEXT,
  "cashReturnedAt" TEXT,
  "cashConfirmedAt" TEXT
);

CREATE UNIQUE INDEX IF NOT EXISTS "RideCancellationProposal_pending_serviceRequestId_idx"
  ON "RideCancellationProposal"("serviceRequestId")
  WHERE "status" IN ('PENDING','REFUND_PENDING','CASH_RETURN_PENDING','CASH_RETURNED');
