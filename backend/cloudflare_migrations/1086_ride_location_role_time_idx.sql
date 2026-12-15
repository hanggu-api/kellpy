-- Keeps historical route reads selective after the hot GPS path moved to the
-- Durable Object. This migration is additive and safe to re-run.
CREATE INDEX IF NOT EXISTS "RideLocation_serviceRequestId_role_capturedAt_idx"
  ON "RideLocation"("serviceRequestId", "role", "capturedAt");

