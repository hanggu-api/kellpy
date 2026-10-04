-- Initial database-backed layouts for every registered non-home screen.
-- Existing layouts are preserved; repeating this migration is safe.
WITH screens("key", "title", "audience") AS (
  VALUES
    ('login', 'Entrar na sua conta', 'BOTH'),
    ('register', 'Cadastro', 'BOTH'),
    ('client_profile', 'Perfil do passageiro', 'CLIENT'),
    ('client_history', 'Histórico do passageiro', 'CLIENT'),
    ('client_verification', 'Verificação do passageiro', 'CLIENT'),
    ('client_ride_status', 'Acompanhar corrida', 'CLIENT'),
    ('client_food', 'Comida por perto', 'CLIENT'),
    ('client_pharmacies', 'Farmácias', 'CLIENT'),
    ('client_rating', 'Avaliar corrida', 'CLIENT'),
    ('client_wallet', 'Carteira do passageiro', 'CLIENT'),
    ('client_card_registration', 'Cadastrar cartão', 'CLIENT'),
    ('client_notifications', 'Notificações', 'CLIENT'),
    ('provider_wallet', 'Carteira do motorista', 'PROVIDER'),
    ('provider_activity', 'Atividade do motorista', 'PROVIDER'),
    ('provider_settings', 'Ajustes do motorista', 'PROVIDER'),
    ('provider_verification', 'Verificação do motorista', 'PROVIDER'),
    ('provider_profile', 'Perfil do motorista', 'PROVIDER')
)
INSERT OR IGNORE INTO "HomeLayout"
  ("id", "key", "title", "audience", "fallback", "version", "active", "createdAt", "updatedAt")
SELECT
  'sdui-screen-' || "key", "key", "title", "audience", 1, 1, 1,
  CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM screens;

WITH screens("key", "title") AS (
  VALUES
    ('login', 'Entrar na sua conta'),
    ('register', 'Cadastro'),
    ('client_profile', 'Perfil do passageiro'),
    ('client_history', 'Histórico de viagens'),
    ('client_verification', 'Verificação do passageiro'),
    ('client_ride_status', 'Acompanhar corrida'),
    ('client_food', 'Comida por perto'),
    ('client_pharmacies', 'Farmácias'),
    ('client_rating', 'Avaliar corrida'),
    ('client_wallet', 'Carteira do passageiro'),
    ('client_card_registration', 'Cadastrar cartão'),
    ('client_notifications', 'Notificações'),
    ('provider_wallet', 'Carteira do motorista'),
    ('provider_activity', 'Atividade do motorista'),
    ('provider_settings', 'Ajustes do motorista'),
    ('provider_verification', 'Verificação do motorista'),
    ('provider_profile', 'Perfil do motorista')
), blocks("key", "type", "blockOrder", "title") AS (
  SELECT "key", 'screen_title', 10, "title" FROM screens
  UNION ALL
  SELECT "key", 'native_content', 20, NULL FROM screens
)
INSERT OR IGNORE INTO "HomeBlock"
  ("id", "layoutId", "type", "order", "enabled", "title", "props", "visibleWhen", "createdAt", "updatedAt")
SELECT
  'sdui-' || blocks."key" || '-' || blocks."type",
  layouts."id", blocks."type", blocks."blockOrder", 1, blocks."title", '{}', '{}',
  CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM blocks
JOIN "HomeLayout" AS layouts
  ON layouts."key" = blocks."key"
 AND layouts."id" = 'sdui-screen-' || blocks."key";