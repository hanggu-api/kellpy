CREATE INDEX IF NOT EXISTS "ProviderLocation_updatedAt_idx"
  ON "ProviderLocation"("updatedAt");

CREATE INDEX IF NOT EXISTS "ServiceRequest_status_expiresAt_idx"
  ON "ServiceRequest"("status", "expiresAt");

CREATE INDEX IF NOT EXISTS "ServiceOffer_status_expiresAt_idx"
  ON "ServiceOffer"("status", "expiresAt");
