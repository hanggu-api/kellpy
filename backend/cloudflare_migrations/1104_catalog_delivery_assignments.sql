CREATE TABLE IF NOT EXISTS "CatalogDeliveryAssignment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "orderId" TEXT NOT NULL REFERENCES "CatalogOrder"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "courierId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "status" TEXT NOT NULL DEFAULT 'OFFERED',
  "offerExpiresAt" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("orderId", "courierId")
);
CREATE INDEX IF NOT EXISTS "CatalogDeliveryAssignment_courier_status_idx" ON "CatalogDeliveryAssignment"("courierId","status","offerExpiresAt");
CREATE UNIQUE INDEX IF NOT EXISTS "CatalogDeliveryAssignment_active_order_idx" ON "CatalogDeliveryAssignment"("orderId") WHERE "status" IN ('ASSIGNED','PICKED_UP');
