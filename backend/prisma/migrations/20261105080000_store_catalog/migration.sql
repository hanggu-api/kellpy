CREATE TABLE "Store" (
    "id" TEXT NOT NULL,
    "placeId" TEXT NOT NULL,
    "slug" TEXT NOT NULL,
    "type" TEXT NOT NULL DEFAULT 'generic',
    "status" TEXT NOT NULL DEFAULT 'active',
    "name" TEXT NOT NULL,
    "description" TEXT,
    "whatsapp" TEXT,
    "deliveryEnabled" BOOLEAN NOT NULL DEFAULT false,
    "bookingEnabled" BOOLEAN NOT NULL DEFAULT false,
    "heroImage" TEXT,
    "coverImage" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "Store_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "StoreCategory" (
    "id" TEXT NOT NULL,
    "storeId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "slug" TEXT NOT NULL,
    "order" INTEGER NOT NULL DEFAULT 0,
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "StoreCategory_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "StoreProduct" (
    "id" TEXT NOT NULL,
    "storeId" TEXT NOT NULL,
    "categoryId" TEXT,
    "name" TEXT NOT NULL,
    "description" TEXT,
    "priceCents" INTEGER NOT NULL,
    "imageUrl" TEXT,
    "featured" BOOLEAN NOT NULL DEFAULT false,
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "StoreProduct_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "StoreService" (
    "id" TEXT NOT NULL,
    "storeId" TEXT NOT NULL,
    "professionalId" TEXT,
    "name" TEXT NOT NULL,
    "description" TEXT,
    "priceCents" INTEGER NOT NULL,
    "durationMinutes" INTEGER NOT NULL DEFAULT 30,
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "StoreService_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "StoreProfessional" (
    "id" TEXT NOT NULL,
    "storeId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "role" TEXT NOT NULL,
    "bio" TEXT,
    "photoUrl" TEXT,
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "StoreProfessional_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "StoreAvailabilitySlot" (
    "id" TEXT NOT NULL,
    "storeId" TEXT NOT NULL,
    "professionalId" TEXT,
    "serviceId" TEXT,
    "date" TIMESTAMP(3) NOT NULL,
    "startTime" TEXT NOT NULL,
    "endTime" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'AVAILABLE',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "StoreAvailabilitySlot_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "StoreOrder" (
    "id" TEXT NOT NULL,
    "storeId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'PENDING',
    "totalCents" INTEGER NOT NULL DEFAULT 0,
    "notes" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "StoreOrder_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "StoreOrderItem" (
    "id" TEXT NOT NULL,
    "orderId" TEXT NOT NULL,
    "productId" TEXT,
    "serviceId" TEXT,
    "quantity" INTEGER NOT NULL DEFAULT 1,
    "unitPriceCents" INTEGER NOT NULL DEFAULT 0,
    "notes" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "StoreOrderItem_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "Store_placeId_key" ON "Store"("placeId");
CREATE UNIQUE INDEX "Store_slug_key" ON "Store"("slug");
CREATE INDEX "Store_type_status_idx" ON "Store"("type", "status");
CREATE INDEX "Store_slug_idx" ON "Store"("slug");
CREATE UNIQUE INDEX "StoreCategory_storeId_slug_key" ON "StoreCategory"("storeId", "slug");
CREATE INDEX "StoreCategory_storeId_order_idx" ON "StoreCategory"("storeId", "order");
CREATE INDEX "StoreProduct_storeId_active_featured_idx" ON "StoreProduct"("storeId", "active", "featured");
CREATE INDEX "StoreProduct_categoryId_idx" ON "StoreProduct"("categoryId");
CREATE INDEX "StoreService_storeId_active_idx" ON "StoreService"("storeId", "active");
CREATE INDEX "StoreProfessional_storeId_active_idx" ON "StoreProfessional"("storeId", "active");
CREATE INDEX "StoreAvailabilitySlot_storeId_date_status_idx" ON "StoreAvailabilitySlot"("storeId", "date", "status");
CREATE INDEX "StoreAvailabilitySlot_professionalId_idx" ON "StoreAvailabilitySlot"("professionalId");
CREATE INDEX "StoreAvailabilitySlot_serviceId_idx" ON "StoreAvailabilitySlot"("serviceId");
CREATE INDEX "StoreOrder_storeId_status_idx" ON "StoreOrder"("storeId", "status");
CREATE INDEX "StoreOrder_userId_idx" ON "StoreOrder"("userId");
CREATE INDEX "StoreOrderItem_orderId_idx" ON "StoreOrderItem"("orderId");

ALTER TABLE "Store" ADD CONSTRAINT "Store_placeId_fkey"
    FOREIGN KEY ("placeId") REFERENCES "ImportedPlace"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "StoreCategory" ADD CONSTRAINT "StoreCategory_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "StoreProduct" ADD CONSTRAINT "StoreProduct_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "StoreProduct" ADD CONSTRAINT "StoreProduct_categoryId_fkey"
    FOREIGN KEY ("categoryId") REFERENCES "StoreCategory"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "StoreService" ADD CONSTRAINT "StoreService_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "StoreService" ADD CONSTRAINT "StoreService_professionalId_fkey"
    FOREIGN KEY ("professionalId") REFERENCES "StoreProfessional"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "StoreProfessional" ADD CONSTRAINT "StoreProfessional_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "StoreAvailabilitySlot" ADD CONSTRAINT "StoreAvailabilitySlot_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "StoreAvailabilitySlot" ADD CONSTRAINT "StoreAvailabilitySlot_professionalId_fkey"
    FOREIGN KEY ("professionalId") REFERENCES "StoreProfessional"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "StoreAvailabilitySlot" ADD CONSTRAINT "StoreAvailabilitySlot_serviceId_fkey"
    FOREIGN KEY ("serviceId") REFERENCES "StoreService"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "StoreOrder" ADD CONSTRAINT "StoreOrder_storeId_fkey"
    FOREIGN KEY ("storeId") REFERENCES "Store"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "StoreOrder" ADD CONSTRAINT "StoreOrder_userId_fkey"
    FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "StoreOrderItem" ADD CONSTRAINT "StoreOrderItem_orderId_fkey"
    FOREIGN KEY ("orderId") REFERENCES "StoreOrder"("id") ON DELETE CASCADE ON UPDATE CASCADE;
