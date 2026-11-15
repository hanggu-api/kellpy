CREATE TABLE "DriverNetworkMedia" (
    "id" TEXT NOT NULL,
    "uploaderProviderId" TEXT NOT NULL,
    "objectKey" TEXT NOT NULL,
    "contentType" TEXT NOT NULL,
    "mediaType" TEXT NOT NULL,
    "sizeBytes" INTEGER NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'PENDING',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "uploadedAt" TIMESTAMP(3),
    CONSTRAINT "DriverNetworkMedia_pkey" PRIMARY KEY ("id")
);

ALTER TABLE "DriverMessage"
ADD COLUMN "kind" TEXT NOT NULL DEFAULT 'TEXT',
ADD COLUMN "mediaId" TEXT,
ADD COLUMN "locationLat" DOUBLE PRECISION,
ADD COLUMN "locationLng" DOUBLE PRECISION;

CREATE TABLE "DriverGroup" (
    "id" TEXT NOT NULL,
    "ownerProviderId" TEXT NOT NULL,
    "name" VARCHAR(80) NOT NULL,
    "description" VARCHAR(500),
    "isPrivate" BOOLEAN NOT NULL DEFAULT false,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "DriverGroup_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverGroupMember" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "role" TEXT NOT NULL DEFAULT 'MEMBER',
    "joinedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "DriverGroupMember_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverGroupInvite" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "invitedByProviderId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "DriverGroupInvite_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverGroupMessage" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "senderProviderId" TEXT NOT NULL,
    "body" VARCHAR(2000) NOT NULL,
    "kind" TEXT NOT NULL DEFAULT 'TEXT',
    "mediaId" TEXT,
    "locationLat" DOUBLE PRECISION,
    "locationLng" DOUBLE PRECISION,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "DriverGroupMessage_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverPost" (
    "id" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "text" VARCHAR(2000),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "DriverPost_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverPostPhoto" (
    "id" TEXT NOT NULL,
    "postId" TEXT NOT NULL,
    "mediaId" TEXT NOT NULL,
    "position" INTEGER NOT NULL DEFAULT 0,
    CONSTRAINT "DriverPostPhoto_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverPostLike" (
    "id" TEXT NOT NULL,
    "postId" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "DriverPostLike_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverPostComment" (
    "id" TEXT NOT NULL,
    "postId" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "body" VARCHAR(1000) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "DriverPostComment_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "DriverNetworkMedia_objectKey_key" ON "DriverNetworkMedia"("objectKey");
CREATE INDEX "DriverNetworkMedia_uploaderProviderId_createdAt_idx" ON "DriverNetworkMedia"("uploaderProviderId", "createdAt");
CREATE INDEX "DriverNetworkMedia_status_createdAt_idx" ON "DriverNetworkMedia"("status", "createdAt");
CREATE INDEX "DriverGroup_isPrivate_updatedAt_idx" ON "DriverGroup"("isPrivate", "updatedAt");
CREATE INDEX "DriverGroup_ownerProviderId_updatedAt_idx" ON "DriverGroup"("ownerProviderId", "updatedAt");
CREATE UNIQUE INDEX "DriverGroupMember_groupId_providerId_key" ON "DriverGroupMember"("groupId", "providerId");
CREATE INDEX "DriverGroupMember_providerId_joinedAt_idx" ON "DriverGroupMember"("providerId", "joinedAt");
CREATE UNIQUE INDEX "DriverGroupInvite_groupId_providerId_key" ON "DriverGroupInvite"("groupId", "providerId");
CREATE INDEX "DriverGroupInvite_providerId_createdAt_idx" ON "DriverGroupInvite"("providerId", "createdAt");
CREATE INDEX "DriverGroupMessage_groupId_createdAt_idx" ON "DriverGroupMessage"("groupId", "createdAt");
CREATE INDEX "DriverPost_createdAt_idx" ON "DriverPost"("createdAt");
CREATE INDEX "DriverPost_providerId_createdAt_idx" ON "DriverPost"("providerId", "createdAt");
CREATE UNIQUE INDEX "DriverPostPhoto_mediaId_key" ON "DriverPostPhoto"("mediaId");
CREATE UNIQUE INDEX "DriverPostPhoto_postId_position_key" ON "DriverPostPhoto"("postId", "position");
CREATE UNIQUE INDEX "DriverPostLike_postId_providerId_key" ON "DriverPostLike"("postId", "providerId");
CREATE INDEX "DriverPostLike_providerId_createdAt_idx" ON "DriverPostLike"("providerId", "createdAt");
CREATE INDEX "DriverPostComment_postId_createdAt_idx" ON "DriverPostComment"("postId", "createdAt");

ALTER TABLE "DriverNetworkMedia" ADD CONSTRAINT "DriverNetworkMedia_uploaderProviderId_fkey"
FOREIGN KEY ("uploaderProviderId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverMessage" ADD CONSTRAINT "DriverMessage_mediaId_fkey"
FOREIGN KEY ("mediaId") REFERENCES "DriverNetworkMedia"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "DriverGroup" ADD CONSTRAINT "DriverGroup_ownerProviderId_fkey"
FOREIGN KEY ("ownerProviderId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverGroupMember" ADD CONSTRAINT "DriverGroupMember_groupId_fkey"
FOREIGN KEY ("groupId") REFERENCES "DriverGroup"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverGroupMember" ADD CONSTRAINT "DriverGroupMember_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverGroupInvite" ADD CONSTRAINT "DriverGroupInvite_groupId_fkey"
FOREIGN KEY ("groupId") REFERENCES "DriverGroup"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverGroupInvite" ADD CONSTRAINT "DriverGroupInvite_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverGroupInvite" ADD CONSTRAINT "DriverGroupInvite_invitedByProviderId_fkey"
FOREIGN KEY ("invitedByProviderId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverGroupMessage" ADD CONSTRAINT "DriverGroupMessage_groupId_fkey"
FOREIGN KEY ("groupId") REFERENCES "DriverGroup"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverGroupMessage" ADD CONSTRAINT "DriverGroupMessage_senderProviderId_fkey"
FOREIGN KEY ("senderProviderId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverGroupMessage" ADD CONSTRAINT "DriverGroupMessage_mediaId_fkey"
FOREIGN KEY ("mediaId") REFERENCES "DriverNetworkMedia"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "DriverPost" ADD CONSTRAINT "DriverPost_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverPostPhoto" ADD CONSTRAINT "DriverPostPhoto_postId_fkey"
FOREIGN KEY ("postId") REFERENCES "DriverPost"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverPostPhoto" ADD CONSTRAINT "DriverPostPhoto_mediaId_fkey"
FOREIGN KEY ("mediaId") REFERENCES "DriverNetworkMedia"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverPostLike" ADD CONSTRAINT "DriverPostLike_postId_fkey"
FOREIGN KEY ("postId") REFERENCES "DriverPost"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverPostLike" ADD CONSTRAINT "DriverPostLike_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverPostComment" ADD CONSTRAINT "DriverPostComment_postId_fkey"
FOREIGN KEY ("postId") REFERENCES "DriverPost"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverPostComment" ADD CONSTRAINT "DriverPostComment_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
