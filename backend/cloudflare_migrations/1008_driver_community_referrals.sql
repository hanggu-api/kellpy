ALTER TABLE "Provider" ADD COLUMN "referralCode" TEXT;
CREATE UNIQUE INDEX "Provider_referralCode_key"
ON "Provider"("referralCode") WHERE "referralCode" IS NOT NULL;

CREATE TABLE "DriverConversation" (
  "id" TEXT PRIMARY KEY NOT NULL,
  "firstProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "secondProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL,
  "updatedAt" TEXT NOT NULL,
  CHECK ("firstProviderId" < "secondProviderId")
);
CREATE UNIQUE INDEX "DriverConversation_pair_key"
ON "DriverConversation"("firstProviderId","secondProviderId");
CREATE INDEX "DriverConversation_first_updated_idx"
ON "DriverConversation"("firstProviderId","updatedAt");
CREATE INDEX "DriverConversation_second_updated_idx"
ON "DriverConversation"("secondProviderId","updatedAt");

CREATE TABLE "DriverMessage" (
  "id" TEXT PRIMARY KEY NOT NULL,
  "conversationId" TEXT NOT NULL REFERENCES "DriverConversation"("id") ON DELETE CASCADE,
  "senderProviderId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "body" TEXT NOT NULL CHECK (length("body") BETWEEN 1 AND 2000),
  "readAt" TEXT,
  "createdAt" TEXT NOT NULL
);
CREATE INDEX "DriverMessage_conversation_created_idx"
ON "DriverMessage"("conversationId","createdAt");

CREATE TABLE "DriverReferralClick" (
  "id" TEXT PRIMARY KEY NOT NULL,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "visitorKey" TEXT NOT NULL,
  "createdAt" TEXT NOT NULL,
  UNIQUE ("providerId","visitorKey")
);
CREATE INDEX "DriverReferralClick_provider_created_idx"
ON "DriverReferralClick"("providerId","createdAt");

CREATE TABLE "DriverReferralSignup" (
  "id" TEXT PRIMARY KEY NOT NULL,
  "providerId" TEXT NOT NULL REFERENCES "Provider"("id") ON DELETE CASCADE,
  "userId" TEXT NOT NULL UNIQUE REFERENCES "User"("id") ON DELETE CASCADE,
  "createdAt" TEXT NOT NULL
);
CREATE INDEX "DriverReferralSignup_provider_created_idx"
ON "DriverReferralSignup"("providerId","createdAt");
