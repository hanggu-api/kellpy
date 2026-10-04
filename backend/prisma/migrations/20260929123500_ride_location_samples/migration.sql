CREATE TABLE "RideLocation" (
    "id" TEXT NOT NULL,
    "serviceRequestId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "role" TEXT NOT NULL,
    "lat" DOUBLE PRECISION NOT NULL,
    "lng" DOUBLE PRECISION NOT NULL,
    "capturedAt" TIMESTAMP(3) NOT NULL,
    "receivedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "RideLocation_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "RideLocation_serviceRequestId_fkey" FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "RideLocation_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE INDEX "RideLocation_serviceRequestId_userId_capturedAt_idx"
ON "RideLocation"("serviceRequestId", "userId", "capturedAt");

CREATE INDEX "RideLocation_capturedAt_idx" ON "RideLocation"("capturedAt");