ALTER TABLE "StorePromotion"
  ADD COLUMN "deletedAt" TEXT;

ALTER TABLE "StoreOrderItem"
  ADD COLUMN "promotionId" TEXT REFERENCES "StorePromotion"("id") ON DELETE SET NULL;

CREATE INDEX "StoreOrderItem_promotionId_idx"
  ON "StoreOrderItem"("promotionId");

CREATE TABLE "StorePromotionAnalyticsEvent" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "promotionId" TEXT NOT NULL
    REFERENCES "StorePromotion"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE CASCADE,
  "eventType" TEXT NOT NULL CHECK ("eventType" IN ('VIEW', 'CLICK')),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "StorePromotionAnalyticsEvent_promotionId_type_createdAt_idx"
  ON "StorePromotionAnalyticsEvent"("promotionId", "eventType", "createdAt");

CREATE INDEX "StorePromotionAnalyticsEvent_userId_createdAt_idx"
  ON "StorePromotionAnalyticsEvent"("userId", "createdAt");
