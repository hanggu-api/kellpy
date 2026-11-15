ALTER TABLE "Store"
  ADD COLUMN "brandColor" TEXT NOT NULL DEFAULT '#6426D6';

ALTER TABLE "Store"
  ADD COLUMN "logoImage" TEXT;

ALTER TABLE "StoreOrderItem"
  ADD COLUMN "originalUnitPriceCents" INTEGER;

CREATE TABLE "StoreAppointment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE CASCADE,
  "slotId" TEXT NOT NULL
    REFERENCES "StoreAvailabilitySlot"("id") ON DELETE RESTRICT,
  "serviceId" TEXT
    REFERENCES "StoreService"("id") ON DELETE SET NULL,
  "professionalId" TEXT
    REFERENCES "StoreProfessional"("id") ON DELETE SET NULL,
  "status" TEXT NOT NULL DEFAULT 'PENDING',
  "date" TEXT NOT NULL,
  "startTime" TEXT NOT NULL,
  "endTime" TEXT NOT NULL,
  "serviceName" TEXT NOT NULL,
  "professionalName" TEXT,
  "priceCents" INTEGER NOT NULL DEFAULT 0,
  "durationMinutes" INTEGER NOT NULL DEFAULT 30,
  "customerNote" TEXT,
  "merchantNote" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "StoreAppointment_storeId_status_date_idx"
  ON "StoreAppointment"("storeId", "status", "date");
CREATE INDEX "StoreAppointment_userId_date_idx"
  ON "StoreAppointment"("userId", "date");
CREATE INDEX "StoreAppointment_slotId_idx"
  ON "StoreAppointment"("slotId");
CREATE UNIQUE INDEX "StoreAppointment_active_slot_key"
  ON "StoreAppointment"("slotId")
  WHERE "status" IN ('PENDING', 'CONFIRMED');

CREATE TABLE "StorePromotion" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE,
  "productId" TEXT NOT NULL
    REFERENCES "StoreProduct"("id") ON DELETE CASCADE,
  "name" TEXT NOT NULL,
  "discountType" TEXT NOT NULL,
  "discountValue" INTEGER NOT NULL,
  "startsAt" TEXT NOT NULL,
  "endsAt" TEXT NOT NULL,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "StorePromotion_storeId_active_period_idx"
  ON "StorePromotion"("storeId", "active", "startsAt", "endsAt");
CREATE INDEX "StorePromotion_productId_active_period_idx"
  ON "StorePromotion"("productId", "active", "startsAt", "endsAt");
