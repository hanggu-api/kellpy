CREATE TABLE IF NOT EXISTS "Notification" (
  "id" TEXT PRIMARY KEY NOT NULL,
  "userId" TEXT NOT NULL,
  "type" TEXT NOT NULL,
  "title" TEXT NOT NULL,
  "body" TEXT NOT NULL,
  "serviceId" TEXT,
  "vehicleType" TEXT,
  "vehicleModel" TEXT,
  "vehicleColor" TEXT,
  "vehiclePlate" TEXT,
  "amount" REAL,
  "metadata" TEXT,
  "readAt" TEXT,
  "createdAt" TEXT NOT NULL,
  FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS "Notification_userId_readAt_createdAt_idx" ON "Notification"("userId", "readAt", "createdAt");
CREATE INDEX IF NOT EXISTS "Notification_serviceId_createdAt_idx" ON "Notification"("serviceId", "createdAt");
