ALTER TABLE "Review"
  ALTER COLUMN "providerId" DROP NOT NULL,
  ADD COLUMN "targetUserId" TEXT;

ALTER TABLE "Review"
  ADD CONSTRAINT "Review_targetUserId_fkey"
  FOREIGN KEY ("targetUserId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;

CREATE INDEX "Review_targetUserId_idx" ON "Review"("targetUserId");