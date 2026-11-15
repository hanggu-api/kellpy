ALTER TABLE "RideChatMessage"
  ADD COLUMN "automatedEvent" TEXT;

CREATE UNIQUE INDEX "RideChatMessage_service_automated_event_idx"
  ON "RideChatMessage"("serviceId", "automatedEvent")
  WHERE "automatedEvent" IS NOT NULL;
