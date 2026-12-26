-- Add Translation model for dynamic i18n
CREATE TABLE IF NOT EXISTS "Translation" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "locale" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "value" TEXT NOT NULL,
    "context" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Unique constraint for locale + key
CREATE UNIQUE INDEX IF NOT EXISTS "Translation_locale_key_unique" ON "Translation"("locale", "key");

-- Index for faster locale queries
CREATE INDEX IF NOT EXISTS "Translation_locale_idx" ON "Translation"("locale");