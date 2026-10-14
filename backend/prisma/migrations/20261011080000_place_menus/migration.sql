CREATE TABLE "PlaceMenu" (
    "id" TEXT NOT NULL,
    "placeKey" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "lat" DOUBLE PRECISION,
    "lng" DOUBLE PRECISION,
    "payload" JSONB NOT NULL,
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "PlaceMenu_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "PlaceMenu_placeKey_key" ON "PlaceMenu"("placeKey");

-- CreateIndex
CREATE INDEX "PlaceMenu_lat_lng_idx" ON "PlaceMenu"("lat", "lng");