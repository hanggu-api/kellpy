-- Add Translation model for dynamic i18n
CREATE TABLE "Translation" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "locale" VARCHAR(10) NOT NULL,
    "key" VARCHAR(200) NOT NULL,
    "value" TEXT NOT NULL,
    "context" VARCHAR(100),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "Translation_pkey" PRIMARY KEY ("id")
);

-- Unique constraint for locale + key
CREATE UNIQUE INDEX "Translation_locale_key_key" ON "Translation"("locale", "key");

-- Index for faster locale queries
CREATE INDEX "Translation_locale_idx" ON "Translation"("locale");

-- Insert base translations from ARB files
-- These will be populated via seed script