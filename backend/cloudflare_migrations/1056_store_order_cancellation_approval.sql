ALTER TABLE "StoreOrder"
ADD COLUMN "cancellationRequestedFromStatus" TEXT
CHECK (
  "cancellationRequestedFromStatus" IS NULL OR
  "cancellationRequestedFromStatus" IN (
    'PENDING',
    'ACCEPTED',
    'PREPARING',
    'READY_FOR_PICKUP',
    'OUT_FOR_DELIVERY'
  )
);
