ALTER TABLE "CatalogOrder" ADD COLUMN "idempotencyKey" TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS "CatalogOrder_user_idempotency_idx"
  ON "CatalogOrder"("userId", "idempotencyKey") WHERE "idempotencyKey" IS NOT NULL;
