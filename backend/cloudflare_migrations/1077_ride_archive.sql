ALTER TABLE "ServiceRequest" ADD COLUMN "archivedAt" TEXT;
ALTER TABLE "ServiceRequest" ADD COLUMN "archivedById" TEXT;
ALTER TABLE "ServiceRequest" ADD COLUMN "archiveReason" TEXT;

CREATE INDEX IF NOT EXISTS "ServiceRequest_archivedAt_createdAt_idx"
  ON "ServiceRequest"("archivedAt","createdAt");
