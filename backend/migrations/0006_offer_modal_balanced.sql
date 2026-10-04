-- Modal de oferta do motorista: card e mapa passam a dividir a tela (6:6).
-- Ajusta o bloco já semeado em 0004 sem reescrever aquela migration, para não
-- invalidar o checksum de quem já a aplicou. Só as duas chaves de proporção
-- mudam; as demais continuam vindas do app/servidor.
UPDATE "HomeBlock"
   SET "props" = json_set("props", '$.mapFlex', 6, '$.cardFlex', 6),
       "updatedAt" = CURRENT_TIMESTAMP
 WHERE "type" = 'offer_modal'
   AND "layoutId" = 'layout-provider-home';
