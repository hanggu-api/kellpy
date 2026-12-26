CREATE TABLE "StoreDiningTable" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "label" TEXT NOT NULL,
  "publicId" TEXT NOT NULL UNIQUE,
  "active" INTEGER NOT NULL DEFAULT 1,
  "createdByUserId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("storeId", "label")
);

CREATE TABLE "StoreDiningSession" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "tableId" TEXT NOT NULL
    REFERENCES "StoreDiningTable"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "openedByUserId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "closedByUserId" TEXT
    REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE,
  "openedAt" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  "closedAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE UNIQUE INDEX "StoreDiningSession_one_open_per_table_idx"
  ON "StoreDiningSession"("tableId")
  WHERE "closedAt" IS NULL;
CREATE INDEX "StoreDiningSession_table_expiry_idx"
  ON "StoreDiningSession"("tableId", "expiresAt");

CREATE TABLE "StoreStaff" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "userId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "role" TEXT NOT NULL DEFAULT 'WAITER',
  "status" TEXT NOT NULL DEFAULT 'ACTIVE',
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL,
  "revokedAt" TEXT,
  UNIQUE ("storeId", "userId")
);

CREATE INDEX "StoreStaff_user_status_idx"
  ON "StoreStaff"("userId", "status");

CREATE TABLE "StoreStaffInvite" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "codeHash" TEXT NOT NULL UNIQUE,
  "createdByUserId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
  "acceptedUserId" TEXT
    REFERENCES "User"("id") ON DELETE SET NULL ON UPDATE CASCADE,
  "createdAt" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  "acceptedAt" TEXT,
  "revokedAt" TEXT
);

CREATE INDEX "StoreStaffInvite_store_expiry_idx"
  ON "StoreStaffInvite"("storeId", "expiresAt");

ALTER TABLE "StoreOrder"
  ADD COLUMN "orderChannel" TEXT NOT NULL DEFAULT 'STORE';
ALTER TABLE "StoreOrder" ADD COLUMN "diningTableId" TEXT;
ALTER TABLE "StoreOrder" ADD COLUMN "diningSessionId" TEXT;
ALTER TABLE "StoreOrder" ADD COLUMN "createdByUserId" TEXT;

CREATE INDEX "StoreOrder_dining_session_idx"
  ON "StoreOrder"("diningSessionId", "createdAt");
