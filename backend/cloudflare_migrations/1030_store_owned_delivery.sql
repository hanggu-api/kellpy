ALTER TABLE "StoreDeliveryQuote"
  ADD COLUMN "destinationLat" REAL;

ALTER TABLE "StoreDeliveryQuote"
  ADD COLUMN "destinationLng" REAL;

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryDestinationLat" REAL;

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryDestinationLng" REAL;

ALTER TABLE "StoreOrder"
  ADD COLUMN "courierFeeCents" INTEGER
    CHECK ("courierFeeCents" IS NULL OR "courierFeeCents" >= 0);

ALTER TABLE "StoreOrder"
  ADD COLUMN "pickupPinHash" TEXT;

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryPinHash" TEXT;

ALTER TABLE "StoreOrder"
  ADD COLUMN "pickupPinAttempts" INTEGER NOT NULL DEFAULT 0
    CHECK ("pickupPinAttempts" >= 0);

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryPinAttempts" INTEGER NOT NULL DEFAULT 0
    CHECK ("deliveryPinAttempts" >= 0);

CREATE TABLE "StoreDeliveryCourier" (
  "userId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "User"("id") ON DELETE CASCADE,
  "available" INTEGER NOT NULL DEFAULT 0 CHECK ("available" IN (0, 1)),
  "createdAt" TEXT NOT NULL
);

CREATE TABLE "StoreDeliveryInvitation" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "courierId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "invitedBy" TEXT NOT NULL REFERENCES "User"("id") ON DELETE RESTRICT,
  "status" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("status" IN ('PENDING', 'ACCEPTED', 'DECLINED', 'REVOKED')),
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("storeId", "courierId")
);

CREATE INDEX "StoreDeliveryInvitation_courier_status_idx"
  ON "StoreDeliveryInvitation"("courierId", "status");

CREATE TABLE "StoreDeliveryAssignment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "orderId" TEXT NOT NULL REFERENCES "StoreOrder"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "courierId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "status" TEXT NOT NULL DEFAULT 'OFFERED'
    CHECK ("status" IN ('OFFERED', 'ASSIGNED', 'PICKED_UP', 'DELIVERED', 'RELEASED', 'EXPIRED')),
  "offerExpiresAt" TEXT NOT NULL,
  "proximityNotifiedAt" TEXT,
  "settlementMethod" TEXT
    CHECK ("settlementMethod" IS NULL OR "settlementMethod" IN ('CASH', 'PIX')),
  "settlementStatus" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("settlementStatus" IN ('PENDING', 'PAID')),
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("orderId", "courierId")
);

CREATE INDEX "StoreDeliveryAssignment_courier_status_idx"
  ON "StoreDeliveryAssignment"("courierId", "status", "offerExpiresAt");

CREATE INDEX "StoreDeliveryAssignment_order_status_idx"
  ON "StoreDeliveryAssignment"("orderId", "status");

CREATE UNIQUE INDEX "StoreDeliveryAssignment_one_active_per_order"
  ON "StoreDeliveryAssignment"("orderId")
  WHERE "status" IN ('ASSIGNED', 'PICKED_UP');

CREATE TABLE "StoreDeliveryCourierLocation" (
  "courierId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "User"("id") ON DELETE CASCADE,
  "lat" REAL NOT NULL CHECK ("lat" BETWEEN -90 AND 90),
  "lng" REAL NOT NULL CHECK ("lng" BETWEEN -180 AND 180),
  "updatedAt" TEXT NOT NULL
);
