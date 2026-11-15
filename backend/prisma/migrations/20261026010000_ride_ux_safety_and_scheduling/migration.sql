ALTER TABLE "ServiceRequest"
  ADD COLUMN "scheduledFor" TIMESTAMP(3),
  ADD COLUMN "quietRide" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN "extraLuggage" BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE "RideStop"
  ADD COLUMN "sequence" INTEGER NOT NULL DEFAULT 0;

WITH ranked_stops AS (
  SELECT
    "id",
    ROW_NUMBER() OVER (
      PARTITION BY "serviceRequestId"
      ORDER BY "requestedAt", "id"
    )::INTEGER AS "sequence"
  FROM "RideStop"
)
UPDATE "RideStop" AS stop
SET "sequence" = ranked_stops."sequence"
FROM ranked_stops
WHERE stop."id" = ranked_stops."id";

CREATE UNIQUE INDEX "RideStop_serviceRequestId_sequence_key"
  ON "RideStop"("serviceRequestId", "sequence");

CREATE INDEX "ServiceRequest_scheduledFor_status_idx"
  ON "ServiceRequest"("scheduledFor", "status");

ALTER TABLE "SupportTicket"
  ADD COLUMN "serviceRequestId" TEXT;

CREATE INDEX "SupportTicket_serviceRequestId_createdAt_idx"
  ON "SupportTicket"("serviceRequestId", "createdAt");

ALTER TABLE "SupportTicket"
  ADD CONSTRAINT "SupportTicket_serviceRequestId_fkey"
  FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id")
  ON DELETE SET NULL ON UPDATE CASCADE;

CREATE TABLE "TrustedContact" (
  "id" TEXT NOT NULL,
  "userId" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "phone" TEXT NOT NULL,
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TIMESTAMP(3) NOT NULL,
  CONSTRAINT "TrustedContact_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "TrustedContact_userId_phone_key"
  ON "TrustedContact"("userId", "phone");
CREATE INDEX "TrustedContact_userId_createdAt_idx"
  ON "TrustedContact"("userId", "createdAt");

ALTER TABLE "TrustedContact"
  ADD CONSTRAINT "TrustedContact_userId_fkey"
  FOREIGN KEY ("userId") REFERENCES "User"("id")
  ON DELETE CASCADE ON UPDATE CASCADE;

CREATE TABLE "RideShareAccess" (
  "id" TEXT NOT NULL,
  "serviceRequestId" TEXT NOT NULL,
  "tokenHash" TEXT NOT NULL,
  "expiresAt" TIMESTAMP(3) NOT NULL,
  "revokedAt" TIMESTAMP(3),
  "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "RideShareAccess_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "RideShareAccess_tokenHash_key"
  ON "RideShareAccess"("tokenHash");
CREATE INDEX "RideShareAccess_serviceRequestId_expiresAt_revokedAt_idx"
  ON "RideShareAccess"("serviceRequestId", "expiresAt", "revokedAt");

ALTER TABLE "RideShareAccess"
  ADD CONSTRAINT "RideShareAccess_serviceRequestId_fkey"
  FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id")
  ON DELETE CASCADE ON UPDATE CASCADE;
