ALTER TABLE "RideCancellationProposal"
  ADD COLUMN "requestType" TEXT NOT NULL DEFAULT 'DRIVER_CANCELLATION';

DROP INDEX IF EXISTS "RideCancellationProposal_pending_serviceRequestId_idx";

CREATE UNIQUE INDEX "RideCancellationProposal_pending_serviceRequestId_idx"
  ON "RideCancellationProposal"("serviceRequestId")
  WHERE "status" IN (
    'PENDING',
    'ACCEPTING',
    'REFUND_REQUESTING',
    'REFUND_PENDING',
    'CASH_RETURN_PENDING',
    'CASH_RETURNED',
    'PROVIDER_APPROVAL_PENDING',
    'FARE_CONFIRMATION_PENDING',
    'DRIVER_RECEIPT_PENDING',
    'GATEWAY_PAYMENT_PENDING'
  );
