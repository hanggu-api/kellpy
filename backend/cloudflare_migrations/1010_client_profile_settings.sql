ALTER TABLE "User"
  ADD COLUMN "pushNotificationsEnabled" INTEGER NOT NULL DEFAULT 1
  CHECK ("pushNotificationsEnabled" IN (0, 1));

CREATE TABLE "UserSession" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "deviceId" TEXT NOT NULL,
  "deviceName" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL,
  "expiresAt" TEXT NOT NULL,
  "revokedAt" TEXT
);

CREATE INDEX "UserSession_user_active_expiry_idx"
  ON "UserSession"("userId", "revokedAt", "expiresAt");
CREATE INDEX "UserSession_user_device_revoked_idx"
  ON "UserSession"("userId", "deviceId", "revokedAt");
