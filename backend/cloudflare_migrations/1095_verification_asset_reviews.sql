ALTER TABLE "VerificationAsset" ADD COLUMN "reviewStatus" TEXT NOT NULL DEFAULT 'PENDING';
ALTER TABLE "VerificationAsset" ADD COLUMN "reviewReason" TEXT;
ALTER TABLE "VerificationAsset" ADD COLUMN "reviewedAt" TEXT;
ALTER TABLE "VerificationAsset" ADD COLUMN "replacesAssetId" TEXT;
ALTER TABLE "VerificationAsset" ADD COLUMN "supersededByAssetId" TEXT;

CREATE INDEX "VerificationAsset_caseId_reviewStatus_idx"
ON "VerificationAsset"("caseId", "reviewStatus");

UPDATE "VerificationAsset"
SET "reviewStatus" = COALESCE((
      SELECT c."status" FROM "VerificationCase" c WHERE c."id" = "VerificationAsset"."caseId"
    ), 'PENDING'),
    "reviewReason" = (
      SELECT c."rejectionReason" FROM "VerificationCase" c WHERE c."id" = "VerificationAsset"."caseId"
    ),
    "reviewedAt" = (
      SELECT c."reviewedAt" FROM "VerificationCase" c WHERE c."id" = "VerificationAsset"."caseId"
    )
WHERE "type" IN ('ID_FRONT', 'ID_BACK');

UPDATE "VerificationAsset"
SET "reviewStatus" = COALESCE((
      SELECT p."vehicleVerificationStatus"
      FROM "VerificationCase" c JOIN "User" u ON u."id" = c."userId"
      LEFT JOIN "Provider" p ON p."userId" = u."id"
      LEFT JOIN "StoreDeliveryCourier" d ON d."userId" = u."id"
      WHERE c."id" = "VerificationAsset"."caseId"
      LIMIT 1
    ), (
      SELECT d."vehicleVerificationStatus"
      FROM "VerificationCase" c JOIN "User" u ON u."id" = c."userId"
      LEFT JOIN "Provider" p ON p."userId" = u."id"
      LEFT JOIN "StoreDeliveryCourier" d ON d."userId" = u."id"
      WHERE c."id" = "VerificationAsset"."caseId"
      LIMIT 1
    ), 'PENDING'),
    "reviewReason" = COALESCE((
      SELECT p."vehicleVerificationRejectionReason"
      FROM "VerificationCase" c JOIN "User" u ON u."id" = c."userId"
      LEFT JOIN "Provider" p ON p."userId" = u."id"
      LEFT JOIN "StoreDeliveryCourier" d ON d."userId" = u."id"
      WHERE c."id" = "VerificationAsset"."caseId"
      LIMIT 1
    ), (
      SELECT d."vehicleVerificationRejectionReason"
      FROM "VerificationCase" c JOIN "User" u ON u."id" = c."userId"
      LEFT JOIN "Provider" p ON p."userId" = u."id"
      LEFT JOIN "StoreDeliveryCourier" d ON d."userId" = u."id"
      WHERE c."id" = "VerificationAsset"."caseId"
      LIMIT 1
    )),
    "reviewedAt" = COALESCE((
      SELECT p."vehicleVerificationReviewedAt"
      FROM "VerificationCase" c JOIN "User" u ON u."id" = c."userId"
      LEFT JOIN "Provider" p ON p."userId" = u."id"
      LEFT JOIN "StoreDeliveryCourier" d ON d."userId" = u."id"
      WHERE c."id" = "VerificationAsset"."caseId"
      LIMIT 1
    ), (
      SELECT d."vehicleVerificationReviewedAt"
      FROM "VerificationCase" c JOIN "User" u ON u."id" = c."userId"
      LEFT JOIN "Provider" p ON p."userId" = u."id"
      LEFT JOIN "StoreDeliveryCourier" d ON d."userId" = u."id"
      WHERE c."id" = "VerificationAsset"."caseId"
      LIMIT 1
    ))
WHERE "type" IN ('VEHICLE_DOCUMENT', 'VEHICLE_PHOTO', 'VEHICLE_VIDEO');
