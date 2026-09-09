ALTER TABLE "ServiceRequest"
ADD COLUMN "cancelledBy" TEXT,
ADD COLUMN "cancellationReason" TEXT,
ADD COLUMN "cancellationFee" DECIMAL(10,2);
