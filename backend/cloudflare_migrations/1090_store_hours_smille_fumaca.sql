-- Horários controlados para validar o fluxo de loja aberta/fechada.
-- O app calcula o estado atual a partir de openingHours; openNow fica NULL
-- para não congelar o status em um valor antigo.
UPDATE "ImportedPlace"
SET
  "openingHours" = 'Mo-Su 24/7',
  "openNow" = NULL,
  "updatedAt" = CURRENT_TIMESTAMP
WHERE "id" = '9d602b42-cc2b-4d51-be45-9ff8eb49ee1e'
  AND "name" LIKE '%Smille%';

UPDATE "ImportedPlace"
SET
  "openingHours" = 'Mo-Su 20:00-23:00',
  "openNow" = NULL,
  "updatedAt" = CURRENT_TIMESTAMP
WHERE "id" = '9c3f0614-18fc-40f2-bb26-3e928cbc17cf'
  AND "name" LIKE '%Fumaça%';
