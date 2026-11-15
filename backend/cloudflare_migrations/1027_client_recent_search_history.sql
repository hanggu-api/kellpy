CREATE TABLE "ClientRecentSearch" (
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "normalizedQuery" TEXT NOT NULL,
  "query" TEXT NOT NULL,
  "selectedName" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL,
  PRIMARY KEY ("userId", "normalizedQuery")
);

CREATE INDEX "ClientRecentSearch_userId_createdAt_idx"
  ON "ClientRecentSearch"("userId", "createdAt" DESC);

CREATE TABLE "ClientRecentStore" (
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "placeId" TEXT NOT NULL,
  "name" TEXT NOT NULL,
  "address" TEXT NOT NULL,
  "group" TEXT NOT NULL,
  "typesJson" TEXT NOT NULL,
  "lat" REAL,
  "lng" REAL,
  "storeSlug" TEXT,
  "createdAt" TEXT NOT NULL,
  PRIMARY KEY ("userId", "placeId")
);

CREATE INDEX "ClientRecentStore_userId_createdAt_idx"
  ON "ClientRecentStore"("userId", "createdAt" DESC);
