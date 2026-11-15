CREATE TABLE IF NOT EXISTS "DishIllustrationCache" (
  "cacheKey" TEXT NOT NULL PRIMARY KEY,
  "resultsJson" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS "DishIllustrationCache_expiresAt_idx"
  ON "DishIllustrationCache" ("expiresAt");

CREATE TABLE IF NOT EXISTS "DishIllustrationSearchRateLimit" (
  "clientKey" TEXT NOT NULL PRIMARY KEY,
  "windowStart" TEXT NOT NULL,
  "requestCount" INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS "DishIllustrationSearchRateLimit_windowStart_idx"
  ON "DishIllustrationSearchRateLimit" ("windowStart");
