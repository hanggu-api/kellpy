-- Server-Driven UI: layout das Homes versionado no banco.
CREATE TYPE "LayoutAudience" AS ENUM ('CLIENT', 'PROVIDER', 'BOTH');

CREATE TABLE "HomeLayout" (
    "id" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "audience" "LayoutAudience" NOT NULL DEFAULT 'CLIENT',
    "fallback" BOOLEAN NOT NULL DEFAULT true,
    "version" INTEGER NOT NULL DEFAULT 1,
    "active" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "HomeLayout_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "HomeBlock" (
    "id" TEXT NOT NULL,
    "layoutId" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "order" INTEGER NOT NULL,
    "enabled" BOOLEAN NOT NULL DEFAULT true,
    "title" TEXT,
    "props" JSONB NOT NULL DEFAULT '{}',
    "visibleWhen" JSONB NOT NULL DEFAULT '{}',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "HomeBlock_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "HomeLayout_key_key" ON "HomeLayout"("key");
CREATE INDEX "HomeLayout_audience_active_idx" ON "HomeLayout"("audience", "active");
CREATE UNIQUE INDEX "HomeBlock_layoutId_type_order_key" ON "HomeBlock"("layoutId", "type", "order");
CREATE INDEX "HomeBlock_layoutId_enabled_order_idx" ON "HomeBlock"("layoutId", "enabled", "order");

ALTER TABLE "HomeBlock" ADD CONSTRAINT "HomeBlock_layoutId_fkey"
    FOREIGN KEY ("layoutId") REFERENCES "HomeLayout"("id") ON DELETE CASCADE ON UPDATE CASCADE;
