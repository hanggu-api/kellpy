DELETE FROM "SystemSetting"
WHERE "key" = 'online_payment_gateway'
   OR "key" ILIKE ANY (ARRAY[
     '%mercadopago%',
     '%mercado_pago%',
     '%pagbank%',
     '%pagseguro%'
   ])
   OR COALESCE("value", '') ILIKE ANY (ARRAY[
     '%mercadopago%',
     '%mercado_pago%',
     '%pagbank%',
     '%pagseguro%'
   ])
   OR COALESCE("description", '') ILIKE ANY (ARRAY[
     '%mercadopago%',
     '%mercado_pago%',
     '%pagbank%',
     '%pagseguro%'
   ]);

DELETE FROM "PaymentTransaction" AS payment
USING "ServiceRequest" AS ride
WHERE payment."serviceRequestId" = ride."id"
  AND (
    (
      ride."paymentGateway" IS NOT NULL
      AND UPPER(ride."paymentGateway") <> 'STRIPE'
    )
    OR payment."providerPayload"::text ILIKE ANY (ARRAY[
      '%mercadopago%',
      '%mercado_pago%',
      '%mercado pago%',
      '%pagbank%',
      '%pagseguro%'
    ])
  );

UPDATE "ServiceRequest"
SET "paymentGateway" = NULL,
    "paymentExternalId" = NULL
WHERE "paymentGateway" IS NOT NULL
  AND UPPER("paymentGateway") <> 'STRIPE';

DELETE FROM "AuditLog"
WHERE "action" ILIKE ANY (ARRAY[
    '%mercadopago%',
    '%mercado_pago%',
    '%pagbank%',
    '%pagseguro%'
  ])
   OR COALESCE("metadata"::text, '') ILIKE ANY (ARRAY[
     '%mercadopago%',
     '%mercado_pago%',
     '%mercado pago%',
     '%pagbank%',
     '%pagseguro%'
   ]);

DELETE FROM "Notification"
WHERE "title" ILIKE ANY (ARRAY[
    '%mercadopago%',
    '%mercado_pago%',
    '%pagbank%',
    '%pagseguro%'
  ])
   OR "body" ILIKE ANY (ARRAY[
     '%mercadopago%',
     '%mercado_pago%',
     '%pagbank%',
     '%pagseguro%'
   ])
   OR COALESCE("metadata"::text, '') ILIKE ANY (ARRAY[
     '%mercadopago%',
     '%mercado_pago%',
     '%mercado pago%',
     '%pagbank%',
     '%pagseguro%'
   ]);

DROP TABLE IF EXISTS "MercadoPagoPixPrepayment";
DROP TABLE IF EXISTS "MercadoPagoOAuthState";
DROP TABLE IF EXISTS "MercadoPagoConnection";
DROP TABLE IF EXISTS "MercadoPagoCustomer";
DROP TABLE IF EXISTS "PagBankSavedCard";
DROP TABLE IF EXISTS "PagBankOAuthState";
DROP TABLE IF EXISTS "PagBankConnection";
DROP TABLE IF EXISTS "PagBankPlatformApplication";
