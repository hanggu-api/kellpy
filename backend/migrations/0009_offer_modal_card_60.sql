-- Modal de oferta do motorista: card 60% / mapa 40% (cardFlex 6 : mapFlex 4).
-- O painel de valores e os botões de aceitar/recusar antes ficavam cortados
-- embaixo pela barra de navegacao do sistema. Ajusta o bloco já semeado em
-- 0004 sem reescrever aquela migration, para não invalidar o checksum de quem
-- já a aplicou. Só as duas chaves de proporção mudam; as demais continuam
-- vindas do app/servidor.
UPDATE "HomeBlock"
   SET "props" = json_set("props", '$.mapFlex', 4, '$.cardFlex', 6),
       "updatedAt" = CURRENT_TIMESTAMP
 WHERE "type" = 'offer_modal'
   AND "layoutId" = 'layout-provider-home';