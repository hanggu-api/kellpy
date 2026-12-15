ALTER TABLE "Store"
  ADD COLUMN "searchHint" TEXT;

ALTER TABLE "Store"
  ADD COLUMN "searchFields" TEXT NOT NULL
  DEFAULT 'name,description,category';
