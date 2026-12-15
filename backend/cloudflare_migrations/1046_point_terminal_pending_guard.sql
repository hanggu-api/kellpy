CREATE UNIQUE INDEX "IntegrationPointCharge_one_pending_per_terminal_idx"
  ON "IntegrationPointCharge"("destinationAccountId","terminalId")
  WHERE "status"='PENDING';
