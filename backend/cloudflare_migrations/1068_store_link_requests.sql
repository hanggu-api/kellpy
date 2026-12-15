CREATE TABLE IF NOT EXISTS "StoreLinkRequest" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "storeName" TEXT NOT NULL,
  "storeAddress" TEXT NOT NULL,
  "storePhone" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("status" IN ('PENDING', 'APPROVED', 'REJECTED')),
  "approvedStoreId" TEXT REFERENCES "ImportedPlace"("id") ON DELETE SET NULL,
  "reviewReason" TEXT,
  "reviewedBy" TEXT REFERENCES "User"("id") ON DELETE SET NULL,
  "reviewedAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE UNIQUE INDEX IF NOT EXISTS "StoreLinkRequest_one_pending_per_user_idx"
  ON "StoreLinkRequest"("userId")
  WHERE "status" = 'PENDING';

CREATE INDEX IF NOT EXISTS "StoreLinkRequest_status_createdAt_idx"
  ON "StoreLinkRequest"("status", "createdAt");
