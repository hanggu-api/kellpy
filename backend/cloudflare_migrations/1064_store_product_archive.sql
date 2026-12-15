ALTER TABLE "StoreProduct"
ADD COLUMN "archivedAt" TEXT;

CREATE INDEX "StoreProduct_storeId_archivedAt_active_idx"
ON "StoreProduct"("storeId", "archivedAt", "active");
