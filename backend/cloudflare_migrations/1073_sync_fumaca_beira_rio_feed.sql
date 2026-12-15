-- Sync the linked Fumaça catalog to the legacy Beira Rio profile for its food feed.
WITH storePair AS (
  SELECT currentStore."id" AS currentStoreId, legacyStore."id" AS legacyStoreId
  FROM "Store" currentStore
  JOIN "StoreAdmin" admin
    ON admin."storeId" = currentStore."placeId"
  JOIN "Store" legacyStore
    ON legacyStore."id" = '9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
    AND legacyStore."placeId" = legacyStore."id"
  JOIN "ImportedPlace" legacyPlace
    ON legacyPlace."id" = legacyStore."placeId"
    AND legacyPlace."active" = 1
  WHERE currentStore."id" = '32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
    AND currentStore."placeId" = 'd325ca26-eb21-43e2-af48-9615f89202bd'
    AND currentStore."status" = 'active'
    AND admin."userId" = '93e7e360-777e-424e-a405-5857414fc6b1'
    AND legacyStore."status" = 'active'
    AND legacyStore."type" IN ('food', 'restaurant')
)
UPDATE "StoreCategory"
SET
  "name" = 'SEMANA BLACK',
  "slug" = 'semana-black',
  "order" = 0,
  "updatedAt" = CURRENT_TIMESTAMP
WHERE "storeId" = (SELECT "legacyStoreId" FROM storePair)
  AND "slug" = 'combo-o-fumaca';

WITH storePair AS (
  SELECT currentStore."id" AS currentStoreId, legacyStore."id" AS legacyStoreId
  FROM "Store" currentStore
  JOIN "StoreAdmin" admin
    ON admin."storeId" = currentStore."placeId"
  JOIN "Store" legacyStore
    ON legacyStore."id" = '9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
    AND legacyStore."placeId" = legacyStore."id"
  JOIN "ImportedPlace" legacyPlace
    ON legacyPlace."id" = legacyStore."placeId"
    AND legacyPlace."active" = 1
  WHERE currentStore."id" = '32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
    AND currentStore."placeId" = 'd325ca26-eb21-43e2-af48-9615f89202bd'
    AND currentStore."status" = 'active'
    AND admin."userId" = '93e7e360-777e-424e-a405-5857414fc6b1'
    AND legacyStore."status" = 'active'
    AND legacyStore."type" IN ('food', 'restaurant')
),
sourceProducts AS (
  SELECT
    product."name",
    product."description",
    product."priceCents",
    product."compareAtPriceCents",
    product."imageUrl",
    product."featured",
    product."active",
    category."slug" AS "categorySlug"
  FROM "StoreProduct" product
  JOIN "StoreCategory" category ON category."id" = product."categoryId"
  JOIN storePair ON storePair.currentStoreId = product."storeId"
)
UPDATE "StoreProduct" AS destination
SET
  "description" = (
    SELECT source."description"
    FROM sourceProducts source
    WHERE source."name" = destination."name"
    LIMIT 1
  ),
  "priceCents" = (
    SELECT source."priceCents"
    FROM sourceProducts source
    WHERE source."name" = destination."name"
    LIMIT 1
  ),
  "compareAtPriceCents" = (
    SELECT source."compareAtPriceCents"
    FROM sourceProducts source
    WHERE source."name" = destination."name"
    LIMIT 1
  ),
  "imageUrl" = (
    SELECT source."imageUrl"
    FROM sourceProducts source
    WHERE source."name" = destination."name"
    LIMIT 1
  ),
  "featured" = (
    SELECT source."featured"
    FROM sourceProducts source
    WHERE source."name" = destination."name"
    LIMIT 1
  ),
  "active" = (
    SELECT source."active"
    FROM sourceProducts source
    WHERE source."name" = destination."name"
    LIMIT 1
  ),
  "categoryId" = (
    SELECT destinationCategory."id"
    FROM sourceProducts source
    JOIN storePair ON 1 = 1
    JOIN "StoreCategory" destinationCategory
      ON destinationCategory."storeId" = storePair.legacyStoreId
      AND destinationCategory."slug" = source."categorySlug"
    WHERE source."name" = destination."name"
    LIMIT 1
  ),
  "updatedAt" = CURRENT_TIMESTAMP
