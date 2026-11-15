CREATE TABLE "TrustedContact" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "name" TEXT NOT NULL,
  "phone" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL,
  UNIQUE ("userId", "phone")
);

CREATE INDEX "TrustedContact_userId_createdAt_idx"
  ON "TrustedContact"("userId", "createdAt");

CREATE TRIGGER "TrustedContact_max_five"
BEFORE INSERT ON "TrustedContact"
WHEN (SELECT COUNT(*) FROM "TrustedContact" WHERE "userId"=NEW."userId") >= 5
BEGIN
  SELECT RAISE(ABORT, 'trusted_contact_limit');
END;
