CREATE TABLE "DriverNetworkMedia" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "uploaderProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "objectKey" TEXT NOT NULL UNIQUE,
  "contentType" TEXT NOT NULL,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE', 'AUDIO', 'VIDEO')),
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" > 0),
  "status" TEXT NOT NULL DEFAULT 'PENDING' CHECK ("status" IN ('PENDING', 'READY')),
  "createdAt" TEXT NOT NULL,
  "uploadedAt" TEXT
);
CREATE INDEX "DriverNetworkMedia_uploader_created_idx"
  ON "DriverNetworkMedia"("uploaderProviderId", "createdAt");
CREATE INDEX "DriverNetworkMedia_status_created_idx"
  ON "DriverNetworkMedia"("status", "createdAt");

ALTER TABLE "DriverMessage" ADD COLUMN "kind" TEXT NOT NULL DEFAULT 'TEXT';
ALTER TABLE "DriverMessage" ADD COLUMN "mediaId" TEXT REFERENCES "DriverNetworkMedia"("id") ON DELETE SET NULL;
ALTER TABLE "DriverMessage" ADD COLUMN "locationLat" REAL;
ALTER TABLE "DriverMessage" ADD COLUMN "locationLng" REAL;

CREATE TABLE "DriverGroup" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "ownerProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "name" TEXT NOT NULL CHECK (length("name") BETWEEN 2 AND 80),
  "description" TEXT CHECK ("description" IS NULL OR length("description") <= 500),
  "isPrivate" INTEGER NOT NULL DEFAULT 0 CHECK ("isPrivate" IN (0, 1)),
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);
CREATE INDEX "DriverGroup_visibility_updated_idx"
  ON "DriverGroup"("isPrivate", "updatedAt");
CREATE INDEX "DriverGroup_owner_updated_idx"
  ON "DriverGroup"("ownerProviderId", "updatedAt");

CREATE TABLE "DriverGroupMember" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "groupId" TEXT NOT NULL REFERENCES "DriverGroup"("id") ON DELETE CASCADE,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "role" TEXT NOT NULL DEFAULT 'MEMBER' CHECK ("role" IN ('OWNER', 'MEMBER')),
  "joinedAt" TEXT NOT NULL,
  UNIQUE ("groupId", "providerId")
);
CREATE INDEX "DriverGroupMember_provider_joined_idx"
  ON "DriverGroupMember"("providerId", "joinedAt");

CREATE TABLE "DriverGroupInvite" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "groupId" TEXT NOT NULL REFERENCES "DriverGroup"("id") ON DELETE CASCADE,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "invitedByProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL,
  UNIQUE ("groupId", "providerId")
);
CREATE INDEX "DriverGroupInvite_provider_created_idx"
  ON "DriverGroupInvite"("providerId", "createdAt");

CREATE TABLE "DriverGroupMessage" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "groupId" TEXT NOT NULL REFERENCES "DriverGroup"("id") ON DELETE CASCADE,
  "senderProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "body" TEXT NOT NULL CHECK (length("body") BETWEEN 1 AND 2000),
  "kind" TEXT NOT NULL DEFAULT 'TEXT' CHECK ("kind" IN ('TEXT', 'AUDIO', 'VIDEO', 'LOCATION')),
  "mediaId" TEXT REFERENCES "DriverNetworkMedia"("id") ON DELETE SET NULL,
  "locationLat" REAL,
  "locationLng" REAL,
  "createdAt" TEXT NOT NULL,
  CHECK (("locationLat" IS NULL AND "locationLng" IS NULL)
      OR ("locationLat" BETWEEN -90 AND 90 AND "locationLng" BETWEEN -180 AND 180))
);
CREATE INDEX "DriverGroupMessage_group_created_idx"
  ON "DriverGroupMessage"("groupId", "createdAt");

CREATE TABLE "DriverPost" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "text" TEXT CHECK ("text" IS NULL OR length("text") <= 2000),
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);
CREATE INDEX "DriverPost_created_idx" ON "DriverPost"("createdAt");
CREATE INDEX "DriverPost_provider_created_idx" ON "DriverPost"("providerId", "createdAt");

CREATE TABLE "DriverPostPhoto" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "postId" TEXT NOT NULL REFERENCES "DriverPost"("id") ON DELETE CASCADE,
  "mediaId" TEXT NOT NULL UNIQUE REFERENCES "DriverNetworkMedia"("id") ON DELETE CASCADE,
  "position" INTEGER NOT NULL DEFAULT 0,
  UNIQUE ("postId", "position")
);

CREATE TABLE "DriverPostLike" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "postId" TEXT NOT NULL REFERENCES "DriverPost"("id") ON DELETE CASCADE,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL,
  UNIQUE ("postId", "providerId")
);
CREATE INDEX "DriverPostLike_provider_created_idx"
  ON "DriverPostLike"("providerId", "createdAt");

CREATE TABLE "DriverPostComment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "postId" TEXT NOT NULL REFERENCES "DriverPost"("id") ON DELETE CASCADE,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "body" TEXT NOT NULL CHECK (length("body") BETWEEN 1 AND 1000),
  "createdAt" TEXT NOT NULL
);
CREATE INDEX "DriverPostComment_post_created_idx"
  ON "DriverPostComment"("postId", "createdAt");
