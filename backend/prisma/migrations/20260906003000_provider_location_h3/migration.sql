ALTER TABLE "ProviderLocation" ADD COLUMN "h3Cell" TEXT;

CREATE INDEX "ProviderLocation_h3Cell_idx" ON "ProviderLocation"("h3Cell");