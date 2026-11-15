-- Farmácias fictícias para testar busca, comparação de preços e cesta em Imperatriz.
-- Não representam estabelecimentos, estoque, dispensação, entrega ou cobrança reais.
INSERT OR IGNORE INTO "ImportedPlace" (
  "id", "googlePlaceId", "name", "address", "neighborhood", "city", "state",
  "lat", "lng", "category", "source", "cityContext", "active",
  "createdAt", "updatedAt"
) VALUES
  ('test-pharmacy-place-001', 'kelpy-test-pharmacy-2026-001', 'TESTE - Farma Centro', 'Ponto fictício de teste - Centro, Imperatriz - MA', 'Centro', 'Imperatriz', 'MA', -5.52777, -47.48492, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-002', 'kelpy-test-pharmacy-2026-002', 'TESTE - Drogaria Nova Imperatriz', 'Ponto fictício de teste - Nova Imperatriz, Imperatriz - MA', 'Nova Imperatriz', 'Imperatriz', 'MA', -5.51756, -47.48750, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-003', 'kelpy-test-pharmacy-2026-003', 'TESTE - Farma Vila Lobão', 'Ponto fictício de teste - Vila Lobão, Imperatriz - MA', 'Vila Lobão', 'Imperatriz', 'MA', -5.51357, -47.46585, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-004', 'kelpy-test-pharmacy-2026-004', 'TESTE - Drogaria Bacuri', 'Ponto fictício de teste - Bacuri, Imperatriz - MA', 'Bacuri', 'Imperatriz', 'MA', -5.53967, -47.47546, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-005', 'kelpy-test-pharmacy-2026-005', 'TESTE - Farma Santa Rita', 'Ponto fictício de teste - Santa Rita, Imperatriz - MA', 'Santa Rita', 'Imperatriz', 'MA', -5.50402, -47.48811, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-006', 'kelpy-test-pharmacy-2026-006', 'TESTE - Drogaria Vila Nova', 'Ponto fictício de teste - Vila Nova, Imperatriz - MA', 'Vila Nova', 'Imperatriz', 'MA', -5.52218, -47.45685, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-007', 'kelpy-test-pharmacy-2026-007', 'TESTE - Farma Parque da Independência', 'Ponto fictício de teste - Parque da Independência, Imperatriz - MA', 'Parque da Independência', 'Imperatriz', 'MA', -5.48634, -47.50787, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-008', 'kelpy-test-pharmacy-2026-008', 'TESTE - Drogaria Parque do Buriti', 'Ponto fictício de teste - Parque do Buriti, Imperatriz - MA', 'Parque do Buriti', 'Imperatriz', 'MA', -5.55098, -47.47516, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-009', 'kelpy-test-pharmacy-2026-009', 'TESTE - Farma Vila Redenção', 'Ponto fictício de teste - Vila Redenção, Imperatriz - MA', 'Vila Redenção', 'Imperatriz', 'MA', -5.50797, -47.46120, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
  ('test-pharmacy-place-010', 'kelpy-test-pharmacy-2026-010', 'TESTE - Drogaria Juçara', 'Ponto fictício de teste - Juçara, Imperatriz - MA', 'Juçara', 'Imperatriz', 'MA', -5.52095, -47.48172, 'pharmacy', 'test_fixture', 'Imperatriz-MA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);

INSERT OR IGNORE INTO "Store" (
  "id", "placeId", "slug", "type", "status", "name", "description",
  "deliveryEnabled", "bookingEnabled", "createdAt", "updatedAt"
)
SELECT
  p."id",
  p."id",
  CASE p."id"
    WHEN 'test-pharmacy-place-001' THEN 'teste-farmacia-centro'
    WHEN 'test-pharmacy-place-002' THEN 'teste-farmacia-nova-imperatriz'
    WHEN 'test-pharmacy-place-003' THEN 'teste-farmacia-vila-lobao'
    WHEN 'test-pharmacy-place-004' THEN 'teste-farmacia-bacuri'
    WHEN 'test-pharmacy-place-005' THEN 'teste-farmacia-santa-rita'
    WHEN 'test-pharmacy-place-006' THEN 'teste-farmacia-vila-nova'
    WHEN 'test-pharmacy-place-007' THEN 'teste-farmacia-parque-independencia'
    WHEN 'test-pharmacy-place-008' THEN 'teste-farmacia-parque-do-buriti'
    WHEN 'test-pharmacy-place-009' THEN 'teste-farmacia-vila-redencao'
    WHEN 'test-pharmacy-place-010' THEN 'teste-farmacia-jucara'
  END,
  'pharmacy',
  'active',
  p."name",
  'Farmácia fictícia de teste. Catálogo demonstrativo, sem produtos, estoque, atendimento, entrega ou cobrança reais.',
  0,
  0,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM "ImportedPlace" p
WHERE p."id" BETWEEN 'test-pharmacy-place-001' AND 'test-pharmacy-place-010'
  AND p."source" = 'test_fixture'
  AND p."category" = 'pharmacy';

WITH shops("storeId") AS (
  VALUES
    ('test-pharmacy-place-001'),
    ('test-pharmacy-place-002'),
    ('test-pharmacy-place-003'),
    ('test-pharmacy-place-004'),
    ('test-pharmacy-place-005'),
    ('test-pharmacy-place-006'),
    ('test-pharmacy-place-007'),
    ('test-pharmacy-place-008'),
    ('test-pharmacy-place-009'),
    ('test-pharmacy-place-010')
),
categories("slug", "name", "position") AS (
  VALUES
    ('medicamentos-teste', 'Medicamentos de teste', 0),
    ('cuidados-farmacia', 'Cuidados e itens de farmácia', 1)
)
INSERT OR IGNORE INTO "StoreCategory" (
  "id", "storeId", "name", "slug", "order", "active", "createdAt", "updatedAt"
)
SELECT
  shops."storeId" || ':category:' || categories."slug",
  shops."storeId",
  categories."name",
  categories."slug",
  categories."position",
  1,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM shops
CROSS JOIN categories
JOIN "Store" s ON s."id" = shops."storeId";

WITH shops("storeId", "priceOffset") AS (
  VALUES
    ('test-pharmacy-place-001', 0),
    ('test-pharmacy-place-002', 40),
    ('test-pharmacy-place-003', 80),
    ('test-pharmacy-place-004', 120),
    ('test-pharmacy-place-005', 160),
    ('test-pharmacy-place-006', 200),
    ('test-pharmacy-place-007', 240),
    ('test-pharmacy-place-008', 280),
    ('test-pharmacy-place-009', 320),
    ('test-pharmacy-place-010', 360)
),
products("suffix", "categorySlug", "name", "description", "priceCents", "featured") AS (
  VALUES
    ('01', 'medicamentos-teste', 'Paracetamol 500 mg - 20 comprimidos', 'Item fictício de teste; sem produto ou estoque real. Não usar para tratamento.', 899, 1),
    ('02', 'medicamentos-teste', 'Dipirona 500 mg - 10 comprimidos', 'Item fictício de teste; sem produto ou estoque real. Não usar para tratamento.', 799, 1),
    ('03', 'medicamentos-teste', 'Ibuprofeno 200 mg - 10 comprimidos', 'Item fictício de teste; sem produto ou estoque real. Não usar para tratamento.', 1099, 0),
    ('04', 'medicamentos-teste', 'Loratadina 10 mg - 12 comprimidos', 'Item fictício de teste; sem produto ou estoque real. Não usar para tratamento.', 1299, 0),
    ('05', 'medicamentos-teste', 'Simeticona 125 mg - 10 cápsulas', 'Item fictício de teste; sem produto ou estoque real. Não usar para tratamento.', 999, 0),
    ('06', 'medicamentos-teste', 'Sais para reidratação oral - 1 envelope', 'Item fictício de teste; sem produto ou estoque real. Não usar para tratamento.', 499, 0),
    ('07', 'cuidados-farmacia', 'Soro fisiológico 0,9% - 100 ml', 'Item fictício para testar o catálogo; embalagem e disponibilidade não reais.', 599, 0),
    ('08', 'cuidados-farmacia', 'Curativos adesivos - 10 unidades', 'Item fictício para testar o catálogo; embalagem e disponibilidade não reais.', 599, 0),
    ('09', 'cuidados-farmacia', 'Gaze estéril - 5 unidades', 'Item fictício para testar o catálogo; embalagem e disponibilidade não reais.', 499, 0),
    ('10', 'cuidados-farmacia', 'Álcool 70% - 100 ml', 'Item fictício para testar o catálogo; embalagem e disponibilidade não reais.', 499, 0)
)
INSERT OR IGNORE INTO "StoreProduct" (
  "id", "storeId", "categoryId", "name", "description", "priceCents",
  "imageUrl", "featured", "active", "createdAt", "updatedAt"
)
SELECT
  shops."storeId" || ':product:' || products."suffix",
  shops."storeId",
  shops."storeId" || ':category:' || products."categorySlug",
  products."name",
  products."description",
  products."priceCents" + shops."priceOffset",
  NULL,
  products."featured",
  1,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM shops
CROSS JOIN products
JOIN "Store" s ON s."id" = shops."storeId"
JOIN "StoreCategory" c
  ON c."storeId" = shops."storeId"
  AND c."id" = shops."storeId" || ':category:' || products."categorySlug";
