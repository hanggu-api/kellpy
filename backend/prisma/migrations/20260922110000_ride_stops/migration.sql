CREATE TABLE "RideStop" (
  "id" TEXT NOT NULL,
  "serviceRequestId" TEXT NOT NULL,
  "address" TEXT NOT NULL,
  "lat" DOUBLE PRECISION NOT NULL,
  "lng" DOUBLE PRECISION NOT NULL,
  "routeFee" DECIMAL(10,2) NOT NULL,
  "requestedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "arrivedAt" TIMESTAMP(3),
  "completedAt" TIMESTAMP(3),
  CONSTRAINT "RideStop_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "RideStop_serviceRequestId_requestedAt_idx" ON "RideStop"("serviceRequestId", "requestedAt");
ALTER TABLE "RideStop" ADD CONSTRAINT "RideStop_serviceRequestId_fkey"
  FOREIGN KEY ("serviceRequestId") REFERENCES "ServiceRequest"("id") ON DELETE CASCADE ON UPDATE CASCADE;
