ALTER TABLE "Store"
  ADD COLUMN "deliveryFeeMode" TEXT NOT NULL DEFAULT 'FIXED'
    CHECK ("deliveryFeeMode" IN ('FIXED', 'ABSORB_UP_TO_DISTANCE'));

ALTER TABLE "Store"
  ADD COLUMN "deliveryFreeDistanceMeters" INTEGER NOT NULL DEFAULT 0
    CHECK ("deliveryFreeDistanceMeters" >= 0);

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryDistanceMeters" INTEGER
    CHECK ("deliveryDistanceMeters" IS NULL OR "deliveryDistanceMeters" >= 0);

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryDurationSeconds" INTEGER
    CHECK ("deliveryDurationSeconds" IS NULL OR "deliveryDurationSeconds" >= 0);

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryFeeMode" TEXT
    CHECK ("deliveryFeeMode" IS NULL OR "deliveryFeeMode" IN ('FIXED', 'ABSORB_UP_TO_DISTANCE'));

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryPricePerKmCents" INTEGER
    CHECK ("deliveryPricePerKmCents" IS NULL OR "deliveryPricePerKmCents" > 0);

CREATE TABLE "StoreDeliveryPlatformConfig" (
  "id" TEXT NOT NULL PRIMARY KEY CHECK ("id" = 'default'),
  "pricePerKmCents" INTEGER NOT NULL CHECK ("pricePerKmCents" > 0),
  "maxFeeCents" INTEGER NOT NULL CHECK ("maxFeeCents" > 0),
  "updatedBy" TEXT NOT NULL REFERENCES "User"("id") ON DELETE RESTRICT,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE "StoreDeliveryQuote" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "deliveryAddress" TEXT NOT NULL,
  "deliveryDistanceMeters" INTEGER
    CHECK ("deliveryDistanceMeters" IS NULL OR "deliveryDistanceMeters" >= 0),
  "deliveryDurationSeconds" INTEGER
    CHECK ("deliveryDurationSeconds" IS NULL OR "deliveryDurationSeconds" >= 0),
  "deliveryFeeMode" TEXT NOT NULL
    CHECK ("deliveryFeeMode" IN ('FIXED', 'ABSORB_UP_TO_DISTANCE')),
  "pricePerKmCents" INTEGER
    CHECK ("pricePerKmCents" IS NULL OR "pricePerKmCents" > 0),
  "maxFeeCents" INTEGER
    CHECK ("maxFeeCents" IS NULL OR "maxFeeCents" > 0),
  "deliveryFeeCents" INTEGER NOT NULL CHECK ("deliveryFeeCents" >= 0),
  "expiresAt" TEXT NOT NULL,
  "usedAt" TEXT,
  "createdAt" TEXT NOT NULL
);

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryQuoteId" TEXT
    REFERENCES "StoreDeliveryQuote"("id") ON DELETE SET NULL;

CREATE UNIQUE INDEX "StoreOrder_deliveryQuoteId_key"
  ON "StoreOrder"("deliveryQuoteId");

CREATE INDEX "StoreDeliveryQuote_user_store_expires_idx"
  ON "StoreDeliveryQuote"("userId", "storeId", "expiresAt");
