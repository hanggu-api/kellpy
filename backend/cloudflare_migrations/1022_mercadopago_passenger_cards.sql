CREATE TABLE IF NOT EXISTS "MercadoPagoCustomer" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "userId" TEXT NOT NULL UNIQUE REFERENCES "User"("id") ON DELETE CASCADE,
  "externalCustomerId" TEXT NOT NULL UNIQUE,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS "MercadoPagoSavedCard" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "customerId" TEXT NOT NULL UNIQUE REFERENCES "MercadoPagoCustomer"("id") ON DELETE CASCADE,
  "externalCardId" TEXT NOT NULL UNIQUE,
  "paymentMethodId" TEXT NOT NULL,
  "lastFourDigits" TEXT NOT NULL,
  "expirationMonth" INTEGER,
  "expirationYear" INTEGER,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
