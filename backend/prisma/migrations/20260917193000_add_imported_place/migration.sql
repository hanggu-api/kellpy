-- CreateTable
CREATE TABLE "ImportedPlace" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "address" TEXT NOT NULL,
    "neighborhood" TEXT,
    "city" TEXT NOT NULL DEFAULT 'Imperatriz',
    "state" TEXT NOT NULL DEFAULT 'MA',
    "postcode" TEXT,
    "lat" DOUBLE PRECISION NOT NULL,
    "lng" DOUBLE PRECISION NOT NULL,
    "category" TEXT NOT NULL,
    "phone" TEXT,
    "website" TEXT,
    "openingHours" TEXT,
    "source" TEXT NOT NULL DEFAULT 'import',
    "cityContext" TEXT NOT NULL DEFAULT 'Imperatriz-MA',
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "ImportedPlace_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "ImportedPlace_city_category_idx" ON "ImportedPlace"("city", "category");

-- CreateIndex
CREATE INDEX "ImportedPlace_lat_lng_idx" ON "ImportedPlace"("lat", "lng");

-- CreateIndex
CREATE INDEX "ImportedPlace_category_idx" ON "ImportedPlace"("category");
