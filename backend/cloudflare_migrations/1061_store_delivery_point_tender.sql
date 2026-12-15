ALTER TABLE "StoreOrderPointPayment"
  ADD COLUMN "pointTender" TEXT NOT NULL DEFAULT 'PIX'
    CHECK ("pointTender" IN ('PIX','DEBIT','CREDIT'));

ALTER TABLE "StoreOrderPointPayment"
  ADD COLUMN "payerId" TEXT REFERENCES "User"("id") ON DELETE SET NULL;
