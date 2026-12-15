ALTER TABLE "SupportTicket" ADD COLUMN "serviceRequestId" TEXT;
ALTER TABLE "SupportTicket" ADD COLUMN "eventKey" TEXT;

CREATE INDEX "SupportTicket_serviceRequestId_createdAt_idx"
  ON "SupportTicket"("serviceRequestId", "createdAt");

CREATE UNIQUE INDEX "SupportTicket_eventKey_key"
  ON "SupportTicket"("eventKey")
  WHERE "eventKey" IS NOT NULL;
