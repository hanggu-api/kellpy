PRAGMA defer_foreign_keys = ON;

CREATE TABLE "RideChatMedia_next" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "uploaderUserId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "objectKey" TEXT NOT NULL UNIQUE,
  "contentType" TEXT NOT NULL,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE', 'AUDIO', 'VIDEO', 'DOCUMENT')),
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" > 0),
  "status" TEXT NOT NULL DEFAULT 'PENDING' CHECK ("status" IN ('PENDING', 'READY')),
  "createdAt" TEXT NOT NULL,
  "uploadedAt" TEXT
);
INSERT INTO "RideChatMedia_next"
  SELECT * FROM "RideChatMedia";

CREATE TABLE "RideChatMessage_next" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "senderUserId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "body" TEXT NOT NULL CHECK (length("body") BETWEEN 1 AND 2000),
  "kind" TEXT NOT NULL DEFAULT 'TEXT'
    CHECK ("kind" IN ('TEXT', 'IMAGE', 'AUDIO', 'VIDEO', 'DOCUMENT', 'LOCATION')),
  "mediaId" TEXT UNIQUE REFERENCES "RideChatMedia_next"("id") ON DELETE SET NULL,
  "locationLat" REAL,
  "locationLng" REAL,
  "createdAt" TEXT NOT NULL,
  "readAt" TEXT,
  "automatedEvent" TEXT,
  CHECK (("locationLat" IS NULL AND "locationLng" IS NULL)
      OR ("locationLat" BETWEEN -90 AND 90 AND "locationLng" BETWEEN -180 AND 180))
);
INSERT INTO "RideChatMessage_next"
  SELECT "id","serviceId","senderUserId","body","kind","mediaId","locationLat","locationLng","createdAt","readAt","automatedEvent"
  FROM "RideChatMessage";
DROP TABLE "RideChatMessage";
DROP TABLE "RideChatMedia";
ALTER TABLE "RideChatMedia_next" RENAME TO "RideChatMedia";
ALTER TABLE "RideChatMessage_next" RENAME TO "RideChatMessage";
CREATE INDEX "RideChatMedia_service_status_idx"
  ON "RideChatMedia"("serviceId", "status");
CREATE INDEX "RideChatMedia_uploader_created_idx"
  ON "RideChatMedia"("uploaderUserId", "createdAt");
CREATE INDEX "RideChatMessage_service_created_idx"
  ON "RideChatMessage"("serviceId", "createdAt");
CREATE INDEX "RideChatMessage_service_sender_read_idx"
  ON "RideChatMessage"("serviceId", "senderUserId", "readAt");
CREATE UNIQUE INDEX "RideChatMessage_service_automated_event_idx"
  ON "RideChatMessage"("serviceId", "automatedEvent")
  WHERE "automatedEvent" IS NOT NULL;

CREATE TABLE "DriverNetworkMedia_next" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "uploaderProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "objectKey" TEXT NOT NULL UNIQUE,
  "contentType" TEXT NOT NULL,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE', 'AUDIO', 'VIDEO', 'DOCUMENT')),
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" > 0),
  "status" TEXT NOT NULL DEFAULT 'PENDING' CHECK ("status" IN ('PENDING', 'READY')),
  "createdAt" TEXT NOT NULL,
  "uploadedAt" TEXT
);
INSERT INTO "DriverNetworkMedia_next"
  SELECT * FROM "DriverNetworkMedia";
DROP TABLE "DriverNetworkMedia";
ALTER TABLE "DriverNetworkMedia_next" RENAME TO "DriverNetworkMedia";
CREATE INDEX "DriverNetworkMedia_uploader_created_idx"
  ON "DriverNetworkMedia"("uploaderProviderId", "createdAt");
CREATE INDEX "DriverNetworkMedia_status_created_idx"
  ON "DriverNetworkMedia"("status", "createdAt");
