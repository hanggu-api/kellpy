CREATE TABLE IF NOT EXISTS "StoreBusinessTemplate" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "name" TEXT NOT NULL,
  "capabilitiesJson" TEXT NOT NULL,
  "questionsJson" TEXT NOT NULL,
  "active" INTEGER NOT NULL DEFAULT 1,
  "sortOrder" INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS "StoreBusinessCategory" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "name" TEXT NOT NULL,
  "groupName" TEXT NOT NULL,
  "searchTerms" TEXT NOT NULL DEFAULT '',
  "templateId" TEXT NOT NULL REFERENCES "StoreBusinessTemplate"("id"),
  "active" INTEGER NOT NULL DEFAULT 1,
  "sortOrder" INTEGER NOT NULL DEFAULT 0
);

INSERT OR IGNORE INTO "StoreBusinessTemplate"
  ("id","name","capabilitiesJson","questionsJson","sortOrder")
VALUES
  ('commerce','Produtos e pedidos',
   '["products","orders","pickup","delivery"]',
   '[{"key":"delivery_radius_km","label":"Até quantos quilômetros você entrega?","type":"number","required":true,"capability":"delivery","min":1,"max":100}]',
   1),
  ('appointments','Agendamentos e serviços',
   '["appointments","quotes","at_home"]',
   '[{"key":"attendance_modes","label":"Onde você atende?","type":"multi_choice","required":true,"options":[{"value":"at_store","label":"No estabelecimento"},{"value":"at_home","label":"No endereço do cliente"},{"value":"remote","label":"Online ou por telefone"}]},{"key":"service_audience","label":"Quem pode contratar?","type":"multi_choice","required":false,"options":[{"value":"all","label":"Todos"},{"value":"women","label":"Mulheres"},{"value":"men","label":"Homens"},{"value":"children","label":"Crianças"},{"value":"businesses","label":"Empresas"}]},{"key":"service_radius_km","label":"Até quantos quilômetros você atende fora do estabelecimento?","type":"number","required":true,"capability":"at_home","min":1,"max":150}]',
   2),
  ('beauty','Beleza e cuidados pessoais',
   '["appointments","quotes","at_home"]',
   '[{"key":"attendance_modes","label":"Onde você atende?","type":"multi_choice","required":true,"options":[{"value":"at_store","label":"No salão ou clínica"},{"value":"at_home","label":"No endereço do cliente"}]},{"key":"service_audience","label":"Quem você atende?","type":"multi_choice","required":true,"options":[{"value":"all","label":"Todos os públicos"},{"value":"women","label":"Feminino"},{"value":"men","label":"Masculino"},{"value":"children","label":"Infantil"},{"value":"unisex","label":"Unissex"}]},{"key":"service_radius_km","label":"Até quantos quilômetros você atende em domicílio?","type":"number","required":true,"capability":"at_home","min":1,"max":100}]',
   3),
  ('home_service','Serviços no endereço do cliente',
   '["quotes","at_home"]',
   '[{"key":"attendance_modes","label":"Onde você atende?","type":"multi_choice","required":true,"options":[{"value":"at_customer","label":"No endereço do cliente"},{"value":"at_store","label":"No meu estabelecimento"}]},{"key":"service_radius_km","label":"Até quantos quilômetros você atende?","type":"number","required":true,"capability":"at_home","min":1,"max":150},{"key":"emergency_available","label":"Aceita chamados urgentes?","type":"boolean","required":true}]',
   4),
  ('emergency','Atendimento urgente e assistência',
   '["quotes","at_home","emergency"]',
   '[{"key":"attendance_modes","label":"Onde você atende?","type":"multi_choice","required":true,"options":[{"value":"at_customer","label":"No local do cliente"},{"value":"at_store","label":"No estabelecimento"}]},{"key":"service_radius_km","label":"Raio máximo de atendimento urgente (km)","type":"number","required":true,"capability":"emergency","min":1,"max":150},{"key":"emergency_hours","label":"Quando recebe chamados urgentes?","type":"choice","required":true,"options":[{"value":"24h","label":"24 horas"},{"value":"business_hours","label":"Durante o horário comercial"},{"value":"custom","label":"Horários definidos por mim"}]}]',
   5),
  ('health','Saúde e bem-estar',
   '["appointments","quotes"]',
   '[{"key":"attendance_modes","label":"Como você atende?","type":"multi_choice","required":true,"options":[{"value":"at_store","label":"Na clínica ou consultório"},{"value":"at_home","label":"No endereço do cliente"},{"value":"remote","label":"Teleatendimento"}]},{"key":"service_audience","label":"Quem você atende?","type":"multi_choice","required":false,"options":[{"value":"all","label":"Todos"},{"value":"women","label":"Mulheres"},{"value":"men","label":"Homens"},{"value":"children","label":"Crianças"},{"value":"seniors","label":"Idosos"}]},{"key":"service_radius_km","label":"Raio de atendimento domiciliar (km)","type":"number","required":true,"capability":"at_home","min":1,"max":100}]',
   6),
  ('lodging','Hospedagem e eventos',
   '["products","orders","appointments"]',
   '[{"key":"booking_mode","label":"Como o cliente reserva?","type":"choice","required":true,"options":[{"value":"request","label":"Solicita e aguarda confirmação"},{"value":"instant","label":"Reserva imediata"}]},{"key":"service_audience","label":"Quem pode reservar?","type":"multi_choice","required":false,"options":[{"value":"all","label":"Todos"},{"value":"families","label":"Famílias"},{"value":"businesses","label":"Empresas"}]}]',
   7),
  ('generic','Serviço ou negócio geral',
   '["products","orders","appointments","quotes","at_home","emergency"]',
   '[{"key":"attendance_modes","label":"Como você atende?","type":"multi_choice","required":true,"options":[{"value":"at_store","label":"No estabelecimento"},{"value":"at_customer","label":"No endereço do cliente"},{"value":"remote","label":"Online ou por telefone"}]},{"key":"service_radius_km","label":"Raio máximo de atendimento externo (km)","type":"number","required":true,"capabilities":["at_home","emergency"],"min":1,"max":150},{"key":"emergency_available","label":"Aceita chamados urgentes?","type":"boolean","required":true,"capability":"emergency"}]',
   99);

