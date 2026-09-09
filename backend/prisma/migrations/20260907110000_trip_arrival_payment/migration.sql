-- Representa a chegada do motorista e o recebimento em dinheiro no simulador.
ALTER TYPE "ServiceStatus" ADD VALUE IF NOT EXISTS 'ARRIVED' AFTER 'ACCEPTED';

CREATE TYPE "PaymentStatus" AS ENUM ('PENDING', 'PAID');

ALTER TABLE "ServiceRequest"
  ADD COLUMN "paymentMethod" TEXT NOT NULL DEFAULT 'CASH',
  ADD COLUMN "paymentStatus" "PaymentStatus" NOT NULL DEFAULT 'PENDING',
  ADD COLUMN "paidAt" TIMESTAMP(3);
