ALTER TABLE "ServiceOffer"
ADD COLUMN "attempts" INTEGER NOT NULL DEFAULT 1,
ADD COLUMN "expiresAt" TIMESTAMP(3);

CREATE INDEX "ServiceOffer_status_expiresAt_idx"
ON "ServiceOffer"("status", "expiresAt");
