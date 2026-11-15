CREATE TABLE "RideChatMedia" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "uploaderUserId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "objectKey" TEXT NOT NULL UNIQUE,
  "contentType" TEXT NOT NULL,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE', 'AUDIO', 'VIDEO')),
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" > 0),
  "status" TEXT NOT NULL DEFAULT 'PENDING' CHECK ("status" IN ('PENDING', 'READY')),
  "createdAt" TEXT NOT NULL,
  "uploadedAt" TEXT
);
CREATE INDEX "RideChatMedia_service_status_idx"
  ON "RideChatMedia"("serviceId", "status");
CREATE INDEX "RideChatMedia_uploader_created_idx"
  ON "RideChatMedia"("uploaderUserId", "createdAt");

CREATE TABLE "RideChatMessage" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "senderUserId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "body" TEXT NOT NULL CHECK (length("body") BETWEEN 1 AND 2000),
  "kind" TEXT NOT NULL DEFAULT 'TEXT'
    CHECK ("kind" IN ('TEXT', 'IMAGE', 'AUDIO', 'VIDEO', 'LOCATION')),
  "mediaId" TEXT UNIQUE REFERENCES "RideChatMedia"("id") ON DELETE SET NULL,
  "locationLat" REAL,
  "locationLng" REAL,
  "createdAt" TEXT NOT NULL,
  "readAt" TEXT,
  CHECK (("locationLat" IS NULL AND "locationLng" IS NULL)
      OR ("locationLat" BETWEEN -90 AND 90 AND "locationLng" BETWEEN -180 AND 180))
);
CREATE INDEX "RideChatMessage_service_created_idx"
  ON "RideChatMessage"("serviceId", "createdAt");
CREATE INDEX "RideChatMessage_service_sender_read_idx"
  ON "RideChatMessage"("serviceId", "senderUserId", "readAt");

CREATE TABLE "RideChatPresence" (
  "serviceId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "lastSeenAt" TEXT NOT NULL,
  "isOnline" INTEGER NOT NULL DEFAULT 0 CHECK ("isOnline" IN (0, 1)),
  "typingUntil" TEXT,
  PRIMARY KEY ("serviceId", "userId")
);
CREATE INDEX "RideChatPresence_service_online_idx"
  ON "RideChatPresence"("serviceId", "isOnline", "lastSeenAt");
