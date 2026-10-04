-- Server-Driven UI: tabelas do layout das Homes no D1 (SQLite).
-- Espelha os models HomeLayout/HomeBlock do Prisma (Postgres). O Worker lê
-- daqui; se estiver vazio, devolve o layout padrão e a Home não quebra.
-- O conteúdo inicial das Homes está em 0004_server_driven_ui_seed.sql.
CREATE TABLE IF NOT EXISTS "HomeLayout" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "key" TEXT NOT NULL UNIQUE,
  "title" TEXT NOT NULL,
  "audience" TEXT NOT NULL DEFAULT 'CLIENT',
  "fallback" INTEGER NOT NULL DEFAULT 1,
  "version" INTEGER NOT NULL DEFAULT 1,
  "active" INTEGER NOT NULL DEFAULT 1,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "HomeLayout_audience_active_idx" ON "HomeLayout" ("audience", "active");

CREATE TABLE IF NOT EXISTS "HomeBlock" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "layoutId" TEXT NOT NULL,
  "type" TEXT NOT NULL,
  "order" INTEGER NOT NULL,
  "enabled" INTEGER NOT NULL DEFAULT 1,
  "title" TEXT,
  "props" TEXT NOT NULL DEFAULT '{}',
  "visibleWhen" TEXT NOT NULL DEFAULT '{}',
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY ("layoutId") REFERENCES "HomeLayout"("id") ON DELETE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS "HomeBlock_layoutId_type_order_key" ON "HomeBlock" ("layoutId", "type", "order");
CREATE INDEX IF NOT EXISTS "HomeBlock_layoutId_enabled_order_idx" ON "HomeBlock" ("layoutId", "enabled", "order");
