CREATE TABLE "MercadoPagoCustomer" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "externalCustomerId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "MercadoPagoCustomer_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "MercadoPagoCustomer_userId_key"
ON "MercadoPagoCustomer"("userId");
CREATE UNIQUE INDEX "MercadoPagoCustomer_externalCustomerId_key"
ON "MercadoPagoCustomer"("externalCustomerId");

ALTER TABLE "MercadoPagoCustomer"
ADD CONSTRAINT "MercadoPagoCustomer_userId_fkey"
FOREIGN KEY ("userId") REFERENCES "User"("id")
ON DELETE CASCADE ON UPDATE CASCADE;
