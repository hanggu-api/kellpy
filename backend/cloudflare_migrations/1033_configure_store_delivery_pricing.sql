INSERT INTO "StoreDeliveryPlatformConfig"
  ("id","pricePerKmCents","maxFeeCents","updatedBy","updatedAt")
VALUES (
  'default',
  200,
  1000,
  (
    SELECT "id" FROM "User"
    WHERE "role"='ADMIN' AND "active"=1
    ORDER BY "createdAt" ASC
    LIMIT 1
  ),
  CURRENT_TIMESTAMP
)
ON CONFLICT("id") DO UPDATE SET
  "pricePerKmCents"=excluded."pricePerKmCents",
  "maxFeeCents"=excluded."maxFeeCents",
  "updatedBy"=excluded."updatedBy",
  "updatedAt"=excluded."updatedAt";
