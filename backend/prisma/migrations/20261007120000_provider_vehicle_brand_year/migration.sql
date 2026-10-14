-- Marca + ano separados (antes iam concatenados em vehicleModel).
ALTER TABLE "Provider"
  ADD COLUMN "vehicleBrand" TEXT,
  ADD COLUMN "vehicleYear" TEXT;
