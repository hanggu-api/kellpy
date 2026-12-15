CREATE TABLE "StoreAdmin_v1075" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "ImportedPlace"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("storeId")
);

INSERT INTO "StoreAdmin_v1075" ("id","storeId","userId","createdAt")
SELECT "id","storeId","userId","createdAt" FROM "StoreAdmin";

DROP TABLE "StoreAdmin";
ALTER TABLE "StoreAdmin_v1075" RENAME TO "StoreAdmin";

CREATE INDEX "StoreAdmin_storeId_idx" ON "StoreAdmin"("storeId");
CREATE INDEX "StoreAdmin_userId_idx" ON "StoreAdmin"("userId");

CREATE TABLE "StoreNetwork" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "name" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE "StoreNetworkMember" (
  "networkId" TEXT NOT NULL
    REFERENCES "StoreNetwork"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL UNIQUE
    REFERENCES "Store"("id") ON DELETE CASCADE,
  "role" TEXT NOT NULL CHECK ("role" IN ('MATRIX', 'BRANCH')),
  PRIMARY KEY ("networkId", "storeId")
);

CREATE UNIQUE INDEX "StoreNetwork_one_matrix_idx"
  ON "StoreNetworkMember"("networkId")
  WHERE "role" = 'MATRIX';

CREATE TABLE "StoreNetworkCategory" (
  "networkId" TEXT NOT NULL,
  "categoryKey" TEXT NOT NULL,
  "storeId" TEXT NOT NULL,
  "categoryId" TEXT NOT NULL,
  PRIMARY KEY ("networkId", "categoryKey", "storeId"),
  UNIQUE ("storeId", "categoryId"),
  FOREIGN KEY ("networkId", "storeId")
    REFERENCES "StoreNetworkMember"("networkId", "storeId") ON DELETE CASCADE,
  FOREIGN KEY ("categoryId")
    REFERENCES "StoreCategory"("id") ON DELETE CASCADE
);

CREATE TABLE "StoreNetworkProduct" (
  "networkId" TEXT NOT NULL,
  "productKey" TEXT NOT NULL,
  "storeId" TEXT NOT NULL,
  "productId" TEXT NOT NULL,
  PRIMARY KEY ("networkId", "productKey", "storeId"),
  UNIQUE ("storeId", "productId"),
  FOREIGN KEY ("networkId", "storeId")
    REFERENCES "StoreNetworkMember"("networkId", "storeId") ON DELETE CASCADE,
  FOREIGN KEY ("productId")
    REFERENCES "StoreProduct"("id") ON DELETE CASCADE
);

CREATE INDEX "StoreNetworkProduct_store_product_idx"
  ON "StoreNetworkProduct"("storeId", "productId");

CREATE TABLE "StoreNetworkVariant" (
  "networkId" TEXT NOT NULL,
  "productKey" TEXT NOT NULL,
  "variantKey" TEXT NOT NULL,
  "storeId" TEXT NOT NULL,
  "variantId" TEXT NOT NULL,
  PRIMARY KEY ("networkId", "productKey", "variantKey", "storeId"),
  UNIQUE ("storeId", "variantId"),
  FOREIGN KEY ("networkId", "productKey", "storeId")
    REFERENCES "StoreNetworkProduct"("networkId", "productKey", "storeId")
    ON DELETE CASCADE,
  FOREIGN KEY ("variantId")
    REFERENCES "StoreProductVariant"("id") ON DELETE CASCADE
);

UPDATE "Store"
SET "name"='O Fumaça - Matriz Beira Rio', "updatedAt"=CURRENT_TIMESTAMP
WHERE "id"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf';

UPDATE "ImportedPlace"
SET "name"='O Fumaça - Matriz Beira Rio', "updatedAt"=CURRENT_TIMESTAMP
WHERE "id"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf';

UPDATE "Store"
SET "name"='O Fumaça - Filial Vila Lobão', "updatedAt"=CURRENT_TIMESTAMP
WHERE "id"='32a1f85c-8094-4f5c-84b1-67e4db6c3c48';

UPDATE "ImportedPlace"
SET
  "name"='O Fumaça - Filial Vila Lobão',
  "address"='Av. Dorgival Pinheiro de Sousa, 382 - Lj 11 e 12 - Vila Lobão, Imperatriz - MA, 65910-010',
  "updatedAt"=CURRENT_TIMESTAMP
WHERE "id"='d325ca26-eb21-43e2-af48-9615f89202bd';

INSERT OR IGNORE INTO "StoreAdmin" ("id","storeId","userId","createdAt")
SELECT
  'fumaca-matrix-admin-202612',
  '9c3f0614-18fc-40f2-bb26-3e928cbc17cf',
  '93e7e360-777e-424e-a405-5857414fc6b1',
  CURRENT_TIMESTAMP
WHERE EXISTS (
  SELECT 1 FROM "ImportedPlace"
  WHERE "id"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
)
AND EXISTS (
  SELECT 1 FROM "User"
  WHERE "id"='93e7e360-777e-424e-a405-5857414fc6b1'
);

