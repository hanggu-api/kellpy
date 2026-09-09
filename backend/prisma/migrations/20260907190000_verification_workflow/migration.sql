CREATE TYPE "VerificationStatus" AS ENUM ('PENDING', 'IN_REVIEW', 'APPROVED', 'REJECTED');
CREATE TYPE "VerificationAssetType" AS ENUM ('ID_FRONT', 'ID_BACK', 'VEHICLE_PHOTO', 'VEHICLE_VIDEO');

CREATE TABLE "VerificationCase" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "status" "VerificationStatus" NOT NULL DEFAULT 'PENDING',
    "faceSessionId" TEXT,
    "faceConfidence" DOUBLE PRECISION,
    "consentAt" TIMESTAMP(3),
    "rejectionReason" TEXT,
    "reviewedAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "VerificationCase_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "VerificationAsset" (
    "id" TEXT NOT NULL,
    "caseId" TEXT NOT NULL,
    "type" "VerificationAssetType" NOT NULL,
    "s3Key" TEXT NOT NULL,
    "contentType" TEXT NOT NULL,
    "sizeBytes" INTEGER NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "VerificationAsset_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "VerificationCase_userId_key" ON "VerificationCase"("userId");
CREATE UNIQUE INDEX "VerificationCase_faceSessionId_key" ON "VerificationCase"("faceSessionId");
CREATE INDEX "VerificationCase_status_createdAt_idx" ON "VerificationCase"("status", "createdAt");
CREATE UNIQUE INDEX "VerificationAsset_s3Key_key" ON "VerificationAsset"("s3Key");
CREATE UNIQUE INDEX "VerificationAsset_caseId_type_key" ON "VerificationAsset"("caseId", "type");
CREATE INDEX "VerificationAsset_caseId_type_idx" ON "VerificationAsset"("caseId", "type");

ALTER TABLE "VerificationCase" ADD CONSTRAINT "VerificationCase_userId_fkey"
  FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "VerificationAsset" ADD CONSTRAINT "VerificationAsset_caseId_fkey"
  FOREIGN KEY ("caseId") REFERENCES "VerificationCase"("id") ON DELETE CASCADE ON UPDATE CASCADE;
