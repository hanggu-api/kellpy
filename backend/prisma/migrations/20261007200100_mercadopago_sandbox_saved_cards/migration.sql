CREATE TABLE "MercadoPagoSandboxCustomer" (
    "id" TEXT NOT NULL,
    "clientId" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "sellerCustomerId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "MercadoPagoSandboxCustomer_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "MercadoPagoSandboxSavedCard" (
    "id" TEXT NOT NULL,
    "customerId" TEXT NOT NULL,
    "sellerCardId" TEXT NOT NULL,
    "paymentMethodId" TEXT NOT NULL,
    "lastFourDigits" TEXT NOT NULL,
    "expirationMonth" INTEGER,
    "expirationYear" INTEGER,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "MercadoPagoSandboxSavedCard_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "MercadoPagoSandboxCustomer_clientId_providerId_key"
ON "MercadoPagoSandboxCustomer"("clientId", "providerId");
CREATE UNIQUE INDEX "MercadoPagoSandboxCustomer_providerId_sellerCustomerId_key"
ON "MercadoPagoSandboxCustomer"("providerId", "sellerCustomerId");
CREATE INDEX "MercadoPagoSandboxCustomer_providerId_createdAt_idx"
ON "MercadoPagoSandboxCustomer"("providerId", "createdAt");
CREATE UNIQUE INDEX "MercadoPagoSandboxSavedCard_customerId_sellerCardId_key"
ON "MercadoPagoSandboxSavedCard"("customerId", "sellerCardId");
CREATE INDEX "MercadoPagoSandboxSavedCard_customerId_createdAt_idx"
ON "MercadoPagoSandboxSavedCard"("customerId", "createdAt");

ALTER TABLE "MercadoPagoSandboxCustomer"
ADD CONSTRAINT "MercadoPagoSandboxCustomer_clientId_fkey"
FOREIGN KEY ("clientId") REFERENCES "User"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "MercadoPagoSandboxCustomer"
ADD CONSTRAINT "MercadoPagoSandboxCustomer_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "MercadoPagoSandboxSavedCard"
ADD CONSTRAINT "MercadoPagoSandboxSavedCard_customerId_fkey"
FOREIGN KEY ("customerId") REFERENCES "MercadoPagoSandboxCustomer"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
