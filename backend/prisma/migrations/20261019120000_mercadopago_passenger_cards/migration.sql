CREATE TABLE "MercadoPagoSavedCard" (
    "id" TEXT NOT NULL,
    "customerId" TEXT NOT NULL,
    "externalCardId" TEXT NOT NULL,
    "paymentMethodId" TEXT NOT NULL,
    "lastFourDigits" TEXT NOT NULL,
    "expirationMonth" INTEGER,
    "expirationYear" INTEGER,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "MercadoPagoSavedCard_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "MercadoPagoSavedCard_customerId_key"
ON "MercadoPagoSavedCard"("customerId");
CREATE UNIQUE INDEX "MercadoPagoSavedCard_externalCardId_key"
ON "MercadoPagoSavedCard"("externalCardId");

ALTER TABLE "MercadoPagoSavedCard"
ADD CONSTRAINT "MercadoPagoSavedCard_customerId_fkey"
FOREIGN KEY ("customerId") REFERENCES "MercadoPagoCustomer"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
