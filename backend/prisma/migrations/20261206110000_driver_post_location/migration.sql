ALTER TABLE "DriverPost"
ADD COLUMN "locationLat" DOUBLE PRECISION,
ADD COLUMN "locationLng" DOUBLE PRECISION;

ALTER TABLE "DriverPost"
ADD CONSTRAINT "DriverPost_location_coordinates_check"
CHECK (
  ("locationLat" IS NULL AND "locationLng" IS NULL)
  OR (
    "locationLat" IS NOT NULL
    AND "locationLng" IS NOT NULL
    AND
    "locationLat" BETWEEN -90 AND 90
    AND "locationLng" BETWEEN -180 AND 180
  )
);