INSERT INTO "StoreNetwork" ("id","name")
SELECT 'o-fumaca-imperatriz', 'O Fumaça'
WHERE EXISTS (
  SELECT 1 FROM "Store"
  WHERE "id"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
)
AND EXISTS (
  SELECT 1 FROM "Store"
  WHERE "id"='32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
);

WITH members(networkId, storeId, role) AS (
  VALUES
    ('o-fumaca-imperatriz', '9c3f0614-18fc-40f2-bb26-3e928cbc17cf', 'MATRIX'),
    ('o-fumaca-imperatriz', '32a1f85c-8094-4f5c-84b1-67e4db6c3c48', 'BRANCH')
)
INSERT INTO "StoreNetworkMember" ("networkId","storeId","role")
SELECT members.networkId, members.storeId, members.role
FROM members
WHERE EXISTS (
  SELECT 1 FROM "Store" WHERE "id"=members.storeId
)
AND EXISTS (
  SELECT 1 FROM "StoreNetwork" WHERE "id"=members.networkId
);

INSERT INTO "StoreNetworkCategory"
  ("networkId","categoryKey","storeId","categoryId")
SELECT
  'o-fumaca-imperatriz',
  matrixCategory."id",
  matrixCategory."storeId",
  matrixCategory."id"
FROM "StoreCategory" matrixCategory
WHERE matrixCategory."storeId"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf';

INSERT INTO "StoreNetworkCategory"
  ("networkId","categoryKey","storeId","categoryId")
SELECT
  'o-fumaca-imperatriz',
  matrixCategory."id",
  branchCategory."storeId",
  branchCategory."id"
FROM "StoreCategory" matrixCategory
JOIN "StoreCategory" branchCategory
  ON branchCategory."storeId"='32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
  AND branchCategory."slug"=matrixCategory."slug"
WHERE matrixCategory."storeId"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf';

INSERT INTO "StoreNetworkProduct"
  ("networkId","productKey","storeId","productId")
SELECT
  'o-fumaca-imperatriz',
  matrixProduct."id",
  matrixProduct."storeId",
  matrixProduct."id"
FROM "StoreProduct" matrixProduct
WHERE matrixProduct."storeId"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
  AND matrixProduct."archivedAt" IS NULL;

INSERT INTO "StoreNetworkProduct"
  ("networkId","productKey","storeId","productId")
SELECT
  'o-fumaca-imperatriz',
  matrixProduct."id",
  branchProduct."storeId",
  MIN(branchProduct."id")
FROM "StoreProduct" matrixProduct
JOIN "StoreCategory" matrixCategory
  ON matrixCategory."id"=matrixProduct."categoryId"
JOIN "StoreCategory" branchCategory
  ON branchCategory."storeId"='32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
  AND branchCategory."slug"=matrixCategory."slug"
JOIN "StoreProduct" branchProduct
  ON branchProduct."storeId"=branchCategory."storeId"
  AND branchProduct."categoryId"=branchCategory."id"
  AND branchProduct."name"=matrixProduct."name"
  AND branchProduct."archivedAt" IS NULL
WHERE matrixProduct."storeId"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
  AND matrixProduct."archivedAt" IS NULL
GROUP BY matrixProduct."id", branchProduct."storeId";

INSERT INTO "StoreNetworkVariant"
  ("networkId","productKey","variantKey","storeId","variantId")
SELECT
  productLink."networkId",
  productLink."productKey",
  variant."id",
  variant."storeId",
  variant."id"
FROM "StoreNetworkProduct" productLink
JOIN "StoreNetworkMember" member
  ON member."networkId"=productLink."networkId"
  AND member."storeId"=productLink."storeId"
  AND member."role"='MATRIX'
JOIN "StoreProductVariant" variant
  ON variant."productId"=productLink."productId"
  AND variant."storeId"=productLink."storeId";

INSERT INTO "StoreNetworkVariant"
  ("networkId","productKey","variantKey","storeId","variantId")
SELECT
  sourceProduct."networkId",
  sourceProduct."productKey",
  sourceVariant."id",
  targetProduct."storeId",
  MIN(targetVariant."id")
FROM "StoreNetworkProduct" sourceProduct
JOIN "StoreNetworkProduct" targetProduct
  ON targetProduct."networkId"=sourceProduct."networkId"
  AND targetProduct."productKey"=sourceProduct."productKey"
  AND targetProduct."storeId"<>sourceProduct."storeId"
JOIN "StoreNetworkMember" member
  ON member."networkId"=sourceProduct."networkId"
  AND member."storeId"=sourceProduct."storeId"
  AND member."role"='MATRIX'
JOIN "StoreProductVariant" sourceVariant
  ON sourceVariant."productId"=sourceProduct."productId"
  AND sourceVariant."storeId"=sourceProduct."storeId"
JOIN "StoreProductVariant" targetVariant
  ON targetVariant."productId"=targetProduct."productId"
  AND targetVariant."storeId"=targetProduct."storeId"
  AND targetVariant."name"=sourceVariant."name"
  AND targetVariant."sku" IS sourceVariant."sku"
GROUP BY sourceProduct."networkId", sourceProduct."productKey",
  sourceVariant."id", targetProduct."storeId";
