CREATE TABLE IF NOT EXISTS "PlaceMenuCatalogImage" (
  "imageFile" TEXT NOT NULL PRIMARY KEY,
  "imageUrl" TEXT NOT NULL,
  "imageVariants" TEXT NOT NULL CHECK (json_valid("imageVariants"))
);

WITH catalog_payloads AS (
  SELECT
    c."placeKey",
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
  WHERE c."active" = 1
),
image_files AS (
  SELECT DISTINCT json_extract(item.value, '$.imageFile') AS "imageFile"
  FROM catalog_payloads catalogs,
    json_each(json_extract(catalogs."payload", '$.categories')) category,
    json_each(json_extract(category.value, '$.items')) item
  WHERE json_type(item.value, '$.imageFile') = 'text'
)
INSERT OR IGNORE INTO "PlaceMenuCatalogImage" (
  "imageFile",
  "imageUrl",
  "imageVariants"
)
SELECT
  image_files."imageFile",
  'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
    substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) ||
    '_medium.webp',
  json_object(
    'thumb', 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
      substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) || '_thumb.webp',
    'small', 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
      substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) || '_small.webp',
    'medium', 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
      substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) || '_medium.webp',
    'large', 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
      substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) || '_large.webp',
    'thumb_2x', 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
      substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) || '_thumb_2x.webp',
    'small_2x', 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
      substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) || '_small_2x.webp',
    'medium_2x', 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
      substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) || '_medium_2x.webp',
    'large_2x', 'https://uber-backend.carrobomebarato.workers.dev/api/v1/menu-images/' ||
      substr(image_files."imageFile", 1, instr(image_files."imageFile", '.') - 1) || '_large_2x.webp'
  )
FROM image_files
WHERE image_files."imageFile" NOT GLOB '*[^A-Za-z0-9_.-]*'
  AND substr(image_files."imageFile", 1, 1) GLOB '[A-Za-z0-9]'
  AND instr(image_files."imageFile", '.') > 1
  AND instr(substr(
    image_files."imageFile",
    instr(image_files."imageFile", '.') + 1
  ), '.') = 0
  AND lower(substr(
    image_files."imageFile",
    instr(image_files."imageFile", '.') + 1
  )) IN ('jpg', 'jpeg', 'png', 'webp');
