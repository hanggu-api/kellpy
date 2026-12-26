CREATE TABLE IF NOT EXISTS "PharmacyPrescriptionRequest" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "customerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "objectKey" TEXT NOT NULL UNIQUE,
  "contentType" TEXT NOT NULL
    CHECK ("contentType" IN ('application/pdf','image/jpeg','image/png','image/webp')),
  "sizeBytes" INTEGER NOT NULL CHECK ("sizeBytes" BETWEEN 1 AND 10485760),
  "status" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("status" IN ('PENDING','REVIEWED')),
  "reviewNote" TEXT,
  "reviewedAt" TEXT,
  "fileDeletedAt" TEXT,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS "PharmacyPrescriptionRequest_customer_created_idx"
  ON "PharmacyPrescriptionRequest"("customerId","createdAt");
CREATE INDEX IF NOT EXISTS "PharmacyPrescriptionRequest_store_status_created_idx"
  ON "PharmacyPrescriptionRequest"("storeId","status","createdAt");
