ALTER TABLE "Provider"
  ADD COLUMN "vehicleVerificationStatus" TEXT NOT NULL DEFAULT 'PENDING';
ALTER TABLE "Provider"
  ADD COLUMN "vehicleVerificationRejectionReason" TEXT;
ALTER TABLE "Provider"
  ADD COLUMN "vehicleVerificationReviewedAt" TEXT;

UPDATE "Provider"
SET "vehicleVerificationStatus" = 'APPROVED'
WHERE "active" = 1 AND "available" = 1;

UPDATE "Provider"
SET "available" = 0
WHERE "vehicleVerificationStatus" <> 'APPROVED';

CREATE INDEX "Provider_vehicleVerificationStatus_available_active_idx"
  ON "Provider"("vehicleVerificationStatus", "available", "active");

ALTER TABLE "User"
  ADD COLUMN "favoriteProviderId" TEXT REFERENCES "Provider"("id") ON DELETE SET NULL;
ALTER TABLE "ServiceRequest"
  ADD COLUMN "preferredProviderId" TEXT REFERENCES "Provider"("id") ON DELETE SET NULL;
ALTER TABLE "ServiceOffer"
  ADD COLUMN "isFavoriteDriver" INTEGER NOT NULL DEFAULT 0;

CREATE TABLE "DriverNetworkConnection" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "firstProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "secondProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "requestedByProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "status" TEXT NOT NULL DEFAULT 'PENDING' CHECK ("status" IN ('PENDING', 'ACTIVE')),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "respondedAt" TEXT,
  CHECK ("firstProviderId" < "secondProviderId"),
  CHECK ("requestedByProviderId" IN ("firstProviderId", "secondProviderId")),
  UNIQUE ("firstProviderId", "secondProviderId")
);

CREATE INDEX "DriverNetworkConnection_firstProviderId_status_idx"
  ON "DriverNetworkConnection"("firstProviderId", "status");
CREATE INDEX "DriverNetworkConnection_secondProviderId_status_idx"
  ON "DriverNetworkConnection"("secondProviderId", "status");
CREATE INDEX "ServiceRequest_preferredProviderId_status_idx"
  ON "ServiceRequest"("preferredProviderId", "status");

ALTER TABLE "Notification" ADD COLUMN "dedupeKey" TEXT;
CREATE UNIQUE INDEX "Notification_dedupeKey_key"
  ON "Notification"("dedupeKey");
