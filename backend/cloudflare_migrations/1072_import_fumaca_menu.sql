-- Import the menu from the saved public Anota AI page into the linked merchant store.
WITH target AS (
  SELECT s."id"
  FROM "Store" s
  JOIN "StoreAdmin" sa ON sa."storeId" = s."placeId"
  WHERE s."id" = '32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
    AND s."placeId" = 'd325ca26-eb21-43e2-af48-9615f89202bd'
    AND s."status" = 'active'
    AND sa."userId" = '93e7e360-777e-424e-a405-5857414fc6b1'
),
categories(categoryOrder, name, slug) AS (
  VALUES
    (0, 'SEMANA BLACK', 'semana-black'),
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
  target."id" || ':menu-category:' || categories.categoryOrder,
  target."id",
  categories.name,
  categories.slug,
  categories.categoryOrder,
  1,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM target
CROSS JOIN categories;

WITH target AS (
  SELECT s."id"
  FROM "Store" s
  JOIN "StoreAdmin" sa ON sa."storeId" = s."placeId"
  WHERE s."id" = '32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
    AND s."placeId" = 'd325ca26-eb21-43e2-af48-9615f89202bd'
    AND s."status" = 'active'
    AND sa."userId" = '93e7e360-777e-424e-a405-5857414fc6b1'
),
products(categoryOrder, itemOrder, name, description, priceCents, compareAtPriceCents, imageUrl) AS (
  VALUES
    (0, 0, 'AUSTRALIANO BLACK', 'Pão preto selado, hambúrguer bovino de 160g, cheddar processado e cebola caramelizada.', 2500, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1795466835266blob.webp'),
    (0, 1, 'AUSTRALIANO COMBO', 'Pão preto selado, hambúrguer bovino de 160g, cheddar processado e cebola caramelizada + Fritas Pequena + Refrigerante Lata', 3500, 4900, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1779737032616blob.webp'),
    (0, 2, 'CHEESEBACON COMBO', 'Pão brioche, hambúrguer bovino de 160g, cheddar processado bacon, molho verde + Fritas Pequena + Refrigerante Lata', 3900, 4800, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1779737052350blob.webp'),
    (1, 0, 'Cheff Ribs', 'Deliciosa costela bovina defumada (e desfiando), hambúrguer bovino 160g, queijo mussarela e o fantástico molho pimenta e mel complementa essa maravilha!!!! Ah... pão de brioche!', 4400, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1786571967759blob.webp'),
    (2, 0, 'Batata Frita Palito', 'Batata palito frita.', 2800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/62fa4abb59d74400280f74ec1660685765241blob.webp'),
    (2, 1, 'Fritas com Creme de Queijo e Bacon', 'Batata palito com creme de queijo e bacon bits (320g) (Tamanho único)', 4600, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/62fa4aba59d74400280f72f6/6482802207be8000277c14dfblob.webp'),
    (2, 2, 'Rib Fries', 'Nossa costela bovina defumado sobre fritas palito, creme de queijo, sour cream e cebolinha fresca. (No delivery as fritas podem perder a crocância, mas o sabor continua incrível!)', 5700, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1695940918542blob.webp'),
    (2, 3, 'Onion Pop', '12 anéis de cebola empanados e fritos, com cobertura crocante e interior macio. Acompanham molho à sua escolha.', 2200, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1790728386484blob.webp'),
    (2, 4, 'Nuggets de Frango', 'Nuggets de frango empanados e crocantes, servidos em 9 unidades para saborear com o molho à sua escolha.', 1900, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1790728486427blob.webp'),
    (2, 5, 'Chicken Pop', '5 coxinhas da asa empanadas, crocantes por fora e macias por dentro, acompanhadas de molho à sua escolha.', 3500, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1790728556331blob.webp'),
    (3, 0, 'PCQ Burguer', 'O clássico pão, carne e queijo. Blend bovino 160g (hambúrguer), queijo mussarela e molho verde no pão de brioche.', 2300, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092483390blob.webp'),
    (3, 1, 'Chicken Crispy', 'Burger de Frango Empanado (160g), Creme de Queijo, Alface e Molho Tártaro no Pão Brioche.', 2900, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1715635535613blob.webp'),
    (3, 2, 'Original', 'Pão de brioche selado, hambúrguer bovino 160g, queijo mussarela, cebola caramelizada, alface, tomate, bacon grelhado e molho verde da casa.', 2900, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092503323blob.webp'),
    (3, 3, 'Cowboy Burguer', 'Hambúrguer 160g, queijo provolone, bacon grelhado, maionese defumada, cebola roxa e pão preto.', 3300, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092524788blob.webp'),
    (3, 4, 'BBQ RODEIO', 'Novidade! Hamburger bovino 160g, Cheddar, Molho Barbecue, Onion Rings, Molho verde da casa no pão de brioche.', 3100, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1778881786058blob.webp'),
    (3, 5, 'Sauron Burger', 'Hambúrguer bovino (160g), queijo polenghi, bacon, onion rings e molho verde no pão brioche. Acompanha fritas 100g.', 4000, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1724710984518blob.webp'),
    (3, 6, 'CheeseBacon', 'Hambúguer 160g, Fatia de Cheddar, Bacon no pão de brioche.', 2900, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092262545blob.webp'),
    (3, 7, 'Fumaça Burger', 'Hambúrguer bovino (160g), queijo mussarela, ketchup defumado, bacon e picles no pão brioche. Acompanha fritas 100g.', 3900, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1724712824531blob.webp'),
    (3, 8, 'The Eggs', 'Hambúguer bovino 160g, cheddar processado, ovo, bacon e maionese verde O Fumaça no pão brioche.', 2900, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092278035blob.webp'),
    (3, 9, 'Tomatero', 'Hambúrguer bovino de 160g, queijo mussarela, bacon, ketchup especial de tomate defumado feito por nós.', 3100, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092397942blob.webp'),
    (3, 10, 'Cheeseburguer', 'Pão de brioche selado, hambúrguer bovino 160g, queijo mussarela, alface, tomate e molho verde da casa.', 2600, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092141289blob.webp'),
    (3, 11, 'Original Frango', 'Pão de brioche selado, hambúrguer de frango 160g, queijo mussarela, cebola caramelizada, alface, tomate, bacon grelhado e molho verde da casa.', 3300, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092368595blob.webp'),
    (3, 12, 'Mosh Burger', 'Três Carnes Bovinas de 160g (480g no total), Queijo Mussarela, Bacon, Onion Rings Crocantes e Creme de Queijo, tudo no macio Pão Brioche.', 6900, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1756244502092blob.webp'),
    (4, 0, 'Double Cheeseburguer', 'Pão de brioche selado, hambúrguer bovino 160g "duplo", queijo prato, molho verde da casa, alface e tomate.', 3800, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092178057blob.webp'),
    (4, 1, 'Double Original', 'Pão de brioche selado, hambúrguer bovino 160g "duplo", queijo prato, bacon grelhado, molho verde da casa, cebola caramelizada, alface e tomate.', 4200, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738092203844blob.webp'),
    (5, 0, 'Pink Lemonade', 'Limonada com frutas vermelhas (morango, framboesa e mirtilo) e um toque especial o Fumaça. 300ml.', 1900, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Pink%20Lemonade1660690456298blob.webp'),
    (5, 1, 'Suco Abacaxi com Hortelã', 'Garrafa 300ml - DA FRUTA', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Suco%20Abacaxi%20com%20Hortel%C3%A31660692980639blob.webp'),
    (5, 2, 'Suco de Laranja', '300ml (Apenas o sumo da laranja) - Sem açúcar', 1200, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Suco%20de%20Laranja1660692858185blob.webp'),
    (6, 0, 'Água Mineral Com Gás', '500ml', 600, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/%C3%81gua%20com%20G%C3%A1s1660865134220blob.webp'),
    (6, 1, 'Água Mineral Sem Gás', '500ml', 500, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/%C3%81gua%20Mineral%20Com%20G%C3%A1s1663283817835blob.webp'),
    (6, 2, 'Coca Cola', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Coca%20Cola%201660864606195blob.webp'),
    (6, 3, 'Coca-Cola Sem Açúcar (Zero)', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Coca-Cola%20Sem%20A%C3%A7%C3%BAcar%20%28Zero%291660864654991blob.webp'),
    (6, 4, 'Guaraná Antárctica', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Guaran%C3%A1%20Ant%C3%A1rctica1660863897141blob.webp'),
    (6, 5, 'Guaraná Antártica Zero', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Guaran%C3%A1%20Ant%C3%A1rtica%20Zero1660864275555blob.webp'),
    (6, 6, 'Guaraná Jesus', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Guaran%C3%A1%20Jesus1660864333691blob.webp'),
    (6, 7, 'Fanta Laranja', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Fanta%20Laranja1660863853814blob.webp'),
    (6, 8, 'Pepsi Lata', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Pepsi%20Lata%201660864007572blob.webp'),
    (6, 9, 'Pepsi Black - Sem Açúcar', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Pepsi%20Black%20-%20Sem%20A%C3%A7%C3%BAcar1660864051970blob.webp'),
    (6, 10, 'Schweppes Citrus', 'Lata 350ml', 800, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Schweppes%20Citrus1660864096011blob.webp'),
    (7, 0, 'Heineken Long Neck', '330ml', 1200, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Heineken%20Long%20Neck1660955907924blob.webp'),
    (7, 1, 'Stella Artois', '330ml', 1300, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Stella%20Artois1660955931599blob.webp'),
    (7, 2, 'Stella Artois - Sem Gluten', '330ml', 1400, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Stella%20Artois%20-%20Sem%20Gluten1660956079672blob.webp'),
    (7, 3, 'Budweiser - Long Neck', '330ml', 1200, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Budweiser%20-%20Long%20Neck1660956118024blob.webp'),
    (7, 4, 'Spaten - Long Neck', '355ml', 1200, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Spaten%20-%20Long%20Neck1660956255702blob.webp'),
    (7, 5, 'Cerpa Export One Way - Long Neck', '350ml', 1300, NULL, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/Cerpa%20Export%20One%20Way%20-%20Long%20Neck1660956639582blob.webp'),
    (7, 6, 'Corona Extra', 'cerveja corona', 1400, NULL, 'https://client-assets.anota.ai/produtos/62f3ff6b97964c0012b16225/-1738007239372blob.webp'),
    (8, 0, 'Pudim de Leite', 'Delicioso pudim de leite com baunilha (sementes)!!! Aprox. 150g', 1000, 1500, 'https://anotaai.s3.us-west-2.amazonaws.com/produtos/%20pudim%20de%20leite1662072266525blob.webp')
)
INSERT OR IGNORE INTO "StoreProduct" (
  "id", "storeId", "categoryId", "name", "description", "priceCents",
  "compareAtPriceCents", "imageUrl", "active", "updatedAt"
)
SELECT
  target."id" || ':menu-product:' || products.categoryOrder || ':' || products.itemOrder,
  target."id",
  category."id",
  products.name,
  products.description,
  products.priceCents,
  products.compareAtPriceCents,
  products.imageUrl,
  1,
  CURRENT_TIMESTAMP
FROM target
CROSS JOIN products
JOIN "StoreCategory" category
  ON category."storeId" = target."id"
  AND category."slug" = CASE products.categoryOrder
    WHEN 0 THEN 'semana-black'
    WHEN 1 THEN 'especial-10-anos'
    WHEN 2 THEN 'fritas-e-entradas'
    WHEN 3 THEN 'burgers-classicos'
    WHEN 4 THEN 'burger-duplo'
    WHEN 5 THEN 'sucos'
    WHEN 6 THEN 'refrigerantes-agua'
    WHEN 7 THEN 'cervejas'
    WHEN 8 THEN 'sobremesa'
  END
WHERE NOT EXISTS (
  SELECT 1
  FROM "StoreProduct" existing
  WHERE existing."storeId" = target."id"
    AND existing."name" = products.name
);

INSERT OR IGNORE INTO "StoreProductMedia" (
  "id", "storeId", "productId", "mediaType", "url", "position",
  "createdAt", "updatedAt"
)
SELECT
  product."id" || ':menu-image',
  product."storeId",
  product."id",
  'IMAGE',
  product."imageUrl",
  0,
  CURRENT_TIMESTAMP,
  CURRENT_TIMESTAMP
FROM "StoreProduct" product
WHERE product."storeId" = '32a1f85c-8094-4f5c-84b1-67e4db6c3c48'
  AND substr(
    product."id",
    1,
    length('32a1f85c-8094-4f5c-84b1-67e4db6c3c48:menu-product:')
  ) = '32a1f85c-8094-4f5c-84b1-67e4db6c3c48:menu-product:'
  AND product."imageUrl" IS NOT NULL
  AND TRIM(product."imageUrl") <> '';
