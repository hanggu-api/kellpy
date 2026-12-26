ALTER TABLE "CatalogOrder" ADD COLUMN "deliveryMethod" TEXT NOT NULL DEFAULT 'DELIVERY';
ALTER TABLE "CatalogOrder" ADD COLUMN "deliveryAddress" TEXT;
ALTER TABLE "CatalogOrder" ADD COLUMN "deliveryStatus" TEXT NOT NULL DEFAULT 'PENDING_ASSIGNMENT';
ALTER TABLE "CatalogOrder" ADD COLUMN "paymentStatus" TEXT NOT NULL DEFAULT 'PENDING';
ALTER TABLE "CatalogOrder" ADD COLUMN "deliveryDriverId" TEXT;

CREATE INDEX IF NOT EXISTS "CatalogOrder_delivery_status_idx"
  ON "CatalogOrder"("deliveryStatus", "createdAt");
