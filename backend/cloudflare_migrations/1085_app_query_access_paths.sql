CREATE INDEX IF NOT EXISTS "Notification_user_created_idx"
  ON "Notification"("userId","createdAt" DESC);

CREATE INDEX IF NOT EXISTS "StoreOrder_user_created_idx"
  ON "StoreOrder"("userId","createdAt" DESC);

CREATE INDEX IF NOT EXISTS "ServiceRequest_provider_created_id_idx"
  ON "ServiceRequest"("providerId","createdAt" DESC,"id" DESC);

CREATE INDEX IF NOT EXISTS "ServiceRequest_client_created_id_idx"
  ON "ServiceRequest"("clientId","createdAt" DESC,"id" DESC);

CREATE INDEX IF NOT EXISTS "ImportedPlace_city_active_lat_lng_idx"
  ON "ImportedPlace"("city","active","lat","lng");