WHERE destination."storeId" = (SELECT "legacyStoreId" FROM storePair)
  AND EXISTS (
    SELECT 1
    FROM sourceProducts source
    WHERE source."name" = destination."name"
  );

WITH storePair AS (
  SELECT currentStore."id" AS currentStoreId, legacyStore."id" AS legacyStoreId
  FROM "Store" currentStore
  JOIN "StoreAdmin" admin
    ON admin."storeId" = currentStore."placeId"
  JOIN "Store" legacyStore
    ON legacyStore."id" = '9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
    AND legacyStore."placeId" = legacyStore."id"
  JOIN "ImportedPlace" legacyPlace
    ON legacyPlace."id" = legacyStore."placeId"
    AND legacyPlace."active" = 1
  WHERE currentStore."id" = '32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
    AND currentStore."placeId" = 'd325ca26-eb21-43e2-af48-9615f89202bd'
    AND currentStore."status" = 'active'
    AND admin."userId" = '93e7e360-777e-424e-a405-5857414fc6b1'
    AND legacyStore."status" = 'active'
    AND legacyStore."type" IN ('food', 'restaurant')
),
sourceProducts AS (
  SELECT
    product."id",
    product."name",
    product."description",
    product."priceCents",
    product."compareAtPriceCents",
    product."imageUrl",
    product."featured",
    product."active",
    category."slug" AS "categorySlug"
  FROM "StoreProduct" product
  JOIN "StoreCategory" category ON category."id" = product."categoryId"
  JOIN storePair ON storePair.currentStoreId = product."storeId"
)
INSERT OR IGNORE INTO "StoreProduct" (
  "id", "storeId", "categoryId", "name", "description", "priceCents",
  "compareAtPriceCents", "imageUrl", "featured", "active", "updatedAt"
)
SELECT
  storePair.legacyStoreId || ':menu-product:' ||
    substr(
      source."id",
      length(storePair.currentStoreId || ':menu-product:') + 1
    ),
  storePair.legacyStoreId,
  destinationCategory."id",
  source."name",
  source."description",
  source."priceCents",
  source."compareAtPriceCents",
  source."imageUrl",
  source."featured",
  source."active",
  CURRENT_TIMESTAMP
FROM storePair
CROSS JOIN sourceProducts source
JOIN "StoreCategory" destinationCategory
  ON destinationCategory."storeId" = storePair.legacyStoreId
  AND destinationCategory."slug" = source."categorySlug"
WHERE NOT EXISTS (
  SELECT 1
  FROM "StoreProduct" existing
  WHERE existing."storeId" = storePair.legacyStoreId
    AND existing."name" = source."name"
);

WITH storePair AS (
  SELECT currentStore."id" AS currentStoreId, legacyStore."id" AS legacyStoreId
  FROM "Store" currentStore
  JOIN "StoreAdmin" admin
    ON admin."storeId" = currentStore."placeId"
  JOIN "Store" legacyStore
    ON legacyStore."id" = '9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
    AND legacyStore."placeId" = legacyStore."id"
  JOIN "ImportedPlace" legacyPlace
    ON legacyPlace."id" = legacyStore."placeId"
    AND legacyPlace."active" = 1
  WHERE currentStore."id" = '32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
    AND currentStore."placeId" = 'd325ca26-eb21-43e2-af48-9615f89202bd'
    AND currentStore."status" = 'active'
    AND admin."userId" = '93e7e360-777e-424e-a405-5857414fc6b1'
    AND legacyStore."status" = 'active'
    AND legacyStore."type" IN ('food', 'restaurant')
),
sourceProducts AS (
  SELECT product."name"
  FROM "StoreProduct" product
  JOIN storePair ON storePair.currentStoreId = product."storeId"
)
INSERT OR IGNORE INTO "StoreProductMedia" (
  "id", "storeId", "productId", "mediaType", "url", "position",
  "createdAt", "updatedAt"
)
SELECT
  product."id" || ':menu-image',
  storePair.legacyStoreId,
  product."id",
  'IMAGE',
  product."imageUrl",
  0,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM storePair
JOIN "StoreProduct" product
  ON product."storeId" = storePair.legacyStoreId
JOIN sourceProducts source
  ON source."name" = product."name"
WHERE product."imageUrl" IS NOT NULL
  AND TRIM(product."imageUrl") <> '';
