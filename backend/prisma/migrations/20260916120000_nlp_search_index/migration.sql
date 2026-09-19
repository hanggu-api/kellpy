-- Índice de aprendizado de busca (NLP) + log de consultas do usuário.
-- O índice acumula peso conforme o uso real, permitindo que o sistema
-- aprenda sozinho e resolva buscas sem depender de API paga de localização.

CREATE TABLE "SearchIndexEntry" (
    "id" TEXT NOT NULL,
    "term" TEXT NOT NULL,
    "intent" TEXT NOT NULL,
    "weight" DOUBLE PRECISION NOT NULL DEFAULT 1,
    "hits" INTEGER NOT NULL DEFAULT 0,
    "source" TEXT NOT NULL DEFAULT 'seed',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "SearchIndexEntry_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "SearchQueryLog" (
    "id" TEXT NOT NULL,
    "userId" TEXT,
    "rawQuery" TEXT NOT NULL,
    "normalizedQuery" TEXT NOT NULL,
    "correctedQuery" TEXT,
    "intent" TEXT,
    "confidence" DOUBLE PRECISION,
    "resultCount" INTEGER NOT NULL DEFAULT 0,
    "selectedId" TEXT,
    "useful" BOOLEAN,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "SearchQueryLog_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "SearchIndexEntry_term_intent_key" ON "SearchIndexEntry"("term", "intent");
CREATE INDEX "SearchIndexEntry_term_idx" ON "SearchIndexEntry"("term");
CREATE INDEX "SearchIndexEntry_intent_idx" ON "SearchIndexEntry"("intent");

CREATE INDEX "SearchQueryLog_normalizedQuery_idx" ON "SearchQueryLog"("normalizedQuery");
CREATE INDEX "SearchQueryLog_intent_idx" ON "SearchQueryLog"("intent");
CREATE INDEX "SearchQueryLog_createdAt_idx" ON "SearchQueryLog"("createdAt");
