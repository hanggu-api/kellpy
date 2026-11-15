ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehicleType" TEXT
    CHECK ("vehicleType" IS NULL OR "vehicleType" IN ('moto', 'bicicleta', 'carro'));

ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehicleBrand" TEXT;

ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehicleModel" TEXT;

ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehicleColor" TEXT;

ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehicleYear" TEXT;

ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehiclePlate" TEXT;

ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehicleVerificationStatus" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("vehicleVerificationStatus" IN ('PENDING', 'IN_REVIEW', 'APPROVED', 'REJECTED'));

ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehicleVerificationRejectionReason" TEXT;

ALTER TABLE "StoreDeliveryCourier"
  ADD COLUMN "vehicleVerificationReviewedAt" TEXT;

CREATE INDEX "StoreDeliveryCourier_verification_idx"
  ON "StoreDeliveryCourier"("vehicleVerificationStatus", "available");

UPDATE "StoreDeliveryCourier" SET "available"=0;
