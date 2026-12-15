CREATE UNIQUE INDEX IF NOT EXISTS "RideDebtPayment_active_debtor_creditor_idx"
  ON "RideDebtPayment"("debtorUserId", COALESCE("creditorProviderId", 'PLATFORM'))
  WHERE "status" IN ('PENDING','PROCESSING');
