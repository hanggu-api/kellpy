ALTER TABLE "StoreProductComment"
  ADD COLUMN "parentId" TEXT REFERENCES "StoreProductComment"("id") ON DELETE CASCADE;

ALTER TABLE "StoreProductComment"
  ADD COLUMN "attachmentMediaType" TEXT
  CHECK ("attachmentMediaType" IS NULL OR "attachmentMediaType" IN ('IMAGE','VIDEO'));

ALTER TABLE "StoreProductComment"
  ADD COLUMN "attachmentContentType" TEXT;

ALTER TABLE "StoreProductComment"
  ADD COLUMN "attachmentObjectKey" TEXT;

ALTER TABLE "StoreProductComment"
  ADD COLUMN "attachmentSizeBytes" INTEGER
  CHECK ("attachmentSizeBytes" IS NULL OR "attachmentSizeBytes" > 0);

ALTER TABLE "StoreProductComment"
  ADD COLUMN "attachmentDurationMs" INTEGER
  CHECK ("attachmentDurationMs" IS NULL OR "attachmentDurationMs" > 0);

CREATE INDEX IF NOT EXISTS "StoreProductComment_parentId_createdAt_idx"
  ON "StoreProductComment" ("parentId", "createdAt");

CREATE TABLE IF NOT EXISTS "StoreProductCommentLike" (
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "commentId" TEXT NOT NULL REFERENCES "StoreProductComment"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("userId", "commentId")
);

CREATE INDEX IF NOT EXISTS "StoreProductCommentLike_commentId_createdAt_idx"
  ON "StoreProductCommentLike" ("commentId", "createdAt");

CREATE TABLE IF NOT EXISTS "StoreProductCommentMediaUpload" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "productId" TEXT NOT NULL REFERENCES "StoreProduct"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "objectKey" TEXT NOT NULL UNIQUE,
  "uploadId" TEXT NOT NULL,
  "mediaType" TEXT NOT NULL CHECK ("mediaType" IN ('IMAGE','VIDEO')),
  "contentType" TEXT NOT NULL,
  "expectedSizeBytes" INTEGER NOT NULL CHECK ("expectedSizeBytes" > 0),
  "durationMs" INTEGER,
  "attachedCommentId" TEXT UNIQUE,
  "status" TEXT NOT NULL DEFAULT 'OPEN'
    CHECK ("status" IN ('OPEN','COMPLETED','ATTACHED','CANCELLED')),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "expiresAt" TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS "StoreProductCommentMediaUpload_owner_status_idx"
  ON "StoreProductCommentMediaUpload" ("userId", "status", "expiresAt");

CREATE TABLE IF NOT EXISTS "StoreProductCommentMediaUploadPart" (
  "uploadSessionId" TEXT NOT NULL
    REFERENCES "StoreProductCommentMediaUpload"("id") ON DELETE CASCADE,
  "partNumber" INTEGER NOT NULL CHECK ("partNumber" > 0),
  "etag" TEXT NOT NULL,
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" > 0),
  PRIMARY KEY ("uploadSessionId", "partNumber")
);
