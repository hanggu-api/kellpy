ALTER TABLE "StorePromotion"
ADD COLUMN "deletedAt" TIMESTAMP(3);

ALTER TABLE "StoreOrderItem"
ADD COLUMN "promotionId" TEXT;

ALTER TABLE "StoreOrderItem"
ADD CONSTRAINT "StoreOrderItem_promotionId_fkey"
FOREIGN KEY ("promotionId") REFERENCES "StorePromotion"("id")
ON DELETE SET NULL ON UPDATE CASCADE;

CREATE INDEX "StoreOrderItem_promotionId_idx"
ON "StoreOrderItem"("promotionId");

CREATE TABLE "StorePromotionAnalyticsEvent" (
    "id" TEXT NOT NULL,
    "promotionId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "eventType" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "StorePromotionAnalyticsEvent_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "StorePromotionAnalyticsEvent_promotionId_fkey"
      FOREIGN KEY ("promotionId") REFERENCES "StorePromotion"("id")
      ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "StorePromotionAnalyticsEvent_userId_fkey"
      FOREIGN KEY ("userId") REFERENCES "User"("id")
      ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE INDEX "StorePromotionAnalyticsEvent_promotionId_eventType_createdAt_idx"
ON "StorePromotionAnalyticsEvent"("promotionId", "eventType", "createdAt");

CREATE INDEX "StorePromotionAnalyticsEvent_userId_createdAt_idx"
ON "StorePromotionAnalyticsEvent"("userId", "createdAt");
