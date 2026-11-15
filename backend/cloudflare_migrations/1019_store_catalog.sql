CREATE TABLE "Store" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "placeId" TEXT NOT NULL UNIQUE
    REFERENCES "ImportedPlace"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "slug" TEXT NOT NULL UNIQUE,
  "type" TEXT NOT NULL DEFAULT 'generic',
  "status" TEXT NOT NULL DEFAULT 'active',
  "name" TEXT NOT NULL,
  "description" TEXT,
  "whatsapp" TEXT,
  "deliveryEnabled" INTEGER NOT NULL DEFAULT 0
    CHECK ("deliveryEnabled" IN (0, 1)),
  "bookingEnabled" INTEGER NOT NULL DEFAULT 0
    CHECK ("bookingEnabled" IN (0, 1)),
  "heroImage" TEXT,
  "coverImage" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE "StoreCategory" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "name" TEXT NOT NULL,
  "slug" TEXT NOT NULL,
  "order" INTEGER NOT NULL DEFAULT 0,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("storeId", "slug")
);

CREATE TABLE "StoreProduct" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "categoryId" TEXT
    REFERENCES "StoreCategory"("id") ON DELETE SET NULL ON UPDATE CASCADE,
  "name" TEXT NOT NULL,
  "description" TEXT,
  "priceCents" INTEGER NOT NULL,
  "imageUrl" TEXT,
  "featured" INTEGER NOT NULL DEFAULT 0 CHECK ("featured" IN (0, 1)),
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE "StoreProfessional" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "name" TEXT NOT NULL,
  "role" TEXT NOT NULL,
  "bio" TEXT,
  "photoUrl" TEXT,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE "StoreService" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "professionalId" TEXT
    REFERENCES "StoreProfessional"("id") ON DELETE SET NULL ON UPDATE CASCADE,
  "name" TEXT NOT NULL,
  "description" TEXT,
  "priceCents" INTEGER NOT NULL,
  "durationMinutes" INTEGER NOT NULL DEFAULT 30,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE "StoreAvailabilitySlot" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "professionalId" TEXT
    REFERENCES "StoreProfessional"("id") ON DELETE SET NULL ON UPDATE CASCADE,
  "serviceId" TEXT
    REFERENCES "StoreService"("id") ON DELETE SET NULL ON UPDATE CASCADE,
  "date" TEXT NOT NULL,
  "startTime" TEXT NOT NULL,
  "endTime" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'AVAILABLE',
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE "StoreOrder" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL
    REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "userId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "status" TEXT NOT NULL DEFAULT 'PENDING',
  "totalCents" INTEGER NOT NULL DEFAULT 0,
  "notes" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL
);

CREATE TABLE "StoreOrderItem" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "orderId" TEXT NOT NULL
    REFERENCES "StoreOrder"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "productId" TEXT,
  "serviceId" TEXT,
  "quantity" INTEGER NOT NULL DEFAULT 1,
  "unitPriceCents" INTEGER NOT NULL DEFAULT 0,
  "notes" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "Store_type_status_idx" ON "Store"("type", "status");
CREATE INDEX "Store_slug_idx" ON "Store"("slug");
CREATE INDEX "StoreCategory_storeId_order_idx"
  ON "StoreCategory"("storeId", "order");
CREATE INDEX "StoreProduct_storeId_active_featured_idx"
  ON "StoreProduct"("storeId", "active", "featured");
CREATE INDEX "StoreProduct_categoryId_idx" ON "StoreProduct"("categoryId");
CREATE INDEX "StoreService_storeId_active_idx"
  ON "StoreService"("storeId", "active");
CREATE INDEX "StoreProfessional_storeId_active_idx"
  ON "StoreProfessional"("storeId", "active");
CREATE INDEX "StoreAvailabilitySlot_storeId_date_status_idx"
  ON "StoreAvailabilitySlot"("storeId", "date", "status");
CREATE INDEX "StoreAvailabilitySlot_professionalId_idx"
  ON "StoreAvailabilitySlot"("professionalId");
CREATE INDEX "StoreAvailabilitySlot_serviceId_idx"
  ON "StoreAvailabilitySlot"("serviceId");
CREATE INDEX "StoreOrder_storeId_status_idx"
  ON "StoreOrder"("storeId", "status");
CREATE INDEX "StoreOrder_userId_idx" ON "StoreOrder"("userId");
CREATE INDEX "StoreOrderItem_orderId_idx" ON "StoreOrderItem"("orderId");
