-- Conteudo inicial das Homes (Server-Driven UI).
-- Idempotente: limpa e recria os dois layouts. Rodar de novo nao faz mal.
-- A partir daqui o app e o painel admin leem do banco. Para alterar textos,
-- cores, ordem ou ativar/desativar blocos, use o painel admin
-- (PUT /api/v1/layout/home), que incrementa a versao a cada publicacao.

DELETE FROM "HomeBlock";
DELETE FROM "HomeLayout";

INSERT INTO "HomeLayout" ("id","key","title","audience","fallback","version","active","createdAt","updatedAt")
VALUES
  ('layout-client-home',   'client_home',   'Home do passageiro', 'CLIENT',   1, 1, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('layout-provider-home', 'provider_home', 'Home do motorista',   'PROVIDER', 1, 1, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);

-- Home do passageiro
INSERT INTO "HomeBlock" ("id","layoutId","type","order","enabled","title","props","visibleWhen","createdAt","updatedAt") VALUES
  ('blk-client-destination', 'layout-client-home', 'destination', 10, 1, 'Para onde vamos?',
   '{"placeholder":"Digite o destino","cta":"Buscar locais"}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-client-route', 'layout-client-home', 'route_summary', 20, 1, 'Resumo da rota',
   '{"showDistance":true,"showDuration":true}', '{"requiresDestination":true}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-client-rides', 'layout-client-home', 'ride_options', 30, 1, 'Escolha seu meio de transporte',
   '{"options":[{"key":"carro","label":"Carro","icon":"directions_car","color":"#1565C0","enabled":true},{"key":"moto","label":"Moto","icon":"two_wheeler","color":"#0B8F72","enabled":true}],"selectionHint":"Preço calculado pela rota"}',
   '{"requiresDestination":true}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-client-payment', 'layout-client-home', 'payment_selector', 40, 1, 'Forma de pagamento',
   '{"methods":[{"key":"DIRECT","label":"Direto","icon":"cash","enabled":true},{"key":"PIX","label":"Pix","icon":"pix","enabled":true},{"key":"CARD","label":"Cartão","icon":"credit_card","enabled":true},{"key":"CASH","label":"Dinheiro","icon":"cash","enabled":true}],"defaultMethod":"PIX"}',
   '{"requiresDestination":true}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);

-- Home do motorista
INSERT INTO "HomeBlock" ("id","layoutId","type","order","enabled","title","props","visibleWhen","createdAt","updatedAt") VALUES
  ('blk-provider-toggle', 'layout-provider-home', 'availability_toggle', 10, 1, 'Disponibilidade',
   '{"onlineLabel":"VOCÊ ESTÁ ONLINE","offlineLabel":"VOCÊ ESTÁ OFFLINE"}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-provider-earnings', 'layout-provider-home', 'earnings_summary', 20, 1, 'Ganhos de hoje',
   '{"showTrips":true,"showAverage":true,"color":"#0B8F72"}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-provider-offers', 'layout-provider-home', 'offer_feed', 30, 1, 'Chamadas por perto',
   '{"searchingText":"Procurando corridas na sua área…","pollSeconds":10,"radiusKm":20}',
   '{"requiresAvailable":true}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-provider-offer-modal', 'layout-provider-home', 'offer_modal', 40, 1, 'Modal de oferta',
   '{"mapFlex":5,"cardFlex":1,"cardAtTop":false,"declineWidth":110,"buttonHeight":54,"showFareCard":true,"showFinancialSummary":true}',
   '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);

-- Perfil do motorista: primeiro exemplo de tela inteira desenhada por blocos.
-- Sem este registro o app usa a versão fixa em Dart (comportamento atual).
INSERT INTO "HomeLayout" ("id","key","title","audience","fallback","version","active","createdAt","updatedAt")
VALUES ('layout-provider-profile', 'provider_profile', 'Perfil do motorista', 'PROVIDER', 1, 1, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);

INSERT INTO "HomeBlock" ("id","layoutId","type","order","enabled","title","props","visibleWhen","createdAt","updatedAt") VALUES
  ('blk-prof-title',  'layout-provider-profile', 'screen_title', 10, 1, 'Perfil e veículo', '{}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-intro', 'layout-provider-profile', 'text_block',   20, 1, NULL,
   '{"text":"Seu veículo determina quais viagens você recebe.","style":"body"}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-space', 'layout-provider-profile', 'spacer',       30, 1, NULL, '{"size":16}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-veh',   'layout-provider-profile', 'select',       40, 1, NULL,
   '{"name":"vehicle","label":"Tipo de veículo","error":"Selecione carro ou moto","options":[{"key":"carro","label":"Carro","enabled":true},{"key":"moto","label":"Moto","enabled":true}]}',
   '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-model', 'layout-provider-profile', 'field',        50, 1, NULL, '{"name":"vehicleModel","label":"Modelo do veículo","maxLength":80}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-color', 'layout-provider-profile', 'field',        60, 1, NULL, '{"name":"vehicleColor","label":"Cor","maxLength":40}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-plate', 'layout-provider-profile', 'field',        70, 1, NULL, '{"name":"vehiclePlate","label":"Placa","maxLength":10,"uppercase":true,"keyboard":"plate"}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-radius','layout-provider-profile', 'field',        80, 1, NULL, '{"name":"radius","label":"Raio de atendimento (km)","keyboard":"number"}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-bio',   'layout-provider-profile', 'field',        90, 1, NULL, '{"name":"bio","label":"Sobre você","maxLength":500,"maxLines":3}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('blk-prof-save',  'layout-provider-profile', 'action_button',100, 1, NULL,
   '{"action":"save_profile","label":"Salvar perfil e veículo","labelSaving":"Salvando…"}', '{}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);
