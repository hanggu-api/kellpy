-- Seed safe native-content documents for every screen outside the Home layouts.
-- Existing screen layouts are preserved; client_home/provider_home remain on
-- the dedicated Home layout path.
WITH "screen_seed" ("screen_key", "title", "document") AS (
  VALUES
    ('login', 'Entrar na sua conta', NULL),
    ('register', 'Cadastro', NULL),
    ('public_home', 'Início', NULL),
    ('public_ride_tracking', 'Acompanhar viagem compartilhada', NULL),
    ('store_cart', 'Sacola', NULL),
    ('store_public_home', 'Lojas', NULL),
    ('client_explore', 'Explorar', NULL),
    ('client_favorites', 'Favoritos', NULL),
    ('client_favorite_drivers', 'Motoristas favoritos', NULL),
    ('client_trusted_contacts', 'Contatos de confiança', NULL),
    ('client_store_orders', 'Pedidos', NULL),
    ('client_card_payment', 'Pagamento da viagem', NULL),
    ('client_payment_methods', 'Cartões de pagamento', NULL),
    ('client_ride_details', 'Detalhes da viagem', NULL),
    ('client_profile', 'Perfil do passageiro', NULL),
    ('client_history', 'Histórico do passageiro', NULL),
    ('client_verification', 'Verificação do passageiro', NULL),
    (
      'client_ride_status',
      'Acompanhar corrida',
      '{"type":"stack","props":{"fit":"expand"},"children":[{"type":"positioned","props":{"fill":true},"visibleWhen":{"trackingChatOpen":false},"children":[{"type":"column","children":[{"type":"expanded","props":{"flex":3},"children":[{"type":"native_slot","props":{"name":"ride_map"}}]},{"type":"expanded","props":{"flex":7},"children":[{"type":"scroll_view","children":[{"type":"column","children":[{"type":"native_slot","props":{"name":"ride_pickup_photo"},"visibleWhen":{"pickupPhotoVisible":true}},{"type":"native_slot","props":{"name":"ride_status_panel"}}]}]}]}]}]},{"type":"positioned","props":{"fill":true},"visibleWhen":{"trackingChatOpen":true},"children":[{"type":"native_slot","props":{"name":"ride_chat"}}]}]}'
    ),
    (
      'client_ride_chat',
      'Chat da corrida',
      '{"type":"column","props":{"crossAxisAlignment":"stretch"},"children":[{"type":"native_slot","props":{"name":"ride_chat_header"}},{"type":"expanded","children":[{"type":"native_slot","props":{"name":"ride_chat_messages"}}]},{"type":"native_slot","props":{"name":"ride_chat_composer"}}]}'
    ),
    (
      'storefront',
      'Loja',
      NULL
    ),
    ('client_food', 'Comida por perto', NULL),
    ('client_pharmacies', 'Farmácias', NULL),
    ('client_rating', 'Avaliar corrida', NULL),
    ('client_wallet', 'Carteira do passageiro', NULL),
    ('client_card_registration', 'Cadastrar cartão', NULL),
    ('client_notifications', 'Notificações', NULL),
    ('provider_wallet', 'Carteira do motorista', NULL),
    ('provider_network', 'Rede de motoristas', NULL),
    ('provider_notifications', 'Notificações do motorista', NULL),
    (
      'provider_ride_chat',
      'Chat da corrida',
      '{"type":"column","props":{"crossAxisAlignment":"stretch"},"children":[{"type":"native_slot","props":{"name":"ride_chat_header"}},{"type":"expanded","children":[{"type":"native_slot","props":{"name":"ride_chat_messages"}}]},{"type":"native_slot","props":{"name":"ride_chat_composer"}}]}'
    ),
    ('provider_rating', 'Avaliar passageiro', NULL),
    ('provider_storefront', 'Painel do estabelecimento', NULL),
    ('provider_point_charge', 'Cobrança Point', NULL),
    ('provider_activity', 'Atividade do motorista', NULL),
    ('provider_settings', 'Ajustes do motorista', NULL),
    ('provider_verification', 'Verificação do motorista', NULL),
    ('provider_profile', 'Perfil do motorista', NULL),
    ('provider_point', 'Configuração do Mercado Pago Point', NULL),
    ('store_owner_home', 'Início do estabelecimento', NULL),
    ('delivery_driver_home', 'Início do entregador', NULL),
    ('delivery_driver_profile', 'Perfil do entregador', NULL)
)
INSERT OR IGNORE INTO "HomeLayout"
  ("id", "key", "title", "audience", "fallback", "version", "active", "createdAt", "updatedAt", "document")
SELECT
  'sdui-screen-' || "screen_key",
  "screen_key",
  "title",
  'BOTH',
  1,
  1,
  1,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP,
  COALESCE(
    "document",
    '{"type":"column","props":{"crossAxisAlignment":"stretch"},"children":[{"type":"native_slot","props":{"name":"native_content"}}]}'
  )
FROM "screen_seed";