INSERT OR IGNORE INTO "StoreBusinessCategory"
  ("id","name","groupName","searchTerms","templateId","sortOrder")
VALUES
  ('restaurant','Restaurante','Alimentação','comida refeição almoço jantar','commerce',1),
  ('fast_food','Lanchonete','Alimentação','hambúrguer cachorro-quente lanche','commerce',2),
  ('bakery','Padaria','Alimentação','pão confeitaria','commerce',3),
  ('cafe','Cafeteria','Alimentação','café cafeteria','commerce',4),
  ('pizzeria','Pizzaria','Alimentação','pizza pizzaria','commerce',5),
  ('ice_cream','Sorveteria','Alimentação','sorvete açaí gelato','commerce',6),
  ('bar','Bar','Alimentação','bebidas petiscos','commerce',7),
  ('grocery','Mercado e mercearia','Alimentação','supermercado compras alimentos','commerce',8),
  ('butcher','Açougue','Alimentação','carnes açougue','commerce',9),
  ('produce','Hortifruti','Alimentação','frutas verduras legumes','commerce',10),
  ('clothing','Loja de roupas','Varejo','moda vestuário roupas','commerce',20),
  ('footwear','Loja de calçados','Varejo','sapatos tênis botas','commerce',21),
  ('electronics','Eletrônicos e informática','Varejo','celular computador acessórios','commerce',22),
  ('furniture','Móveis e decoração','Varejo','móveis casa decoração','commerce',23),
  ('building_supply','Material de construção','Varejo','construção ferramentas tintas','commerce',24),
  ('auto_parts','Peças automotivas','Varejo','peças carro moto acessórios','commerce',25),
  ('pet_shop','Pet shop','Varejo','animais ração banho tosa','commerce',26),
  ('pharmacy','Farmácia e drogaria','Saúde','medicamentos remédios','commerce',27),
  ('beauty_salon','Salão de beleza','Beleza','cabeleireiro cabelo salão','beauty',30),
  ('barber','Barbearia','Beleza','barbeiro corte masculino','beauty',31),
  ('nail_salon','Manicure e unhas','Beleza','manicure pedicure unhas','beauty',32),
  ('spa','Spa e massagem','Beleza','massagem estética spa','beauty',33),
  ('beauty_clinic','Clínica de estética','Beleza','estética depilação facial','beauty',34),
  ('doctor','Consultório médico','Saúde','médico consulta','health',40),
  ('dentist','Dentista','Saúde','odontologia dentista','health',41),
  ('clinic','Clínica de saúde','Saúde','clínica exames saúde','health',42),
  ('physiotherapy','Fisioterapia','Saúde','fisioterapeuta reabilitação','health',43),
  ('psychology','Psicologia','Saúde','psicólogo terapia','health',44),
  ('veterinary','Veterinário','Saúde','veterinária animais','health',45),
  ('bricklayer','Pedreiro e reformas','Serviços residenciais','obra pedreiro reforma reboco','home_service',50),
  ('plumber','Encanador','Serviços residenciais','encanamento hidráulica vazamento','home_service',51),
  ('electrician','Eletricista','Serviços residenciais','instalação elétrica eletricista','home_service',52),
  ('painter','Pintor','Serviços residenciais','pintura pintor','home_service',53),
  ('cleaning','Limpeza e diarista','Serviços residenciais','faxina limpeza diarista','home_service',54),
  ('pest_control','Dedetização','Serviços residenciais','pragas dedetização','home_service',55),
  ('locksmith','Chaveiro','Serviços residenciais','chaves fechadura chaveiro','emergency',56),
  ('appliance_repair','Conserto de eletrodomésticos','Serviços residenciais','geladeira máquina lavar conserto','home_service',57),
  ('mechanic','Oficina mecânica','Automotivo','mecânico carro manutenção','home_service',60),
  ('motorcycle_repair','Oficina de motos','Automotivo','moto mecânica motocicleta','home_service',61),
  ('tire_shop','Pneus e borracharia','Automotivo','pneu borracharia alinhamento','emergency',62),
  ('car_wash','Lava-jato','Automotivo','lavagem carro estética automotiva','appointments',63),
  ('towing','Reboque e guincho','Automotivo','guincho reboque socorro 24 horas','emergency',64),
  ('roadside_assistance','Socorro veicular','Automotivo','pane bateria chaveiro veículo','emergency',65),
  ('moving','Frete e mudança','Transporte e logística','mudança carreto frete','home_service',70),
  ('lawyer','Advocacia','Profissionais','advogado jurídico','appointments',80),
  ('accountant','Contabilidade','Profissionais','contador contabilidade','appointments',81),
  ('consulting','Consultoria','Profissionais','consultor consultoria empresarial','appointments',82),
  ('education','Aulas e cursos','Educação','professor reforço curso','appointments',83),
  ('fitness','Academia e personal','Esporte e lazer','academia personal treino','appointments',84),
  ('photography','Fotografia e filmagem','Eventos','fotógrafo filmagem','appointments',85),
  ('event_services','Serviços para eventos','Eventos','buffet decoração eventos','home_service',86),
  ('hotel','Hotel e pousada','Hospedagem','hotel pousada hospedagem','lodging',90),
  ('laundry','Lavanderia','Serviços','lavanderia roupas','commerce',91),
  ('technology_repair','Assistência técnica','Serviços','conserto computador celular','home_service',92),
  ('delivery_service','Entrega e logística','Transporte e logística','entregador motoboy','home_service',93),
  ('generic_service','Outro serviço ou negócio','Geral','outros negócio serviço','generic',999);

