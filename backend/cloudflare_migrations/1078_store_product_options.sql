CREATE TABLE "StoreProductOption" (
  "productId" TEXT NOT NULL,
  "id" TEXT NOT NULL,
  "groupId" TEXT NOT NULL,
  "groupName" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "price" TEXT NOT NULL DEFAULT 'R$ 0,00',
  "required" INTEGER NOT NULL DEFAULT 0,
  "maxSelections" INTEGER NOT NULL DEFAULT 1,
  "groupPosition" INTEGER NOT NULL,
  "position" INTEGER NOT NULL,
  PRIMARY KEY ("productId", "id"),
  FOREIGN KEY ("productId") REFERENCES "StoreProduct"("id") ON DELETE CASCADE
);

CREATE INDEX "StoreProductOption_productId_groupId_idx"
ON "StoreProductOption"("productId", "groupId");

WITH catalogs AS (
  SELECT
    c."placeKey",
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
raw_options AS (
  SELECT
    catalogs."storeId" || ':product:' || category.key || ':' || item.key
      AS "productId",
    category.key || ':' || item.key || ':' || option_group.key AS "groupId",
    category.key || ':' || item.key || ':' || option_group.key || ':' || menu_option.key
      AS "id",
    CAST(option_group.key AS INTEGER) AS "groupPosition",
    CAST(menu_option.key AS INTEGER) AS "position",
    option_group.value AS "optionGroup",
    menu_option.value AS "option"
  FROM catalogs,
    json_each(json_extract(catalogs."payload", '$.categories')) category,
    json_each(json_extract(category.value, '$.items')) item,
    json_each(json_extract(item.value, '$.optionGroups')) option_group,
    json_each(json_extract(option_group.value, '$.options')) menu_option
  WHERE json_type(category.value, '$.name') = 'text'
    AND json_type(catalogs."payload", '$.categories') = 'array'
    AND json_type(category.value, '$.items') = 'array'
    AND json_type(item.value, '$.name') = 'text'
    AND json_type(item.value, '$.optionGroups') = 'array'
    AND json_type(option_group.value, '$.name') = 'text'
    AND json_type(option_group.value, '$.options') = 'array'
    AND json_type(menu_option.value, '$.name') = 'text'
),
group_counts AS (
  SELECT "productId", "groupId", COUNT(*) AS "optionCount"
  FROM raw_options
  GROUP BY "productId", "groupId"
)
INSERT OR IGNORE INTO "StoreProductOption" (
  "productId",
  "id",
  "groupId",
  "groupName",
  "name",
  "price",
  "required",
  "maxSelections",
  "groupPosition",
  "position"
)
SELECT
  raw_options."productId",
  raw_options."id",
  raw_options."groupId",
  json_extract(raw_options."optionGroup", '$.name'),
  json_extract(raw_options."option", '$.name'),
  CASE
    WHEN json_type(raw_options."option", '$.price') = 'text'
    THEN json_extract(raw_options."option", '$.price')
    ELSE 'R$ 0,00'
  END,
  CASE
    WHEN json_extract(raw_options."optionGroup", '$.required') = 1 THEN 1
    ELSE 0
  END,
  CASE
    WHEN json_type(raw_options."optionGroup", '$.maxSelections')
      IN ('integer', 'real')
      AND CAST(
        json_extract(raw_options."optionGroup", '$.maxSelections') AS REAL
      ) = CAST(
        json_extract(raw_options."optionGroup", '$.maxSelections') AS INTEGER
      )
      AND CAST(json_extract(raw_options."optionGroup", '$.maxSelections') AS INTEGER) > 0
    THEN MIN(
      CAST(json_extract(raw_options."optionGroup", '$.maxSelections') AS INTEGER),
      group_counts."optionCount"
    )
    ELSE 1
  END,
  raw_options."groupPosition",
  raw_options."position"
FROM raw_options
JOIN group_counts
  ON group_counts."productId" = raw_options."productId"
  AND group_counts."groupId" = raw_options."groupId"
WHERE EXISTS (
  SELECT 1
  FROM "StoreProduct" product
  WHERE product."id" = raw_options."productId"
);
