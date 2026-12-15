-- Reuse the existing Beira-Rio place record; the Vila Lobão branch is untouched.
UPDATE "ImportedPlace"
SET
  "name" = 'O Fumaça - Beira Rio',
  "website" = coalesce("website", 'https://pedido.anota.ai/loja/ofumaca'),
  "updatedAt" = CURRENT_TIMESTAMP
WHERE "id" = '9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
  AND "name" IN ('O Fumaça', 'O Fumaça - Beira Rio')
  AND "active" = 1;

INSERT OR IGNORE INTO "Store" (
  "id", "placeId", "slug", "type", "status", "name", "description", "whatsapp",
  "deliveryEnabled", "pickupEnabled", "bookingEnabled", "logoImage", "heroImage",
  "coverImage", "createdAt", "updatedAt"
)
SELECT
  '9c3f0614-18fc-40f2-bb26-3e928cbc17cf',
  '9c3f0614-18fc-40f2-bb26-3e928cbc17cf',
  'o-fumaca-beira-rio-imperatriz',
  'restaurant',
  'active',
  'O Fumaça - Beira Rio',
  'Hamburgueria e restaurante no bairro Beira-Rio, em Imperatriz - MA.',
  NULL,
  0,
  0,
  0,
  'https://s3-us-west-2.amazonaws.com/anotaai/pages/1660593516401blob',
  'https://s3-us-west-2.amazonaws.com/anotaai/pages/1660593516401blob',
  'https://s3-us-west-2.amazonaws.com/anotaai/pages/1660593516401blob',
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
WHERE EXISTS (
  SELECT 1 FROM "ImportedPlace"
  WHERE "id"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
);

WITH categories(categoryOrder, name, slug) AS (
  VALUES
    (0, 'COMBO O FUMAÇA', 'combo-o-fumaca'),
    (1, 'Especial 10 Anos', 'especial-10-anos'),
    (2, 'Fritas e Entradas', 'fritas-e-entradas'),
    (3, 'Burgers Clássicos', 'burgers-classicos'),
    (4, 'Burger Duplo!', 'burger-duplo'),
    (5, 'Sucos', 'sucos'),
    (6, 'Refrigerantes/Água', 'refrigerantes-agua'),
    (7, 'Cervejas', 'cervejas'),
    (8, 'Sobremesa', 'sobremesa')
)
INSERT OR IGNORE INTO "StoreCategory" (
  "id", "storeId", "name", "slug", "order", "active", "createdAt", "updatedAt"
)
SELECT
  '9c3f0614-18fc-40f2-bb26-3e928cbc17cf:category:' || categoryOrder,
  '9c3f0614-18fc-40f2-bb26-3e928cbc17cf',
  name,
  slug,
  categoryOrder,
  1,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM categories
WHERE EXISTS (
  SELECT 1 FROM "Store"
  WHERE "id"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
);

WITH products(categoryOrder, itemOrder, name, priceCents) AS (
  VALUES
    (0, 0, 'AUSTRALIANO COMBO', 3500),
    (0, 1, 'CHEESEBACON COMBO', 3900),
    (1, 0, 'Cheff Ribs', 4400),
    (2, 0, 'Batata Frita Palito', 2800),
    (2, 1, 'Fritas com Creme de Queijo e Bacon', 4600),
    (2, 2, 'Rib Fries', 5700),
    (2, 3, 'Onion Pop', 2200),
    (2, 4, 'Nuggets de Frango', 1900),
    (2, 5, 'Chicken Pop', 3500),
    (3, 0, 'PCQ Burguer', 2300),
    (3, 1, 'Chicken Crispy', 2900),
    (3, 2, 'Original', 2900),
    (3, 3, 'Cowboy Burguer', 3300),
    (3, 4, 'BBQ RODEIO', 3100),
    (3, 5, 'Sauron Burger', 4000),
    (3, 6, 'CheeseBacon', 2900),
    (3, 7, 'Fumaça Burger', 3900),
    (3, 8, 'The Eggs', 2900),
    (3, 9, 'Tomatero', 3100),
    (3, 10, 'Cheeseburguer', 2600),
    (3, 11, 'Original Frango', 3300),
    (3, 12, 'Mosh Burger', 6900),
    (4, 0, 'Double Cheeseburguer', 3800),
    (4, 1, 'Double Original', 4200),
    (5, 0, 'Pink Lemonade', 1900),
    (5, 1, 'Suco Abacaxi com Hortelã', 800),
    (5, 2, 'Suco de Laranja', 1200),
    (6, 0, 'Água Mineral Com Gás', 600),
    (6, 1, 'Água Mineral Sem Gás', 500),
    (6, 2, 'Coca Cola', 800),
    (6, 3, 'Coca-Cola Sem Açúcar (Zero)', 800),
    (6, 4, 'Guaraná Antárctica', 800),
    (6, 5, 'Guaraná Antártica Zero', 800),
    (6, 6, 'Guaraná Jesus', 800),
    (6, 7, 'Fanta Laranja', 800),
    (6, 8, 'Pepsi Lata', 800),
    (6, 9, 'Pepsi Black - Sem Açúcar', 800),
    (6, 10, 'Schweppes Citrus', 800),
    (7, 0, 'Heineken Long Neck', 1200),
    (7, 1, 'Stella Artois', 1300),
    (7, 2, 'Stella Artois - Sem Gluten', 1400),
    (7, 3, 'Budweiser - Long Neck', 1200),
    (7, 4, 'Spaten - Long Neck', 1200),
    (7, 5, 'Cerpa Export One Way - Long Neck', 1300),
    (7, 6, 'Corona Extra', 1400),
    (8, 0, 'Pudim de Leite', 1000)
)
INSERT OR IGNORE INTO "StoreProduct" (
  "id", "storeId", "categoryId", "name", "description", "priceCents",
  "imageUrl", "active", "updatedAt"
)
SELECT
  '9c3f0614-18fc-40f2-bb26-3e928cbc17cf:product:' ||
    products.categoryOrder || ':' || products.itemOrder,
  '9c3f0614-18fc-40f2-bb26-3e928cbc17cf',
  '9c3f0614-18fc-40f2-bb26-3e928cbc17cf:category:' || products.categoryOrder,
  products.name,
  NULL,
  products.priceCents,
  NULL,
  1,
  CURRENT_TIMESTAMP
FROM products
WHERE EXISTS (
  SELECT 1 FROM "Store"
  WHERE "id"='9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
);
