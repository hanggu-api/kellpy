CREATE TABLE "StoreOrderChatMessage" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "orderId" TEXT NOT NULL
    REFERENCES "StoreOrder"("id") ON DELETE CASCADE,
  "channel" TEXT NOT NULL CHECK ("channel" IN ('STORE', 'COURIER')),
  "senderUserId" TEXT NOT NULL
    REFERENCES "User"("id") ON DELETE CASCADE,
  "body" TEXT NOT NULL CHECK (length(trim("body")) BETWEEN 1 AND 2000),
  "createdAt" TEXT NOT NULL
);

CREATE INDEX "StoreOrderChatMessage_order_channel_created_idx"
  ON "StoreOrderChatMessage"("orderId", "channel", "createdAt");
