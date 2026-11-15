INSERT OR IGNORE INTO "HomeBlock"
  ("id","layoutId","type","order","enabled","title","props","visibleWhen","createdAt","updatedAt")
VALUES
  ('blk-client-discovery', 'layout-client-home', 'client_discovery', 5, 1,
   'Descubra Kellpy', '{}', '{"requiresNoDestination":true}',
   CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);

UPDATE "HomeBlock"
SET "title"='O que você está procurando?',
    "props"=json_set(
      "props",
      '$.placeholder',
      'Lojas, serviços, produtos ou endereços'
    ),
    "updatedAt"=CURRENT_TIMESTAMP
WHERE "id"='blk-client-destination';

UPDATE "HomeLayout"
SET "version"="version"+1,"updatedAt"=CURRENT_TIMESTAMP
WHERE "id"='layout-client-home';
