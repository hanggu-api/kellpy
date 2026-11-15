INSERT OR IGNORE INTO "HomeLayout"
  ("id", "key", "title", "audience", "fallback", "version", "active", "createdAt", "updatedAt")
VALUES
  ('sdui-screen-client_ride_chat', 'client_ride_chat', 'Chat da corrida', 'CLIENT', 1, 1, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);

UPDATE "HomeLayout"
SET
  "document" = '{
    "type": "column",
    "props": {"crossAxisAlignment": "stretch"},
    "children": [
      {
        "type": "native_slot",
        "props": {"name": "ride_chat_header"}
      },
      {
        "type": "expanded",
        "children": [
          {
            "type": "native_slot",
            "props": {"name": "ride_chat_messages"}
          }
        ]
      },
      {
        "type": "native_slot",
        "props": {"name": "ride_chat_composer"}
      }
    ]
  }',
  "version" = "version" + 1,
  "updatedAt" = CURRENT_TIMESTAMP
WHERE "key" = 'client_ride_chat'
  AND "active" = 1
  AND "document" IS NULL;
