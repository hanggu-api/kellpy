UPDATE "AppAppearance"
SET "config" = json_set(
      "config",
      '$.background', '#FFFFFF',
      '$.surface', '#FFFFFF',
      '$.border', '#FFFFFF'
    ),
    "version" = "version" + 1,
    "updatedAt" = CURRENT_TIMESTAMP
WHERE "audience" = 'CLIENT';

UPDATE "HomeLayout"
SET "document" = json_set(
      "document",
      '$.props.locationTop', 12,
      '$.props.locationLeft', 2,
      '$.props.locationRight', 72,
      '$.props.locationHeight', 52,
      '$.props.locationRadius', 18,
      '$.props.locationSurface', '#FFFFFF'
    ),
    "version" = "version" + 1,
    "updatedAt" = CURRENT_TIMESTAMP
WHERE "key" = 'client_home';
