ALTER TABLE "Provider"
  ADD COLUMN "vehicleVerificationStatus" "VerificationStatus" NOT NULL DEFAULT 'PENDING',
  ADD COLUMN "vehicleVerificationRejectionReason" TEXT,
  ADD COLUMN "vehicleVerificationReviewedAt" TIMESTAMP(3);

UPDATE "Provider" AS provider
SET
  "vehicleVerificationStatus" = 'APPROVED',
  "vehicleVerificationReviewedAt" = verification."reviewedAt"
FROM "VerificationCase" AS verification
WHERE verification."userId" = provider."userId"
  AND verification."status" = 'APPROVED';

UPDATE "Provider"
SET "available" = false
WHERE "vehicleVerificationStatus" <> 'APPROVED';

CREATE INDEX "Provider_vehicleVerificationStatus_available_active_idx"
  ON "Provider"("vehicleVerificationStatus", "available", "active");
