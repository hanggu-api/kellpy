CREATE TABLE IF NOT EXISTS "AppRouteLink" (
  "id" TEXT PRIMARY KEY,
  "key" TEXT NOT NULL UNIQUE,
  "sourcePath" TEXT NOT NULL,
  "targetPath" TEXT NOT NULL,
  "targetQuery" TEXT NOT NULL DEFAULT '{}',
  "audience" TEXT NOT NULL DEFAULT 'PUBLIC',
  "enabled" INTEGER NOT NULL DEFAULT 1,
  "description" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT (datetime('now')),
  "updatedAt" TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS "AppRouteLink_sourcePath_idx"
  ON "AppRouteLink"("sourcePath");
CREATE INDEX IF NOT EXISTS "AppRouteLink_enabled_idx"
  ON "AppRouteLink"("enabled");

INSERT OR IGNORE INTO "AppRouteLink"
  ("id", "key", "sourcePath", "targetPath", "targetQuery", "audience", "enabled", "description")
VALUES
  ('route_client_request_car', 'client.request_car', '/client/request-car', '/client/home', '{"rideRequest":"carro"}', 'CLIENT', 1, 'Solicitar corrida de carro'),
  ('route_client_request_moto', 'client.request_moto', '/client/request-moto', '/client/home', '{"rideRequest":"moto"}', 'CLIENT', 1, 'Solicitar corrida de moto'),
  ('route_client_storefront', 'client.storefront', '/loja', '/loja', '{}', 'PUBLIC', 1, 'Abrir página pública ou vitrine da loja'),
  ('route_client_store_order', 'client.store_order', '/client/store-order', '/client/store-orders', '{}', 'CLIENT', 1, 'Acompanhar pedido de loja'),
  ('route_client_ride_tracking', 'client.ride_tracking', '/client/ride-tracking', '/client/ride-details', '{}', 'CLIENT', 1, 'Acompanhar corrida ativa');
