INSERT OR IGNORE INTO "User" ("id","name","role","active","updatedAt")
VALUES (
  'flowai-dining-guest',
  'Visitante de mesa',
  'CLIENT',
  1,
  CURRENT_TIMESTAMP
);

CREATE TABLE "StoreDiningGuestOrder" (
  "orderId" TEXT NOT NULL PRIMARY KEY
    REFERENCES "StoreOrder"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "sessionId" TEXT NOT NULL
    REFERENCES "StoreDiningSession"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "expiresAt" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "StoreDiningGuestOrder_session_expiry_idx"
  ON "StoreDiningGuestOrder"("sessionId","expiresAt");
