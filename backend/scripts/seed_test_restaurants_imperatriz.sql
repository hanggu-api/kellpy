-- Restaurantes fictícios para testar o fluxo de compra em Imperatriz.
-- IDs estáveis e INSERT OR IGNORE permitem reaplicar sem duplicar registros.
-- As lojas são somente para retirada e não recebem conexão de pagamento online.
INSERT OR IGNORE INTO "ImportedPlace" (
  "id", "googlePlaceId", "name", "address", "neighborhood", "city", "state",
  "lat", "lng", "category", "source", "cityContext", "active", "description",
  "createdAt", "updatedAt"
) VALUES
  ('test-food-place-001', 'kelpy-test-restaurant-2026-001', 'TESTE - Sushi do Tocantins', 'Ponto fictício de teste - Centro, Imperatriz - MA', 'Centro', 'Imperatriz', 'MA', -5.52777, -47.48492, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Restaurante fictício para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-002', 'kelpy-test-restaurant-2026-002', 'TESTE - Massas da Praça', 'Ponto fictício de teste - Nova Imperatriz, Imperatriz - MA', 'Nova Imperatriz', 'Imperatriz', 'MA', -5.51756, -47.48750, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Restaurante fictício para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-003', 'kelpy-test-restaurant-2026-003', 'TESTE - Fast Food Imperial', 'Ponto fictício de teste - Vila Lobão, Imperatriz - MA', 'Vila Lobão', 'Imperatriz', 'MA', -5.51357, -47.46585, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Restaurante fictício para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-004', 'kelpy-test-restaurant-2026-004', 'TESTE - Burger do Centro', 'Ponto fictício de teste - Bacuri, Imperatriz - MA', 'Bacuri', 'Imperatriz', 'MA', -5.53967, -47.47546, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Hamburgueria fictícia para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-005', 'kelpy-test-restaurant-2026-005', 'TESTE - Brasa Burger', 'Ponto fictício de teste - Santa Rita, Imperatriz - MA', 'Santa Rita', 'Imperatriz', 'MA', -5.50402, -47.48811, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Hamburgueria fictícia para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-006', 'kelpy-test-restaurant-2026-006', 'TESTE - Vila Nova Burger', 'Ponto fictício de teste - Vila Nova, Imperatriz - MA', 'Vila Nova', 'Imperatriz', 'MA', -5.52218, -47.45685, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Hamburgueria fictícia para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-007', 'kelpy-test-restaurant-2026-007', 'TESTE - Pizza Imperial', 'Ponto fictício de teste - Parque da Independência, Imperatriz - MA', 'Parque da Independência', 'Imperatriz', 'MA', -5.48634, -47.50787, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Pizzaria fictícia para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-008', 'kelpy-test-restaurant-2026-008', 'TESTE - Sabor Maranhense', 'Ponto fictício de teste - Parque do Buriti, Imperatriz - MA', 'Parque do Buriti', 'Imperatriz', 'MA', -5.55098, -47.47516, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Restaurante fictício para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-009', 'kelpy-test-restaurant-2026-009', 'TESTE - Frango Crocante', 'Ponto fictício de teste - Vila Redenção, Imperatriz - MA', 'Vila Redenção', 'Imperatriz', 'MA', -5.50797, -47.46120, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Restaurante fictício para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-food-place-010', 'kelpy-test-restaurant-2026-010', 'TESTE - Açaí e Tapioca da Juçara', 'Ponto fictício de teste - Juçara, Imperatriz - MA', 'Juçara', 'Imperatriz', 'MA', -5.52095, -47.48172, 'restaurant', 'test_fixture', 'Imperatriz-MA', 1, 'Restaurante fictício para testar o pedido. Sem atendimento, entrega ou cobrança real.', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);

INSERT OR IGNORE INTO "Store" (
  "id", "placeId", "slug", "type", "status", "name", "description",
  "deliveryEnabled", "bookingEnabled", "createdAt", "updatedAt"
)
SELECT
  p."id",
  p."id",
  CASE p."id"
    WHEN 'test-food-place-001' THEN 'teste-sushi-tocantins'
    WHEN 'test-food-place-002' THEN 'teste-massas-da-praca'
    WHEN 'test-food-place-003' THEN 'teste-fast-food-imperial'
    WHEN 'test-food-place-004' THEN 'teste-burger-do-centro'
    WHEN 'test-food-place-005' THEN 'teste-brasa-burger'
    WHEN 'test-food-place-006' THEN 'teste-vila-nova-burger'
    WHEN 'test-food-place-007' THEN 'teste-pizza-imperial'
    WHEN 'test-food-place-008' THEN 'teste-sabor-maranhense'
    WHEN 'test-food-place-009' THEN 'teste-frango-crocante'
    WHEN 'test-food-place-010' THEN 'teste-acai-tapioca-jucara'
  END,
  'restaurant',
  'active',
  p."name",
  p."description",
  0,
  0,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM "ImportedPlace" p
WHERE p."id" BETWEEN 'test-food-place-001' AND 'test-food-place-010'
  AND p."source" = 'test_fixture';

INSERT OR IGNORE INTO "StoreCategory" (
  "id", "storeId", "name", "slug", "order", "active", "createdAt", "updatedAt"
)
SELECT
  p."id" || ':category:01',
  p."id",
  CASE p."id"
    WHEN 'test-food-place-001' THEN 'Combinados e pratos japoneses'
    WHEN 'test-food-place-002' THEN 'Massas'
    WHEN 'test-food-place-003' THEN 'Combos de fast food'
    WHEN 'test-food-place-004' THEN 'Hambúrgueres'
    WHEN 'test-food-place-005' THEN 'Hambúrgueres na brasa'
    WHEN 'test-food-place-006' THEN 'Hambúrgueres e acompanhamentos'
    WHEN 'test-food-place-007' THEN 'Pizzas e acompanhamentos'
    WHEN 'test-food-place-008' THEN 'Sabores maranhenses'
    WHEN 'test-food-place-009' THEN 'Frango e acompanhamentos'
    WHEN 'test-food-place-010' THEN 'Açaí e tapiocas'
  END,
  'cardapio-de-teste',
  0,
  1,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM "ImportedPlace" p
JOIN "Store" s ON s."id" = p."id"
WHERE p."id" BETWEEN 'test-food-place-001' AND 'test-food-place-010'
  AND p."source" = 'test_fixture';

WITH products(storeId, suffix, name, description, priceCents, featured) AS (
  VALUES
    ('test-food-place-001', '01', 'Combo Sushi 12 peças', 'Seleção de sushi e sashimi para uma pessoa.', 3990, 1),
    ('test-food-place-001', '02', 'Hot roll 8 peças', 'Sushi empanado com recheio cremoso.', 2490, 1),
    ('test-food-place-001', '03', 'Temaki de salmão', 'Temaki preparado com salmão e arroz.', 2990, 0),
    ('test-food-place-001', '04', 'Yakisoba de carne', 'Macarrão oriental com carne e legumes.', 3590, 0),
    ('test-food-place-001', '05', 'Gyoza 6 unidades', 'Pastéis orientais recheados.', 1990, 0),
    ('test-food-place-001', '06', 'Harumaki 2 unidades', 'Rolinho primavera crocante.', 1490, 0),

    ('test-food-place-002', '01', 'Espaguete à bolonhesa', 'Espaguete com molho de tomate e carne.', 3490, 1),
    ('test-food-place-002', '02', 'Fettuccine ao molho branco', 'Massa com molho branco e queijo.', 3790, 1),
    ('test-food-place-002', '03', 'Lasanha de carne', 'Lasanha assada com molho de tomate e queijo.', 4290, 0),
    ('test-food-place-002', '04', 'Nhoque quatro queijos', 'Nhoque de batata com molho de quatro queijos.', 3890, 0),
    ('test-food-place-002', '05', 'Penne ao pesto', 'Penne com molho de manjericão e queijo.', 3690, 0),
    ('test-food-place-002', '06', 'Ravioli de queijo', 'Ravioli recheado com queijo e molho sugo.', 3990, 0),

    ('test-food-place-003', '01', 'Cheeseburger clássico', 'Hambúrguer, queijo, alface e molho da casa.', 2290, 1),
    ('test-food-place-003', '02', 'Combo cheeseburger', 'Cheeseburger, batata frita e refrigerante lata.', 3290, 1),
    ('test-food-place-003', '03', 'Sanduíche de frango', 'Frango empanado, queijo e molho especial.', 2690, 0),
    ('test-food-place-003', '04', 'Cachorro-quente completo', 'Salsicha, molho, milho, batata palha e queijo.', 1990, 0),
    ('test-food-place-003', '05', 'Batata frita média', 'Porção individual de batata frita.', 1490, 0),
    ('test-food-place-003', '06', 'Nuggets 8 unidades', 'Pedaços de frango empanados.', 1890, 0),

    ('test-food-place-004', '01', 'Smash burger', 'Hambúrguer smash, queijo e molho da casa.', 2490, 1),
    ('test-food-place-004', '02', 'Burger bacon e cheddar', 'Hambúrguer, bacon crocante e cheddar.', 3290, 1),
    ('test-food-place-004', '03', 'Duplo smash', 'Dois hambúrgueres smash com queijo.', 3590, 0),
    ('test-food-place-004', '04', 'Burger vegetariano', 'Hambúrguer vegetal, queijo e salada.', 2790, 0),
    ('test-food-place-004', '05', 'Batata com páprica', 'Porção de batata temperada.', 1390, 0),
    ('test-food-place-004', '06', 'Anéis de cebola', 'Porção de anéis de cebola empanados.', 1690, 0),

    ('test-food-place-005', '01', 'Burger barbecue', 'Hambúrguer na brasa com molho barbecue.', 3490, 1),
    ('test-food-place-005', '02', 'Duplo barbecue', 'Dois hambúrgueres, queijo e barbecue.', 4290, 1),
    ('test-food-place-005', '03', 'Burger bacon e cheddar', 'Hambúrguer na brasa com bacon e cheddar.', 3690, 0),
    ('test-food-place-005', '04', 'Sanduíche de frango grelhado', 'Frango grelhado, queijo e salada.', 2790, 0),
    ('test-food-place-005', '05', 'Batata com cheddar', 'Batata frita coberta com cheddar.', 1990, 0),
    ('test-food-place-005', '06', 'Milk-shake de chocolate', 'Milk-shake individual de chocolate.', 1890, 0),

    ('test-food-place-006', '01', 'Burger da Vila', 'Hambúrguer, queijo, tomate e molho da casa.', 2390, 1),
    ('test-food-place-006', '02', 'Burger com ovo', 'Hambúrguer, ovo, queijo e salada.', 2890, 1),
    ('test-food-place-006', '03', 'Burger de costela', 'Hambúrguer de costela e queijo.', 3890, 0),
    ('test-food-place-006', '04', 'Burger infantil', 'Hambúrguer pequeno com queijo.', 1890, 0),
    ('test-food-place-006', '05', 'Batata frita', 'Porção individual de batata frita.', 1490, 0),
    ('test-food-place-006', '06', 'Refrigerante lata', 'Lata de refrigerante 350 ml.', 800, 0),

    ('test-food-place-007', '01', 'Pizza margherita grande', 'Pizza grande de queijo, tomate e manjericão.', 4590, 1),
    ('test-food-place-007', '02', 'Pizza calabresa grande', 'Pizza grande de calabresa e cebola.', 4990, 1),
    ('test-food-place-007', '03', 'Pizza frango com catupiry', 'Pizza grande de frango e requeijão cremoso.', 5490, 0),
    ('test-food-place-007', '04', 'Pizza portuguesa grande', 'Pizza grande com presunto, ovo e cebola.', 5290, 0),
    ('test-food-place-007', '05', 'Pão de alho 4 unidades', 'Pães de alho assados.', 1690, 0),
    ('test-food-place-007', '06', 'Refrigerante 1 litro', 'Garrafa de refrigerante 1 litro.', 1090, 0),

    ('test-food-place-008', '01', 'Arroz de cuxá com camarão', 'Arroz de cuxá servido com camarões.', 3890, 1),
    ('test-food-place-008', '02', 'Carne de sol com baião', 'Carne de sol, baião de dois e macaxeira.', 4290, 1),
    ('test-food-place-008', '03', 'Torta de camarão', 'Fatia de torta salgada de camarão.', 2490, 0),
    ('test-food-place-008', '04', 'Peixe frito com baião', 'Peixe frito servido com baião de dois.', 4590, 0),
    ('test-food-place-008', '05', 'Macaxeira frita', 'Porção de macaxeira frita.', 1690, 0),
    ('test-food-place-008', '06', 'Guaraná Jesus lata', 'Lata de refrigerante regional.', 790, 0),

    ('test-food-place-009', '01', 'Frango crocante 2 peças', 'Duas peças de frango empanado.', 2890, 1),
    ('test-food-place-009', '02', 'Balde de frango 8 peças', 'Oito peças de frango empanado para compartilhar.', 6990, 1),
    ('test-food-place-009', '03', 'Chicken burger', 'Frango empanado, queijo e molho especial.', 2490, 0),
    ('test-food-place-009', '04', 'Asinhas 8 unidades', 'Asinhas de frango temperadas.', 3290, 0),
    ('test-food-place-009', '05', 'Batata frita', 'Porção individual de batata frita.', 1390, 0),
    ('test-food-place-009', '06', 'Combo frango individual', 'Frango crocante, batata e refrigerante lata.', 3890, 0),

    ('test-food-place-010', '01', 'Açaí 300 ml', 'Açaí com banana e granola.', 1890, 1),
    ('test-food-place-010', '02', 'Açaí 500 ml', 'Açaí com banana e granola.', 2690, 1),
    ('test-food-place-010', '03', 'Tapioca de frango', 'Tapioca recheada com frango e queijo.', 1990, 0),
    ('test-food-place-010', '04', 'Tapioca de queijo', 'Tapioca recheada com queijo coalho.', 1690, 0),
    ('test-food-place-010', '05', 'Tapioca de carne de sol', 'Tapioca com carne de sol e queijo.', 2490, 0),
    ('test-food-place-010', '06', 'Suco de cupuaçu 300 ml', 'Suco de cupuaçu preparado na hora.', 1190, 0)
)
INSERT OR IGNORE INTO "StoreProduct" (
  "id", "storeId", "categoryId", "name", "description", "priceCents",
  "imageUrl", "featured", "active", "createdAt", "updatedAt"
)
SELECT
  products.storeId || ':product:' || products.suffix,
  products.storeId,
  products.storeId || ':category:01',
  products.name,
  products.description,
  products.priceCents,
  NULL,
  products.featured,
  1,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM products
JOIN "Store" s ON s."id" = products.storeId
JOIN "StoreCategory" c ON c."storeId" = products.storeId
  AND c."id" = products.storeId || ':category:01';
