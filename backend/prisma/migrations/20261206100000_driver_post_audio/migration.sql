ALTER TABLE "DriverPost"
ADD COLUMN "audioMediaId" TEXT;

CREATE UNIQUE INDEX "DriverPost_audioMediaId_key" ON "DriverPost"("audioMediaId");

ALTER TABLE "DriverPost"
ADD CONSTRAINT "DriverPost_audioMediaId_fkey"
FOREIGN KEY ("audioMediaId") REFERENCES "DriverNetworkMedia"("id")
ON DELETE SET NULL ON UPDATE CASCADE;
