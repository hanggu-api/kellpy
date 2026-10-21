CREATE TABLE "PublicPlaceLink" (
    "id" TEXT NOT NULL,
    "slug" TEXT NOT NULL,
    "placeId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "address" TEXT NOT NULL,
    "group" TEXT NOT NULL,
    "category" TEXT,
    "types" TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[],
    "lat" DOUBLE PRECISION,
    "lng" DOUBLE PRECISION,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "PublicPlaceLink_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "PublicPlaceLink_slug_key" ON "PublicPlaceLink"("slug");
CREATE UNIQUE INDEX "PublicPlaceLink_placeId_key" ON "PublicPlaceLink"("placeId");
