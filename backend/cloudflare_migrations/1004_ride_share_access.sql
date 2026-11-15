CREATE TABLE IF NOT EXISTS "RideShareAccess" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceRequestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "tokenHash" TEXT NOT NULL UNIQUE,
  "expiresAt" TEXT NOT NULL,
  "revokedAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "RideShareAccess_serviceRequestId_expiresAt_revokedAt_idx"
  ON "RideShareAccess"("serviceRequestId", "expiresAt", "revokedAt");
