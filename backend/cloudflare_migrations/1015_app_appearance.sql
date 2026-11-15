CREATE TABLE IF NOT EXISTS "AppAppearance" (
  "audience" TEXT NOT NULL PRIMARY KEY CHECK ("audience" IN ('CLIENT', 'PROVIDER')),
  "config" TEXT NOT NULL,
  "version" INTEGER NOT NULL DEFAULT 1,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT OR IGNORE INTO "AppAppearance" ("audience", "config", "version")
VALUES
  ('CLIENT', '{"primary":"#6C06A3","background":"#FFFFFF","surface":"#FFFFFF","text":"#111111","muted":"#6B6B6B","border":"#E2E2E2","buttonRadius":14,"cardRadius":22,"inputRadius":14,"buttonHeight":52}', 1),
  ('PROVIDER', '{"primary":"#000000","background":"#FFFFFF","surface":"#FFFFFF","text":"#111111","muted":"#6B6B6B","border":"#E2E2E2","buttonRadius":14,"cardRadius":22,"inputRadius":14,"buttonHeight":52}', 1);