ALTER TABLE "Store" ADD COLUMN "businessCategoryId" TEXT
  REFERENCES "StoreBusinessCategory"("id") ON DELETE SET NULL;
ALTER TABLE "Store" ADD COLUMN "businessProfileJson" TEXT;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "requestType" TEXT NOT NULL DEFAULT 'LINK'
  CHECK ("requestType" IN ('LINK','CREATE'));
ALTER TABLE "StoreLinkRequest" ADD COLUMN "sourcePlaceId" TEXT
  REFERENCES "ImportedPlace"("id") ON DELETE SET NULL;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "mapboxPlaceId" TEXT;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "latitude" REAL;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "longitude" REAL;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "businessCategoryId" TEXT
  REFERENCES "StoreBusinessCategory"("id") ON DELETE SET NULL;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "businessProfileJson" TEXT;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "capabilitiesJson" TEXT NOT NULL DEFAULT '[]';

CREATE TABLE IF NOT EXISTS "StoreCapability" (
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "capabilityKey" TEXT NOT NULL
    CHECK ("capabilityKey" IN ('products','orders','pickup','delivery','appointments','quotes','at_home','emergency')),
  PRIMARY KEY ("storeId","capabilityKey")
);

CREATE INDEX IF NOT EXISTS "StoreCapability_key_store_idx"
  ON "StoreCapability"("capabilityKey","storeId");

