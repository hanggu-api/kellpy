CREATE TABLE "DriverStory" (
    "id" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "content" VARCHAR(2000),
    "bgColor" TEXT NOT NULL DEFAULT '0xFF4B67CA',
    "mediaId" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "DriverStory_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "DriverStory_mediaId_key" ON "DriverStory"("mediaId");
CREATE INDEX "DriverStory_providerId_createdAt_idx" ON "DriverStory"("providerId", "createdAt");
CREATE INDEX "DriverStory_expiresAt_idx" ON "DriverStory"("expiresAt");

ALTER TABLE "DriverStory" ADD CONSTRAINT "DriverStory_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverStory" ADD CONSTRAINT "DriverStory_mediaId_fkey"
FOREIGN KEY ("mediaId") REFERENCES "DriverNetworkMedia"("id") ON DELETE CASCADE ON UPDATE CASCADE;
