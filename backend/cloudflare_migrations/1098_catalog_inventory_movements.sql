CREATE TABLE IF NOT EXISTS "CatalogInventoryMovement" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "offerId" TEXT NOT NULL REFERENCES "CatalogOffer"("id") ON DELETE CASCADE,
  "locationKey" TEXT NOT NULL DEFAULT 'default',
  "movementType" TEXT NOT NULL,
  "quantityDelta" INTEGER NOT NULL,
  "quantityBefore" INTEGER NOT NULL CHECK ("quantityBefore" >= 0),
  "quantityAfter" INTEGER NOT NULL CHECK ("quantityAfter" >= 0),
  "reservedBefore" INTEGER NOT NULL DEFAULT 0 CHECK ("reservedBefore" >= 0),
  "reservedAfter" INTEGER NOT NULL DEFAULT 0 CHECK ("reservedAfter" >= 0),
  "reason" TEXT,
  "actorId" TEXT,
  "referenceType" TEXT,
  "referenceId" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "CatalogInventoryMovement_offer_created_idx"
  ON "CatalogInventoryMovement"("offerId", "createdAt" DESC);
CREATE INDEX IF NOT EXISTS "CatalogInventoryMovement_reference_idx"
  ON "CatalogInventoryMovement"("referenceType", "referenceId");
