CREATE TABLE IF NOT EXISTS "ServiceRequestMedia" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "requestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "uploaderId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE', 'VIDEO', 'AUDIO')),
  "contentType" TEXT NOT NULL,
  "objectKey" TEXT NOT NULL UNIQUE,
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" > 0),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ServiceRequestMedia_request_created_idx"
  ON "ServiceRequestMedia"("requestId", "createdAt");
