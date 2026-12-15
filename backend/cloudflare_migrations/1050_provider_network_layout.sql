UPDATE "HomeLayout"
SET
  "document" = '{"type":"safe_area","props":{"bottom":false},"children":[{"type":"column","props":{"crossAxisAlignment":"stretch"},"children":[{"type":"native_slot","props":{"name":"provider_network_header"}},{"type":"native_slot","props":{"name":"native_content"}},{"type":"native_slot","props":{"name":"provider_network_navigation"}}]}]}',
  "version" = "version" + 1,
  "updatedAt" = CURRENT_TIMESTAMP
WHERE "key" = 'provider_network'
  AND "active" = 1;
