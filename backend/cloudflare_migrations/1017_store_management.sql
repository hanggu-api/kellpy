-- Gestão de lojas: vínculo de administradores e métricas de uso.
CREATE TABLE IF NOT EXISTS "StoreAdmin" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "ImportedPlace"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("storeId"),
  UNIQUE ("userId")
);

CREATE INDEX IF NOT EXISTS "StoreAdmin_storeId_idx" ON "StoreAdmin"("storeId");
CREATE INDEX IF NOT EXISTS "StoreAdmin_userId_idx" ON "StoreAdmin"("userId");

CREATE TABLE IF NOT EXISTS "StoreAnalyticsEvent" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "storeId" TEXT NOT NULL REFERENCES "ImportedPlace"("id") ON DELETE CASCADE,
  "eventType" TEXT NOT NULL,
  "userId" TEXT,
  "sessionId" TEXT,
  "metadata" TEXT,
  "ipHash" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "StoreAnalyticsEvent_storeId_createdAt_idx"
  ON "StoreAnalyticsEvent"("storeId", "createdAt");
CREATE INDEX IF NOT EXISTS "StoreAnalyticsEvent_storeId_eventType_idx"
  ON "StoreAnalyticsEvent"("storeId", "eventType");
