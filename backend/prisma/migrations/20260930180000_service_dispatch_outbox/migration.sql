CREATE TABLE "ServiceOutboxEvent" (
  "id" TEXT NOT NULL,
  "serviceRequestId" TEXT NOT NULL,
  "type" TEXT NOT NULL,
  "eventKey" TEXT NOT NULL,
  "attempts" INTEGER NOT NULL DEFAULT 0,
  "availableAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "lockedUntil" TIMESTAMP(3),
  "processedAt" TIMESTAMP(3),
  "lastError" TEXT,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "ServiceOutboxEvent_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "ServiceOutboxEvent_serviceRequestId_fkey" FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE UNIQUE INDEX "ServiceOutboxEvent_eventKey_key" ON "ServiceOutboxEvent"("eventKey");
CREATE INDEX "ServiceOutboxEvent_processedAt_availableAt_lockedUntil_idx" ON "ServiceOutboxEvent"("processedAt", "availableAt", "lockedUntil");
CREATE INDEX "ServiceOutboxEvent_serviceRequestId_createdAt_idx" ON "ServiceOutboxEvent"("serviceRequestId", "createdAt");
