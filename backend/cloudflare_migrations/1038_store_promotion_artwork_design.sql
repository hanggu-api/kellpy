ALTER TABLE "StorePromotion"
  ADD COLUMN "artworkTemplateId" TEXT NOT NULL DEFAULT 'split-editorial';
ALTER TABLE "StorePromotion"
  ADD COLUMN "artworkBackgroundColor" TEXT NOT NULL DEFAULT '#FFFFFF';
ALTER TABLE "StorePromotion"
  ADD COLUMN "artworkTextColor" TEXT NOT NULL DEFAULT '#241B31';
ALTER TABLE "StorePromotion"
  ADD COLUMN "artworkAccentColor" TEXT NOT NULL DEFAULT '#6426D6';
ALTER TABLE "StorePromotion"
  ADD COLUMN "artworkDiscountColor" TEXT NOT NULL DEFAULT '#188038';
ALTER TABLE "StorePromotion"
  ADD COLUMN "artworkButtonColor" TEXT NOT NULL DEFAULT '#D93025';
ALTER TABLE "StorePromotion"
  ADD COLUMN "artworkOfferColor" TEXT NOT NULL DEFAULT '#FFD54F';
