ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryMethod" TEXT NOT NULL DEFAULT 'PICKUP'
    CHECK ("deliveryMethod" IN ('DELIVERY', 'PICKUP'));

ALTER TABLE "StoreOrder"
  ADD COLUMN "deliveryAddress" TEXT;

ALTER TABLE "StoreOrder"
  ADD COLUMN "idempotencyKey" TEXT;

CREATE UNIQUE INDEX "StoreOrder_userId_idempotencyKey_key"
  ON "StoreOrder"("userId", "idempotencyKey");
