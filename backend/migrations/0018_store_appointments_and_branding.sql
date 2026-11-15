ALTER TABLE "Store"
  ADD COLUMN "brandColor" TEXT NOT NULL DEFAULT '#6426D6';

ALTER TABLE "Store"
  ADD COLUMN "logoImage" TEXT;

ALTER TABLE "StoreOrderItem"
  ADD COLUMN "originalUnitPriceCents" INTEGER;

CREATE TABLE "StoreAppointment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "slotId" TEXT NOT NULL,
  "serviceId" TEXT,
  "professionalId" TEXT,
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
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "StoreAppointment_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE,
  CONSTRAINT "StoreAppointment_userId_fkey"
    FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE,
  CONSTRAINT "StoreAppointment_slotId_fkey"
    FOREIGN KEY ("slotId") REFERENCES "StoreAvailabilitySlot"("id") ON DELETE RESTRICT,
  CONSTRAINT "StoreAppointment_serviceId_fkey"
    FOREIGN KEY ("serviceId") REFERENCES "StoreService"("id") ON DELETE SET NULL,
  CONSTRAINT "StoreAppointment_professionalId_fkey"
    FOREIGN KEY ("professionalId") REFERENCES "StoreProfessional"("id") ON DELETE SET NULL
);

CREATE INDEX "StoreAppointment_storeId_status_date_idx"
  ON "StoreAppointment"("storeId","status","date");
CREATE INDEX "StoreAppointment_userId_date_idx"
  ON "StoreAppointment"("userId","date");
CREATE UNIQUE INDEX "StoreAppointment_active_slot_key"
  ON "StoreAppointment"("slotId")
  WHERE "status" IN ('PENDING','CONFIRMED');

CREATE TABLE "StorePromotion" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL,
  "productId" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "discountType" TEXT NOT NULL,
  "discountValue" INTEGER NOT NULL,
  "startsAt" TEXT NOT NULL,
  "endsAt" TEXT NOT NULL,
  "active" BOOLEAN NOT NULL DEFAULT true,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "StorePromotion_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE,
  CONSTRAINT "StorePromotion_productId_fkey"
    FOREIGN KEY ("productId") REFERENCES "StoreProduct"("id") ON DELETE CASCADE
);

CREATE INDEX "StorePromotion_storeId_active_period_idx"
  ON "StorePromotion"("storeId","active","startsAt","endsAt");
CREATE INDEX "StorePromotion_productId_active_period_idx"
  ON "StorePromotion"("productId","active","startsAt","endsAt");

CREATE TABLE "StoreAnalyticsEvent" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL,
  "eventType" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "StoreAnalyticsEvent_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE
);

CREATE INDEX "StoreAnalyticsEvent_storeId_type_createdAt_idx"
  ON "StoreAnalyticsEvent"("storeId","eventType","createdAt");
