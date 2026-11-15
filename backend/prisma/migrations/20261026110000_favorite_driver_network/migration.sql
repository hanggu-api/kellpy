CREATE TYPE "DriverNetworkStatus" AS ENUM ('PENDING', 'ACTIVE');

ALTER TABLE "User"
ADD COLUMN "favoriteProviderId" TEXT;

ALTER TABLE "ServiceRequest"
ADD COLUMN "preferredProviderId" TEXT;

ALTER TABLE "ServiceOffer"
ADD COLUMN "isFavoriteDriver" BOOLEAN NOT NULL DEFAULT false;

CREATE TABLE "DriverNetworkConnection" (
    "id" TEXT NOT NULL,
    "firstProviderId" TEXT NOT NULL,
    "secondProviderId" TEXT NOT NULL,
    "requestedByProviderId" TEXT NOT NULL,
    "status" "DriverNetworkStatus" NOT NULL DEFAULT 'PENDING',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "respondedAt" TIMESTAMP(3),
    CONSTRAINT "DriverNetworkConnection_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "DriverNetworkConnection_pair_order_check"
      CHECK ("firstProviderId" < "secondProviderId"),
    CONSTRAINT "DriverNetworkConnection_requester_check"
      CHECK ("requestedByProviderId" IN ("firstProviderId", "secondProviderId"))
);

CREATE UNIQUE INDEX "DriverNetworkConnection_firstProviderId_secondProviderId_key"
ON "DriverNetworkConnection"("firstProviderId", "secondProviderId");

CREATE INDEX "DriverNetworkConnection_firstProviderId_status_idx"
ON "DriverNetworkConnection"("firstProviderId", "status");

CREATE INDEX "DriverNetworkConnection_secondProviderId_status_idx"
ON "DriverNetworkConnection"("secondProviderId", "status");

CREATE INDEX "DriverNetworkConnection_requestedByProviderId_status_idx"
ON "DriverNetworkConnection"("requestedByProviderId", "status");

CREATE INDEX "ServiceRequest_preferredProviderId_status_idx"
ON "ServiceRequest"("preferredProviderId", "status");

ALTER TABLE "User"
ADD CONSTRAINT "User_favoriteProviderId_fkey"
FOREIGN KEY ("favoriteProviderId") REFERENCES "Provider"("id")
ON DELETE SET NULL ON UPDATE CASCADE;

ALTER TABLE "ServiceRequest"
ADD CONSTRAINT "ServiceRequest_preferredProviderId_fkey"
FOREIGN KEY ("preferredProviderId") REFERENCES "Provider"("id")
ON DELETE SET NULL ON UPDATE CASCADE;

ALTER TABLE "DriverNetworkConnection"
ADD CONSTRAINT "DriverNetworkConnection_firstProviderId_fkey"
FOREIGN KEY ("firstProviderId") REFERENCES "Provider"("id")
ON DELETE CASCADE ON UPDATE CASCADE;

ALTER TABLE "DriverNetworkConnection"
ADD CONSTRAINT "DriverNetworkConnection_secondProviderId_fkey"
FOREIGN KEY ("secondProviderId") REFERENCES "Provider"("id")
ON DELETE CASCADE ON UPDATE CASCADE;

ALTER TABLE "DriverNetworkConnection"
ADD CONSTRAINT "DriverNetworkConnection_requestedByProviderId_fkey"
FOREIGN KEY ("requestedByProviderId") REFERENCES "Provider"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
