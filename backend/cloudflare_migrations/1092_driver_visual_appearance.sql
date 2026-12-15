UPDATE "AppAppearance"
SET "config" = json_set(
      "config",
      '$.primary', '#4B67CA',
      '$.background', '#FFFFFF',
      '$.surface', '#FFFFFF',
      '$.text', '#111111',
      '$.muted', '#6B6B6B',
      '$.border', '#FFFFFF',
      '$.buttonRadius', 16,
      '$.cardRadius', 22,
      '$.inputRadius', 16,
      '$.buttonHeight', 52
    ),
    "version" = "version" + 1,
    "updatedAt" = CURRENT_TIMESTAMP
WHERE "audience" = 'PROVIDER';
