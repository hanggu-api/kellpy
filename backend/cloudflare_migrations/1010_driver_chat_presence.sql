CREATE TABLE "DriverNetworkPresence" (
  "providerId" TEXT NOT NULL PRIMARY KEY REFERENCES "Provider"("id") ON DELETE CASCADE,
  "lastSeenAt" TEXT NOT NULL,
  "isOnline" INTEGER NOT NULL DEFAULT 0 CHECK ("isOnline" IN (0, 1)),
  "typingTargetId" TEXT,
  "typingUntil" TEXT
);
CREATE INDEX "DriverNetworkPresence_online_lastSeen_idx"
  ON "DriverNetworkPresence"("isOnline", "lastSeenAt");
