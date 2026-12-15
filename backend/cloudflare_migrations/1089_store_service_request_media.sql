CREATE TABLE IF NOT EXISTS "StoreServiceRequestMedia" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "requestId" TEXT NOT NULL REFERENCES "StoreServiceRequest"("id") ON DELETE CASCADE,
  "uploaderId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE', 'VIDEO', 'AUDIO')),
  "contentType" TEXT NOT NULL,
  "objectKey" TEXT NOT NULL UNIQUE,
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" > 0),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "StoreServiceRequestMedia_request_created_idx"
  ON "StoreServiceRequestMedia"("requestId", "createdAt");
