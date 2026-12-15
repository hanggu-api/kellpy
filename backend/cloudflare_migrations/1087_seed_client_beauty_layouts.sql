-- Register client beauty screens in the D1 SDUI catalog.
-- Existing layouts are preserved so this migration is safe to re-run.
INSERT OR IGNORE INTO "HomeLayout"
  ("id", "key", "title", "audience", "fallback", "version", "active", "createdAt", "updatedAt", "document")
VALUES
  ('sdui-screen-client-beauty', 'client_beauty', 'Beleza e estética', 'CLIENT', 1, 1, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP,
   '{"type":"column","props":{"crossAxisAlignment":"stretch"},"children":[{"type":"native_slot","props":{"name":"native_content"}}]}'),
  ('sdui-screen-client-beauty-store', 'client_beauty_store', 'Estabelecimento de beleza', 'CLIENT', 1, 1, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP,
   '{"type":"column","props":{"crossAxisAlignment":"stretch"},"children":[{"type":"native_slot","props":{"name":"native_content"}}]}'),
  ('sdui-screen-client-beauty-booking', 'client_beauty_booking', 'Agendar serviço', 'CLIENT', 1, 1, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP,
   '{"type":"column","props":{"crossAxisAlignment":"stretch"},"children":[{"type":"native_slot","props":{"name":"native_content"}}]}');
