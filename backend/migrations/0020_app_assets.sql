CREATE TABLE "AppAsset" (
  "key" TEXT NOT NULL PRIMARY KEY,
  "objectKey" TEXT NOT NULL UNIQUE,
  "contentType" TEXT NOT NULL,
  "sizeBytes" INTEGER NOT NULL DEFAULT 0,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "AppAsset_updatedAt_idx" ON "AppAsset"("updatedAt");