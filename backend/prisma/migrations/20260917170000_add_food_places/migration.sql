-- CreateTable
CREATE TABLE "FoodPlace" (
    "id" TEXT NOT NULL,
    "sourceId" TEXT NOT NULL,
    "sourceUrl" TEXT NOT NULL,
    "fetchedAt" TIMESTAMP(3) NOT NULL,
    "name" TEXT NOT NULL,
    "category" TEXT NOT NULL,
    "cuisine" TEXT,
    "address" TEXT NOT NULL,
    "neighborhood" TEXT,
    "city" TEXT NOT NULL DEFAULT 'Imperatriz',
    "state" TEXT NOT NULL DEFAULT 'MA',
    "zipCode" TEXT,
    "phone" TEXT,
    "whatsapp" TEXT,
    "website" TEXT,
    "instagram" TEXT,
    "logoUrl" TEXT,
    "imageUrl" TEXT,
    "openingHours" TEXT,
    "lat" DOUBLE PRECISION NOT NULL,
    "lng" DOUBLE PRECISION NOT NULL,
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "FoodPlace_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "FoodPlace_sourceId_key" ON "FoodPlace"("sourceId");

-- CreateIndex
CREATE INDEX "FoodPlace_city_active_category_idx" ON "FoodPlace"("city", "active", "category");

-- CreateIndex
CREATE INDEX "FoodPlace_lat_lng_idx" ON "FoodPlace"("lat", "lng");

-- Acesso exclusivo pelo backend autenticado, sem exposição pública via PostgREST.
ALTER TABLE "FoodPlace" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "FoodPlace" ADD CONSTRAINT "FoodPlace_coordinates_check"
  CHECK ("lat" BETWEEN -90 AND 90 AND "lng" BETWEEN -180 AND 180);

