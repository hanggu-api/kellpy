INSERT OR IGNORE INTO "Store" (
  "id",
  "placeId",
  "slug",
  "type",
  "status",
  "name",
  "updatedAt"
)
SELECT
  p."id",
  p."id",
  'loja-' || substr(replace(p."id", '-', ''), 1, 12),
  lower(p."category"),
  'active',
  c."name",
  CURRENT_TIMESTAMP
FROM "PlaceMenuCatalog" c
JOIN "ImportedPlace" p
  ON lower(trim(p."name")) = lower(trim(c."name"))
  AND abs(p."lat" - c."lat") < 0.000001
  AND abs(p."lng" - c."lng") < 0.000001
  AND p."active" = 1
WHERE c."active" = 1;

WITH catalogs AS (
  SELECT
    c."placeKey",
    c."name",
    p."id" AS "storeId",
    (
      SELECT group_concat(ordered."payload", '')
      FROM (
        SELECT ch."payload"
        FROM "PlaceMenuCatalogChunk" ch
        WHERE ch."placeKey" = c."placeKey"
        ORDER BY ch."chunkIndex"
      ) ordered
    ) AS "payload"
  FROM "PlaceMenuCatalog" c
  JOIN "ImportedPlace" p
    ON lower(trim(p."name")) = lower(trim(c."name"))
      AND abs(p."lat" - c."lat") < 0.000001
      AND abs(p."lng" - c."lng") < 0.000001
    AND p."active" = 1
  WHERE c."active" = 1
)
INSERT OR IGNORE INTO "StoreCategory" (
  "id",
  "storeId",
  "name",
  "slug",
  "order",
  "updatedAt"
)
SELECT
  catalogs."storeId" || ':category:' || category.key,
  catalogs."storeId",
  json_extract(category.value, '$.name'),
  'category-' || category.key,
  CAST(category.key AS INTEGER),
  CURRENT_TIMESTAMP
FROM catalogs,
  json_each(json_extract(catalogs."payload", '$.categories')) category
WHERE json_type(category.value, '$.name') = 'text';

