UPDATE "HomeLayout"
SET
  "document" = '{"type":"column","props":{"crossAxisAlignment":"stretch"},"children":[{"type":"native_slot","props":{"name":"store_order_status"}},{"type":"native_slot","props":{"name":"store_order_summary"}},{"type":"native_slot","props":{"name":"store_profile"}},{"type":"native_slot","props":{"name":"store_order_conversations"}},{"type":"native_slot","props":{"name":"store_order_details"}}]}',
  "version" = "version" + 1,
  "updatedAt" = CURRENT_TIMESTAMP
WHERE "key" = 'client_store_orders'
  AND "active" = 1;
