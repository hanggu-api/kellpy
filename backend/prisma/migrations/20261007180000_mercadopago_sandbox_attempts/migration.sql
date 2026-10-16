CREATE TABLE "MercadoPagoSandboxAttempt" (
    "id" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "sellerAccountId" TEXT NOT NULL,
    "externalReference" TEXT NOT NULL,
    "preferenceId" TEXT,
    "paymentId" TEXT,
    "status" TEXT NOT NULL DEFAULT 'CREATING_PREFERENCE',
    "statusDetail" TEXT,
    "failureCode" TEXT,
    "failureHttpStatus" INTEGER,
    "amountCents" INTEGER NOT NULL,
    "marketplaceFeeCents" INTEGER NOT NULL,
    "currencyId" TEXT NOT NULL DEFAULT 'BRL',
    "paymentMethodId" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "MercadoPagoSandboxAttempt_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "MercadoPagoSandboxAttempt_externalReference_key"
ON "MercadoPagoSandboxAttempt"("externalReference");
CREATE UNIQUE INDEX "MercadoPagoSandboxAttempt_preferenceId_key"
ON "MercadoPagoSandboxAttempt"("preferenceId");
CREATE UNIQUE INDEX "MercadoPagoSandboxAttempt_paymentId_key"
ON "MercadoPagoSandboxAttempt"("paymentId");
CREATE INDEX "MercadoPagoSandboxAttempt_providerId_createdAt_idx"
ON "MercadoPagoSandboxAttempt"("providerId", "createdAt");

ALTER TABLE "MercadoPagoSandboxAttempt"
ADD CONSTRAINT "MercadoPagoSandboxAttempt_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
