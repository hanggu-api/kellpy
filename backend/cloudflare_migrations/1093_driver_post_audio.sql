ALTER TABLE "DriverPost"
ADD COLUMN "audioMediaId" TEXT
REFERENCES "DriverNetworkMedia"("id") ON DELETE SET NULL;

CREATE UNIQUE INDEX "DriverPost_audioMediaId_key" ON "DriverPost"("audioMediaId");
