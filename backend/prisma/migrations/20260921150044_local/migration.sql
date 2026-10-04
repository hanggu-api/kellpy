/*
  Warnings:

  - You are about to drop the `FoodPlace` table. If the table is not empty, all the data it contains will be lost.
  - A unique constraint covering the columns `[providerId]` on the table `ProviderLocation` will be added. If there are existing duplicate values, this will fail.
  - Made the column `mainText` on table `GooglePlaceSuggestion` required. This step will fail if there are existing NULL values in that column.
  - Made the column `secondaryText` on table `GooglePlaceSuggestion` required. This step will fail if there are existing NULL values in that column.
  - Made the column `distanceMeters` on table `GooglePlaceSuggestion` required. This step will fail if there are existing NULL values in that column.

*/
-- DropForeignKey
ALTER TABLE "ProviderService" DROP CONSTRAINT "ProviderService_providerId_fkey";

-- DropForeignKey
ALTER TABLE "Review" DROP CONSTRAINT "Review_providerId_fkey";

-- DropIndex
DROP INDEX "GooglePlaceDetail_placeId_idx";

-- DropIndex
DROP INDEX "GooglePlaceSuggestion_createdAt_idx";

-- DropIndex
DROP INDEX "ServiceOffer_status_expiresAt_idx";

-- AlterTable
ALTER TABLE "GooglePlaceDetail" ADD COLUMN     "lat" DOUBLE PRECISION,
ADD COLUMN     "lng" DOUBLE PRECISION,
ALTER COLUMN "name" DROP NOT NULL,
ALTER COLUMN "types" DROP NOT NULL,
ALTER COLUMN "types" DROP DEFAULT,
ALTER COLUMN "updatedAt" SET DEFAULT CURRENT_TIMESTAMP;

-- AlterTable
ALTER TABLE "GooglePlaceSuggestion" ALTER COLUMN "mainText" SET NOT NULL,
ALTER COLUMN "secondaryText" SET NOT NULL,
ALTER COLUMN "distanceMeters" SET NOT NULL,
ALTER COLUMN "distanceMeters" SET DEFAULT 0,
ALTER COLUMN "types" DROP DEFAULT,
ALTER COLUMN "structuredFormatting" DROP DEFAULT,
ALTER COLUMN "updatedAt" SET DEFAULT CURRENT_TIMESTAMP;

-- AlterTable
ALTER TABLE "VerificationAsset" ALTER COLUMN "updatedAt" DROP DEFAULT;

-- DropTable
DROP TABLE "FoodPlace";

-- CreateTable
CREATE TABLE "SystemSetting" (
    "id" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "value" TEXT NOT NULL,
    "description" TEXT,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "SystemSetting_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "SystemSetting_key_key" ON "SystemSetting"("key");

-- CreateIndex
CREATE UNIQUE INDEX "ProviderLocation_providerId_key" ON "ProviderLocation"("providerId");

-- AddForeignKey
ALTER TABLE "ProviderService" ADD CONSTRAINT "ProviderService_providerId_fkey" FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "Review" ADD CONSTRAINT "Review_providerId_fkey" FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- RenameIndex
ALTER INDEX "GooglePlaceSuggestion_placeId_idx" RENAME TO "GooglePlaceSuggestion_predictionPlaceId_idx";
