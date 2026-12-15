-- Dados de demonstração. Todos os IDs/e-mails começam com fake-service-.
-- Remoção segura: apagar por esse prefixo nas tabelas relacionadas.
WITH professions(ord, title) AS (
  VALUES
    (1,'Eletricista'),(2,'Encanador'),(3,'Pedreiro'),(4,'Pintor'),
    (5,'Marceneiro'),(6,'Montador de móveis'),(7,'Técnico de ar-condicionado'),
    (8,'Técnico de informática'),(9,'Instalador de câmeras'),(10,'Jardineiro'),
    (11,'Diarista'),(12,'Faxineiro'),(13,'Manicure'),(14,'Cabeleireiro'),
    (15,'Barbeiro'),(16,'Fotógrafo'),(17,'Professor particular'),
    (18,'Personal trainer'),(19,'Cuidador de idosos'),(20,'Babá'),
    (21,'Mecânico'),(22,'Lavador de veículos'),(23,'Costureiro'),
    (24,'Designer'),(25,'Assistente de mudanças')
), nums(n) AS (VALUES (1),(2)), people AS (
  SELECT ((ord - 1) * 2) + n AS seq, title
  FROM professions CROSS JOIN nums
)
INSERT OR IGNORE INTO "User"
  ("id","email","name","passwordHash","avatarUrl","role","active","createdAt","updatedAt")
SELECT printf('fake-service-user-%02d', seq),
  printf('fake-service-%02d@example.invalid', seq),
  printf('%s Teste %02d', title, seq), '',
  printf('https://i.pravatar.cc/300?img=%d', ((seq - 1) % 70) + 1),
  'PROVIDER', 1,
  datetime('now'), datetime('now')
FROM people;

WITH nums(n) AS (VALUES (1),(2)), professions(ord, title) AS (
  VALUES
    (1,'Eletricista'),(2,'Encanador'),(3,'Pedreiro'),(4,'Pintor'),
    (5,'Marceneiro'),(6,'Montador de móveis'),(7,'Técnico de ar-condicionado'),
    (8,'Técnico de informática'),(9,'Instalador de câmeras'),(10,'Jardineiro'),
    (11,'Diarista'),(12,'Faxineiro'),(13,'Manicure'),(14,'Cabeleireiro'),
    (15,'Barbeiro'),(16,'Fotógrafo'),(17,'Professor particular'),
    (18,'Personal trainer'),(19,'Cuidador de idosos'),(20,'Babá'),
    (21,'Mecânico'),(22,'Lavador de veículos'),(23,'Costureiro'),
    (24,'Designer'),(25,'Assistente de mudanças')
), people AS (
  SELECT ((ord - 1) * 2) + n AS seq, title FROM professions CROSS JOIN nums
)
INSERT OR IGNORE INTO "Provider"
  ("id","userId","bio","serviceAreaRadiusKm","ratingAvg","ratingCount","available","active","createdAt","updatedAt")
SELECT printf('fake-service-provider-%02d', seq),
  printf('fake-service-user-%02d', seq),
  printf('Perfil de demonstração de %s. Dados fictícios para teste.', title),
  25, 5, 12, 1, 1, datetime('now'), datetime('now')
FROM people;

WITH nums(n) AS (VALUES (1),(2)), professions(ord, title) AS (
  VALUES
    (1,'Eletricista'),(2,'Encanador'),(3,'Pedreiro'),(4,'Pintor'),
    (5,'Marceneiro'),(6,'Montador de móveis'),(7,'Técnico de ar-condicionado'),
    (8,'Técnico de informática'),(9,'Instalador de câmeras'),(10,'Jardineiro'),
    (11,'Diarista'),(12,'Faxineiro'),(13,'Manicure'),(14,'Cabeleireiro'),
    (15,'Barbeiro'),(16,'Fotógrafo'),(17,'Professor particular'),
    (18,'Personal trainer'),(19,'Cuidador de idosos'),(20,'Babá'),
    (21,'Mecânico'),(22,'Lavador de veículos'),(23,'Costureiro'),
    (24,'Designer'),(25,'Assistente de mudanças')
), people AS (
  SELECT ((ord - 1) * 2) + n AS seq, title FROM professions CROSS JOIN nums
)
INSERT OR IGNORE INTO "ProviderService"
  ("id","providerId","title","category","active","createdAt")
SELECT printf('fake-service-sku-%02d', seq),
  printf('fake-service-provider-%02d', seq), title, title, 1, datetime('now')
FROM people;

WITH nums(n) AS (VALUES (1),(2)), professions(ord) AS (
  VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),(16),(17),(18),(19),(20),(21),(22),(23),(24),(25)
), people(seq) AS (
  SELECT ((ord - 1) * 2) + n FROM professions CROSS JOIN nums
)
INSERT OR IGNORE INTO "ProviderLocation"
  ("id","providerId","lat","lng","updatedAt")
SELECT printf('fake-service-location-%02d', seq),
  printf('fake-service-provider-%02d', seq),
  -5.52 + (seq * 0.00045),
  -47.47 + (seq * 0.00035),
  datetime('now')
FROM people;
