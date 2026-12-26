CREATE TABLE IF NOT EXISTS "CatalogInventoryReservation" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "offerId" TEXT NOT NULL REFERENCES "CatalogOffer"("id") ON DELETE CASCADE,
  "locationKey" TEXT NOT NULL DEFAULT 'default',
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "quantity" INTEGER NOT NULL CHECK ("quantity" > 0),
  "status" TEXT NOT NULL DEFAULT 'ACTIVE',
  "expiresAt" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "CatalogInventoryReservation_offer_status_idx"
  ON "CatalogInventoryReservation"("offerId", "status", "expiresAt");
CREATE INDEX IF NOT EXISTS "CatalogInventoryReservation_user_status_idx"
  ON "CatalogInventoryReservation"("userId", "status", "expiresAt");