INSERT OR IGNORE INTO "StoreCapability" ("storeId","capabilityKey")
  SELECT "id",'appointments' FROM "Store" WHERE "bookingEnabled"=1;
INSERT OR IGNORE INTO "StoreCapability" ("storeId","capabilityKey")
  SELECT "id",'delivery' FROM "Store" WHERE "deliveryEnabled"=1;
INSERT OR IGNORE INTO "StoreCapability" ("storeId","capabilityKey")
  SELECT "id",'pickup' FROM "Store" WHERE "pickupEnabled"=1;

CREATE TABLE IF NOT EXISTS "StoreServiceRequest" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "customerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "businessCategoryId" TEXT REFERENCES "StoreBusinessCategory"("id") ON DELETE SET NULL,
  "requestType" TEXT NOT NULL CHECK ("requestType" IN ('QUOTE','EMERGENCY')),
  "storeId" TEXT REFERENCES "Store"("id") ON DELETE SET NULL,
  "assignedStoreId" TEXT REFERENCES "Store"("id") ON DELETE SET NULL,
  "serviceId" TEXT REFERENCES "StoreService"("id") ON DELETE SET NULL,
  "description" TEXT NOT NULL,
  "serviceAddress" TEXT NOT NULL,
  "latitude" REAL NOT NULL,
  "longitude" REAL NOT NULL,
  "destinationAddress" TEXT,
  "status" TEXT NOT NULL DEFAULT 'OPEN'
    CHECK ("status" IN ('OPEN','PENDING','ASSIGNED','QUOTED','ACCEPTED','DECLINED','COMPLETED','CANCELLED','EXPIRED')),
  "quotedAmountCents" INTEGER CHECK ("quotedAmountCents" IS NULL OR "quotedAmountCents">=0),
  "merchantNote" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS "StoreServiceRequestOffer" (
  "requestId" TEXT NOT NULL REFERENCES "StoreServiceRequest"("id") ON DELETE CASCADE,
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "status" TEXT NOT NULL DEFAULT 'SENT'
    CHECK ("status" IN ('SENT','ACCEPTED','DECLINED','CLOSED')),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "respondedAt" TEXT,
  PRIMARY KEY ("requestId","storeId")
);

CREATE INDEX IF NOT EXISTS "StoreBusinessCategory_active_order_idx"
  ON "StoreBusinessCategory"("active","sortOrder");
ALTER TABLE "ImportedPlace" ADD COLUMN "mapboxPlaceId" TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS "ImportedPlace_mapboxPlaceId_idx"
  ON "ImportedPlace"("mapboxPlaceId") WHERE "mapboxPlaceId" IS NOT NULL;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "placeCity" TEXT;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "placeState" TEXT;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "placeNeighborhood" TEXT;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "placePostcode" TEXT;
ALTER TABLE "StoreLinkRequest" ADD COLUMN "placeCategory" TEXT;
CREATE INDEX IF NOT EXISTS "StoreServiceRequest_customer_created_idx"
  ON "StoreServiceRequest"("customerId","createdAt");
CREATE INDEX IF NOT EXISTS "StoreServiceRequest_store_status_created_idx"
  ON "StoreServiceRequest"("assignedStoreId","status","createdAt");
CREATE INDEX IF NOT EXISTS "StoreServiceRequestOffer_store_status_idx"
  ON "StoreServiceRequestOffer"("storeId","status","createdAt");