WITH catalogs AS (
  SELECT
    c."placeKey",
    c."name",
    p."id" AS "storeId",
    (
      SELECT group_concat(ordered."payload", '')
      FROM (
        SELECT ch."payload"
        FROM "PlaceMenuCatalogChunk" ch
        WHERE ch."placeKey" = c."placeKey"
        ORDER BY ch."chunkIndex"
      ) ordered
    ) AS "payload"
  FROM "PlaceMenuCatalog" c
  JOIN "ImportedPlace" p
    ON lower(trim(p."name")) = lower(trim(c."name"))
    AND abs(p."lat" - c."lat") < 0.000001
    AND abs(p."lng" - c."lng") < 0.000001
    AND p."active" = 1
  WHERE c."active" = 1
),
menu_items AS (
  SELECT
    catalogs."storeId",
    CAST(category.key AS INTEGER) AS "categoryIndex",
    CAST(item.key AS INTEGER) AS "itemIndex",
    item.value AS "item",
    CASE
      WHEN instr(json_extract(item.value, '$.price'), '-') > 0
        THEN substr(
          json_extract(item.value, '$.price'),
          1,
          instr(json_extract(item.value, '$.price'), '-') - 1
        )
      ELSE json_extract(item.value, '$.price')
    END AS "rawPrice",
    json_extract(item.value, '$.priceOriginal') AS "rawOriginalPrice"
  FROM catalogs,
    json_each(json_extract(catalogs."payload", '$.categories')) category,
    json_each(json_extract(category.value, '$.items')) item
),
normalized_items AS (
  SELECT
    menu_items.*,
    trim(replace(replace(replace(menu_items."rawPrice", 'R$', ''), ' ', ''), '.', '')) AS "price",
    trim(replace(replace(replace(menu_items."rawOriginalPrice", 'R$', ''), ' ', ''), '.', '')) AS "originalPrice"
  FROM menu_items
),
validated_items AS (
  SELECT
    normalized_items.*,
    CASE
      WHEN "price" IS NOT NULL
        AND "price" <> ''
        AND "price" NOT GLOB '*[^0-9,]*'
        AND (
          instr("price", ',') = 0
          OR (
            substr("price", 1, instr("price", ',') - 1) <> ''
            AND substr("price", 1, instr("price", ',') - 1) NOT GLOB '*[^0-9]*'
            AND instr(substr("price", instr("price", ',') + 1), ',') = 0
            AND length(substr("price", instr("price", ',') + 1)) BETWEEN 1 AND 2
          )
        )
        AND CASE
          WHEN instr("price", ',') = 0 THEN CAST("price" AS INTEGER) * 100
          ELSE CAST(ROUND(CAST(replace("price", ',', '.') AS REAL) * 100) AS INTEGER)
        END > 0
      THEN 1
      ELSE 0
    END AS "priceIsValid"
  FROM normalized_items
)
INSERT OR IGNORE INTO "StoreProduct" (
  "id",
  "storeId",
  "categoryId",
  "name",
  "description",
  "priceCents",
  "compareAtPriceCents",
  "imageUrl",
  "active",
  "updatedAt"
)
SELECT
  validated_items."storeId" || ':product:' ||
    validated_items."categoryIndex" || ':' || validated_items."itemIndex",
  validated_items."storeId",
  validated_items."storeId" || ':category:' || validated_items."categoryIndex",
  json_extract(validated_items."item", '$.name'),
  coalesce(json_extract(validated_items."item", '$.description'), ''),
  CASE
    WHEN instr(validated_items."price", ',') = 0
      THEN CAST(validated_items."price" AS INTEGER) * 100
    ELSE CAST(ROUND(CAST(replace(validated_items."price", ',', '.') AS REAL) * 100) AS INTEGER)
  END,
  CASE
    WHEN validated_items."originalPrice" IS NOT NULL
      AND validated_items."originalPrice" <> ''
      AND validated_items."originalPrice" NOT GLOB '*[^0-9,]*'
      AND (
        instr(validated_items."originalPrice", ',') = 0
        OR (
          substr(
            validated_items."originalPrice",
            1,
            instr(validated_items."originalPrice", ',') - 1
          ) <> ''
          AND substr(
            validated_items."originalPrice",
            1,
            instr(validated_items."originalPrice", ',') - 1
          ) NOT GLOB '*[^0-9]*'
          AND instr(
            substr(
              validated_items."originalPrice",
              instr(validated_items."originalPrice", ',') + 1
            ),
            ','
          ) = 0
          AND length(
            substr(
              validated_items."originalPrice",
              instr(validated_items."originalPrice", ',') + 1
            )
          ) BETWEEN 1 AND 2
        )
      )
      AND CASE
        WHEN instr(validated_items."originalPrice", ',') = 0
          THEN CAST(validated_items."originalPrice" AS INTEGER) * 100
        ELSE CAST(
          ROUND(
            CAST(replace(validated_items."originalPrice", ',', '.') AS REAL) * 100
          ) AS INTEGER
        )
      END > 0
    THEN CASE
      WHEN instr(validated_items."originalPrice", ',') = 0
        THEN CAST(validated_items."originalPrice" AS INTEGER) * 100
      ELSE CAST(
        ROUND(
          CAST(replace(validated_items."originalPrice", ',', '.') AS REAL) * 100
        ) AS INTEGER
      )
    END
    ELSE NULL
  END,
  CASE
    WHEN json_type(validated_items."item", '$.imageFile') = 'text'
      AND json_extract(validated_items."item", '$.imageFile') <> ''
    THEN 'https://velodireto-store-autocomplete.carrobomebarato.workers.dev/api/v1/geo/places/menu/photo/' ||
      json_extract(validated_items."item", '$.imageFile')
    ELSE NULL
  END,
  1,
  CURRENT_TIMESTAMP
FROM validated_items
WHERE validated_items."priceIsValid" = 1
  AND json_type(validated_items."item", '$.name') = 'text';
