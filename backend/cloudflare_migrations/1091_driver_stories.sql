CREATE TABLE "DriverStory" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "type" TEXT NOT NULL CHECK ("type" IN ('TEXT', 'IMAGE')),
  "content" TEXT CHECK ("content" IS NULL OR length("content") <= 2000),
  "bgColor" TEXT NOT NULL DEFAULT '0xFF4B67CA',
  "mediaId" TEXT UNIQUE REFERENCES "DriverNetworkMedia"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  CHECK ("expiresAt" > "createdAt"),
  CHECK (
    ("type" = 'TEXT' AND "mediaId" IS NULL AND length("content") BETWEEN 1 AND 280)
    OR ("type" = 'IMAGE' AND "mediaId" IS NOT NULL)
  )
);
CREATE INDEX "DriverStory_provider_created_idx"
  ON "DriverStory"("providerId", "createdAt");
CREATE INDEX "DriverStory_expires_idx"
  ON "DriverStory"("expiresAt");
