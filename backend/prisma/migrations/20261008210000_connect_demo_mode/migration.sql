ALTER TABLE "Provider"
ADD COLUMN "demoFaceVerifiedAt" TIMESTAMP(3);

CREATE TABLE "DemoPayout" (
  "id" TEXT NOT NULL,
  "providerId" TEXT NOT NULL,
  "amountCents" INTEGER NOT NULL,
  "currency" TEXT NOT NULL DEFAULT 'brl',
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "DemoPayout_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "DemoPayout_providerId_fkey"
    FOREIGN KEY ("providerId") REFERENCES "Provider"("id")
    ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE INDEX "DemoPayout_providerId_createdAt_idx"
  ON "DemoPayout"("providerId", "createdAt");
