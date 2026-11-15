-- Data-only demo seed. Run with wrangler.staging.toml and --remote.
-- Does not create users or modify authentication, provider, or verification data.
-- The cohort is the target driver plus 19 other approved test drivers, ordered
-- by provider creation time and ID. It only runs while exactly 21 are eligible.

WITH eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p
  JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (
      SELECT 1 FROM "VerificationCase" v
      WHERE v."userId"=u."id" AND v."status"='APPROVED'
    )
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (
    ORDER BY "target" DESC, "createdAt" ASC, "id" ASC
  ) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20
    AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
edges("edge", "fromRank", "toRank") AS (
  VALUES
    (1,1,2),(2,2,3),(3,3,4),(4,4,5),(5,5,6),
    (6,6,7),(7,7,8),(8,8,9),(9,9,10),(10,10,11),
    (11,11,12),(12,12,13),(13,13,14),(14,14,15),(15,15,16),
    (16,16,17),(17,17,18),(18,18,19),(19,19,20),(20,20,1),
    (21,1,6),(22,6,11),(23,11,16),(24,16,1)
)
INSERT INTO "DriverNetworkConnection"
  ("id","firstProviderId","secondProviderId","requestedByProviderId","status","createdAt","respondedAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  CASE WHEN a."id"<b."id" THEN a."id" ELSE b."id" END,
  CASE WHEN a."id"<b."id" THEN b."id" ELSE a."id" END,
  CASE WHEN a."id"<b."id" THEN a."id" ELSE b."id" END,
  'ACTIVE',
  strftime('%Y-%m-%dT%H:%M:%fZ','now',printf('-%d days',30+edges."edge")),
  strftime('%Y-%m-%dT%H:%M:%fZ','now',printf('-%d days',edges."edge"))
FROM edges
JOIN cohort a ON a."rn"=edges."fromRank"
JOIN cohort b ON b."rn"=edges."toRank"
WHERE NOT EXISTS (
  SELECT 1 FROM "DriverNetworkConnection" existing
  WHERE existing."firstProviderId"=CASE WHEN a."id"<b."id" THEN a."id" ELSE b."id" END
    AND existing."secondProviderId"=CASE WHEN a."id"<b."id" THEN b."id" ELSE a."id" END
);

WITH eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (SELECT 1 FROM "VerificationCase" v WHERE v."userId"=u."id" AND v."status"='APPROVED')
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (ORDER BY "target" DESC, "createdAt" ASC, "id" ASC) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20 AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
postData("position", "body") AS (
  VALUES
    (1,'Demonstração da rede: compartilhar boas práticas deixa cada viagem mais tranquila.'),
    (2,'Demonstração da rede: alguém tem uma dica para organizar melhor as paradas do dia?'),
    (3,'Demonstração da rede: revisão em dia e atenção no trânsito fazem diferença.'),
    (4,'Demonstração da rede: obrigado a quem compartilha informações úteis com os colegas.'),
    (5,'Demonstração da rede: pausa para água e descanso antes de seguir para a próxima corrida.'),
    (6,'Demonstração da rede: qual cuidado simples ajuda a manter o carro pronto para trabalhar?'),
    (7,'Demonstração da rede: uma boa conversa entre motoristas também fortalece a comunidade.'),
    (8,'Demonstração da rede: vamos trocar dicas de segurança e respeito no trânsito.'),
    (9,'Demonstração da rede: cada rota ensina algo novo; dividir experiência ajuda todos.'),
    (10,'Demonstração da rede: manter a calma e dirigir com atenção é sempre prioridade.'),
    (11,'Demonstração da rede: hoje é um bom dia para conhecer melhor os colegas da rede.'),
    (12,'Demonstração da rede: que tal compartilhar uma dica para economizar combustível?'),
    (13,'Demonstração da rede: atendimento cuidadoso começa com uma viagem segura.'),
    (14,'Demonstração da rede: pequenas pausas ajudam a manter o foco ao volante.'),
    (15,'Demonstração da rede: informação local pode facilitar o caminho de todo mundo.'),
    (16,'Demonstração da rede: respeito entre passageiros e motoristas melhora cada viagem.'),
    (17,'Demonstração da rede: como vocês se organizam nos horários de maior movimento?'),
    (18,'Demonstração da rede: conferir pneus e luzes antes de sair é um hábito valioso.'),
    (19,'Demonstração da rede: compartilhar experiências positivas faz a rede crescer.'),
    (20,'Demonstração da rede: uma comunidade unida aprende e trabalha melhor.')
)
INSERT INTO "DriverPost" ("id","providerId","text","createdAt","updatedAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  cohort."id", postData."body",
  strftime('%Y-%m-%dT%H:%M:%fZ','now',printf('-%d days',cohort."rn")),
  strftime('%Y-%m-%dT%H:%M:%fZ','now',printf('-%d days',cohort."rn"))
FROM cohort JOIN postData ON postData."position"=cohort."rn"
WHERE NOT EXISTS (
  SELECT 1 FROM "DriverPost" existing
  WHERE existing."providerId"=cohort."id" AND existing."text"=postData."body"
);

WITH eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (SELECT 1 FROM "VerificationCase" v WHERE v."userId"=u."id" AND v."status"='APPROVED')
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (ORDER BY "target" DESC, "createdAt" ASC, "id" ASC) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20 AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
postData("position", "body") AS (
  VALUES
    (1,'Demonstração da rede: compartilhar boas práticas deixa cada viagem mais tranquila.'),
    (2,'Demonstração da rede: alguém tem uma dica para organizar melhor as paradas do dia?'),
    (3,'Demonstração da rede: revisão em dia e atenção no trânsito fazem diferença.'),
    (4,'Demonstração da rede: obrigado a quem compartilha informações úteis com os colegas.'),
    (5,'Demonstração da rede: pausa para água e descanso antes de seguir para a próxima corrida.'),
    (6,'Demonstração da rede: qual cuidado simples ajuda a manter o carro pronto para trabalhar?'),
    (7,'Demonstração da rede: uma boa conversa entre motoristas também fortalece a comunidade.'),
    (8,'Demonstração da rede: vamos trocar dicas de segurança e respeito no trânsito.'),
    (9,'Demonstração da rede: cada rota ensina algo novo; dividir experiência ajuda todos.'),
    (10,'Demonstração da rede: manter a calma e dirigir com atenção é sempre prioridade.'),
    (11,'Demonstração da rede: hoje é um bom dia para conhecer melhor os colegas da rede.'),
    (12,'Demonstração da rede: que tal compartilhar uma dica para economizar combustível?'),
    (13,'Demonstração da rede: atendimento cuidadoso começa com uma viagem segura.'),
    (14,'Demonstração da rede: pequenas pausas ajudam a manter o foco ao volante.'),
    (15,'Demonstração da rede: informação local pode facilitar o caminho de todo mundo.'),
    (16,'Demonstração da rede: respeito entre passageiros e motoristas melhora cada viagem.'),
    (17,'Demonstração da rede: como vocês se organizam nos horários de maior movimento?'),
    (18,'Demonstração da rede: conferir pneus e luzes antes de sair é um hábito valioso.'),
    (19,'Demonstração da rede: compartilhar experiências positivas faz a rede crescer.'),
    (20,'Demonstração da rede: uma comunidade unida aprende e trabalha melhor.')
),
posts AS (
  SELECT cohort."rn", cohort."id" AS "providerId", existing."id" AS "postId"
  FROM cohort JOIN postData ON postData."position"=cohort."rn"
  JOIN "DriverPost" existing
    ON existing."providerId"=cohort."id" AND existing."text"=postData."body"
),
offsets("value") AS (VALUES (1),(2),(3),(4),(5))
INSERT INTO "DriverPostLike" ("id","postId","providerId","createdAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  posts."postId", liker."id",
  strftime('%Y-%m-%dT%H:%M:%fZ','now',printf('-%d hours',offsets."value"))
FROM posts CROSS JOIN offsets
JOIN cohort liker ON liker."rn"=((posts."rn"+offsets."value"-1)%20)+1
WHERE liker."id"<>posts."providerId"
  AND NOT EXISTS (
    SELECT 1 FROM "DriverPostLike" existing
    WHERE existing."postId"=posts."postId" AND existing."providerId"=liker."id"
  );

WITH RECURSIVE seq("n") AS (
  SELECT 1 UNION ALL SELECT "n"+1 FROM seq WHERE "n"<40
),
eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (SELECT 1 FROM "VerificationCase" v WHERE v."userId"=u."id" AND v."status"='APPROVED')
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (ORDER BY "target" DESC, "createdAt" ASC, "id" ASC) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20 AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
postData("position", "body") AS (
  VALUES
    (1,'Demonstração da rede: compartilhar boas práticas deixa cada viagem mais tranquila.'),
    (2,'Demonstração da rede: alguém tem uma dica para organizar melhor as paradas do dia?'),
    (3,'Demonstração da rede: revisão em dia e atenção no trânsito fazem diferença.'),
    (4,'Demonstração da rede: obrigado a quem compartilha informações úteis com os colegas.'),
    (5,'Demonstração da rede: pausa para água e descanso antes de seguir para a próxima corrida.'),
    (6,'Demonstração da rede: qual cuidado simples ajuda a manter o carro pronto para trabalhar?'),
    (7,'Demonstração da rede: uma boa conversa entre motoristas também fortalece a comunidade.'),
    (8,'Demonstração da rede: vamos trocar dicas de segurança e respeito no trânsito.'),
    (9,'Demonstração da rede: cada rota ensina algo novo; dividir experiência ajuda todos.'),
    (10,'Demonstração da rede: manter a calma e dirigir com atenção é sempre prioridade.'),
    (11,'Demonstração da rede: hoje é um bom dia para conhecer melhor os colegas da rede.'),
    (12,'Demonstração da rede: que tal compartilhar uma dica para economizar combustível?'),
    (13,'Demonstração da rede: atendimento cuidadoso começa com uma viagem segura.'),
    (14,'Demonstração da rede: pequenas pausas ajudam a manter o foco ao volante.'),
    (15,'Demonstração da rede: informação local pode facilitar o caminho de todo mundo.'),
    (16,'Demonstração da rede: respeito entre passageiros e motoristas melhora cada viagem.'),
    (17,'Demonstração da rede: como vocês se organizam nos horários de maior movimento?'),
    (18,'Demonstração da rede: conferir pneus e luzes antes de sair é um hábito valioso.'),
    (19,'Demonstração da rede: compartilhar experiências positivas faz a rede crescer.'),
    (20,'Demonstração da rede: uma comunidade unida aprende e trabalha melhor.')
),
posts AS (
  SELECT cohort."rn", existing."id" AS "postId"
  FROM cohort JOIN postData ON postData."position"=cohort."rn"
  JOIN "DriverPost" existing
    ON existing."providerId"=cohort."id" AND existing."text"=postData."body"
),
commentText("position", "body") AS (
  VALUES
    (1,'Boa dica! Vou compartilhar com os outros motoristas.'),
    (2,'Obrigado por trazer esse assunto para a rede.'),
    (3,'Concordo, segurança vem primeiro.'),
    (4,'Valeu pela contribuição!'),
    (5,'Uma pausa bem feita ajuda bastante.'),
    (6,'Também faço essa conferência antes de sair.'),
    (7,'É bom poder trocar experiência por aqui.'),
    (8,'Dica importante para todos nós.'),
    (9,'Vou testar essa sugestão na próxima rota.'),
    (10,'Obrigado, informação útil para o dia a dia.')
)
INSERT INTO "DriverPostComment" ("id","postId","providerId","body","createdAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  posts."postId", commenter."id", commentText."body",
  strftime('%Y-%m-%dT%H:%M:%fZ','now',printf('-%d minutes',40-seq."n"))
FROM seq
JOIN posts ON posts."rn"=((seq."n"+1)/2)
JOIN cohort commenter
  ON commenter."rn"=((posts."rn"+((seq."n"-1)%2)+1-1)%20)+1
JOIN commentText ON commentText."position"=((seq."n"-1)%10)+1
WHERE NOT EXISTS (
  SELECT 1 FROM "DriverPostComment" existing
  WHERE existing."postId"=posts."postId"
    AND existing."providerId"=commenter."id"
    AND existing."body"=commentText."body"
);

WITH eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (SELECT 1 FROM "VerificationCase" v WHERE v."userId"=u."id" AND v."status"='APPROVED')
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (ORDER BY "target" DESC, "createdAt" ASC, "id" ASC) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20 AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
groupData("ownerRank", "name", "description", "isPrivate", "firstMember", "lastMember") AS (
  VALUES
    (2,'Rotas e dicas da estrada','Grupo aberto de demonstração para trocar dicas de segurança e trabalho.',0,1,20),
    (1,'Apoio entre motoristas','Grupo privado de demonstração para conversas entre convidados.',1,1,8)
)
INSERT INTO "DriverGroup"
  ("id","ownerProviderId","name","description","isPrivate","createdAt","updatedAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  owner."id", groupData."name", groupData."description",
  groupData."isPrivate",
  strftime('%Y-%m-%dT%H:%M:%fZ','now'),
  strftime('%Y-%m-%dT%H:%M:%fZ','now')
FROM groupData JOIN cohort owner ON owner."rn"=groupData."ownerRank"
WHERE NOT EXISTS (
  SELECT 1 FROM "DriverGroup" existing
  WHERE existing."ownerProviderId"=owner."id" AND existing."name"=groupData."name"
);

WITH eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (SELECT 1 FROM "VerificationCase" v WHERE v."userId"=u."id" AND v."status"='APPROVED')
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (ORDER BY "target" DESC, "createdAt" ASC, "id" ASC) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20 AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
groupData("ownerRank", "name", "firstMember", "lastMember") AS (
  VALUES
    (2,'Rotas e dicas da estrada',1,20),
    (1,'Apoio entre motoristas',1,8)
)
INSERT INTO "DriverGroupMember" ("id","groupId","providerId","role","joinedAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  groups."id", member."id",
  CASE WHEN member."id"=owner."id" THEN 'OWNER' ELSE 'MEMBER' END,
  strftime('%Y-%m-%dT%H:%M:%fZ','now')
FROM groupData
JOIN cohort owner ON owner."rn"=groupData."ownerRank"
JOIN "DriverGroup" groups
  ON groups."ownerProviderId"=owner."id" AND groups."name"=groupData."name"
JOIN cohort member
  ON member."rn" BETWEEN groupData."firstMember" AND groupData."lastMember"
WHERE NOT EXISTS (
  SELECT 1 FROM "DriverGroupMember" existing
  WHERE existing."groupId"=groups."id" AND existing."providerId"=member."id"
);

WITH eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (SELECT 1 FROM "VerificationCase" v WHERE v."userId"=u."id" AND v."status"='APPROVED')
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (ORDER BY "target" DESC, "createdAt" ASC, "id" ASC) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20 AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
messageData("position", "groupName", "senderRank", "body") AS (
  VALUES
    (1,'Rotas e dicas da estrada',2,'Demonstração: bom dia, pessoal! Como está o movimento hoje?'),
    (2,'Rotas e dicas da estrada',3,'Demonstração: vamos compartilhar dicas úteis e manter a atenção no trânsito.'),
    (3,'Rotas e dicas da estrada',4,'Demonstração: combinado, segurança sempre em primeiro lugar.'),
    (4,'Rotas e dicas da estrada',5,'Demonstração: obrigado pelas informações, pessoal.'),
    (5,'Apoio entre motoristas',1,'Demonstração privada: este espaço é para apoio entre os membros convidados.'),
    (6,'Apoio entre motoristas',3,'Demonstração privada: contem comigo para trocar experiências.'),
    (7,'Apoio entre motoristas',4,'Demonstração privada: vamos manter a conversa respeitosa e útil.'),
    (8,'Apoio entre motoristas',5,'Demonstração privada: obrigado por participar do grupo.')
)
INSERT INTO "DriverGroupMessage"
  ("id","groupId","senderProviderId","body","kind","createdAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  groups."id", sender."id", messageData."body", 'TEXT',
  strftime('%Y-%m-%dT%H:%M:%fZ','now',printf('-%d minutes',8-messageData."position"))
FROM messageData
JOIN cohort owner ON owner."rn"=CASE messageData."groupName"
  WHEN 'Rotas e dicas da estrada' THEN 2 ELSE 1 END
JOIN "DriverGroup" groups
  ON groups."ownerProviderId"=owner."id" AND groups."name"=messageData."groupName"
JOIN cohort sender ON sender."rn"=messageData."senderRank"
WHERE NOT EXISTS (
  SELECT 1 FROM "DriverGroupMessage" existing
  WHERE existing."groupId"=groups."id"
    AND existing."senderProviderId"=sender."id"
    AND existing."body"=messageData."body"
);

WITH eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (SELECT 1 FROM "VerificationCase" v WHERE v."userId"=u."id" AND v."status"='APPROVED')
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (ORDER BY "target" DESC, "createdAt" ASC, "id" ASC) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20 AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
ring("edge", "fromRank", "toRank") AS (
  VALUES
    (1,1,2),(2,2,3),(3,3,4),(4,4,5),(5,5,6),
    (6,6,7),(7,7,8),(8,8,9),(9,9,10),(10,10,11),
    (11,11,12),(12,12,13),(13,13,14),(14,14,15),(15,15,16),
    (16,16,17),(17,17,18),(18,18,19),(19,19,20),(20,20,1)
)
INSERT INTO "DriverConversation"
  ("id","firstProviderId","secondProviderId","createdAt","updatedAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  CASE WHEN a."id"<b."id" THEN a."id" ELSE b."id" END,
  CASE WHEN a."id"<b."id" THEN b."id" ELSE a."id" END,
  strftime('%Y-%m-%dT%H:%M:%fZ','now'),
  strftime('%Y-%m-%dT%H:%M:%fZ','now')
FROM ring
JOIN cohort a ON a."rn"=ring."fromRank"
JOIN cohort b ON b."rn"=ring."toRank"
JOIN "DriverNetworkConnection" connection
  ON connection."firstProviderId"=CASE WHEN a."id"<b."id" THEN a."id" ELSE b."id" END
  AND connection."secondProviderId"=CASE WHEN a."id"<b."id" THEN b."id" ELSE a."id" END
  AND connection."status"='ACTIVE'
WHERE NOT EXISTS (
  SELECT 1 FROM "DriverConversation" existing
  WHERE existing."firstProviderId"=CASE WHEN a."id"<b."id" THEN a."id" ELSE b."id" END
    AND existing."secondProviderId"=CASE WHEN a."id"<b."id" THEN b."id" ELSE a."id" END
);

WITH RECURSIVE seq("n") AS (
  SELECT 1 UNION ALL SELECT "n"+1 FROM seq WHERE "n"<40
),
eligible AS (
  SELECT p."id", p."createdAt",
    CASE WHEN lower(u."email")='motoristateste01@gmail.com' THEN 1 ELSE 0 END AS "target"
  FROM "Provider" p JOIN "User" u ON u."id"=p."userId"
  WHERE p."active"=1 AND p."vehicleVerificationStatus"='APPROVED' AND u."active"=1
    AND EXISTS (SELECT 1 FROM "VerificationCase" v WHERE v."userId"=u."id" AND v."status"='APPROVED')
),
ranked AS (
  SELECT "id", ROW_NUMBER() OVER (ORDER BY "target" DESC, "createdAt" ASC, "id" ASC) AS "rn"
  FROM eligible
),
cohort AS (
  SELECT "id", "rn" FROM ranked
  WHERE "rn"<=20 AND (SELECT COUNT(*) FROM eligible)=21
    AND (SELECT COUNT(*) FROM eligible WHERE "target"=1)=1
),
ring("edge", "fromRank", "toRank") AS (
  VALUES
    (1,1,2),(2,2,3),(3,3,4),(4,4,5),(5,5,6),
    (6,6,7),(7,7,8),(8,8,9),(9,9,10),(10,10,11),
    (11,11,12),(12,12,13),(13,13,14),(14,14,15),(15,15,16),
    (16,16,17),(17,17,18),(18,18,19),(19,19,20),(20,20,1)
),
messageText("position", "body") AS (
  VALUES
    (1,'Demonstração: obrigado por compartilhar essa dica com a rede.'),
    (2,'Demonstração: como está o movimento por aí hoje?'),
    (3,'Demonstração: boa ideia, vou considerar na próxima rota.'),
    (4,'Demonstração: vamos manter contato e trocar informações úteis.'),
    (5,'Demonstração: segurança e respeito sempre em primeiro lugar.'),
    (6,'Demonstração: valeu pela ajuda, colega!'),
    (7,'Demonstração: quando puder, compartilhe mais detalhes com o grupo.'),
    (8,'Demonstração: bom trabalho e uma ótima jornada para você.'),
    (9,'Demonstração: essa experiência pode ajudar outros motoristas.'),
    (10,'Demonstração: combinado, seguimos em contato pela rede.')
)
INSERT INTO "DriverMessage"
  ("id","conversationId","senderProviderId","body","kind","createdAt")
SELECT
  lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4'
    || substr(hex(randomblob(2)),2,3) || '-'
    || substr('89ab',(random() & 3)+1,1) || substr(hex(randomblob(2)),2,3)
    || '-' || hex(randomblob(6))),
  conversations."id",
  CASE WHEN seq."n"%2=1 THEN a."id" ELSE b."id" END,
  messageText."body", 'TEXT',
  strftime('%Y-%m-%dT%H:%M:%fZ','now',printf('-%d minutes',40-seq."n"))
FROM seq
JOIN ring ON ring."edge"=((seq."n"+1)/2)
JOIN cohort a ON a."rn"=ring."fromRank"
JOIN cohort b ON b."rn"=ring."toRank"
JOIN "DriverConversation" conversations
  ON conversations."firstProviderId"=CASE WHEN a."id"<b."id" THEN a."id" ELSE b."id" END
  AND conversations."secondProviderId"=CASE WHEN a."id"<b."id" THEN b."id" ELSE a."id" END
JOIN messageText ON messageText."position"=((seq."n"-1)%10)+1
WHERE NOT EXISTS (
  SELECT 1 FROM "DriverMessage" existing
  WHERE existing."conversationId"=conversations."id"
    AND existing."senderProviderId"=CASE WHEN seq."n"%2=1 THEN a."id" ELSE b."id" END
    AND existing."body"=messageText."body"
);
